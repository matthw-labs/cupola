import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/network/cert_trust.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/no_redirect_upgrade_client.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/data/docker_wire.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/settings/domain/probe_identity.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/service_only_at_home.dart';

/// Which spelling of the API an Arcane answers.
///
/// 3.0 renamed environments to agents and moved the commands from the path
/// (`/restart`) to a parameter (`?action=restart`). Neither series answers the
/// other's paths, and 2.x is still what most people run, so both are spoken.
enum ArcaneDialect {
  v2('environments', '/api/app-version'),
  v3('agents', '/api/app/version');

  const ArcaneDialect(this.hosts, this.versionPath);

  /// The path segment the hosts are listed under.
  final String hosts;

  /// Answers without a key, and only on its own series.
  final String versionPath;
}

/// Arcane, over its REST API with an API key (`X-API-Key: arc_…`). Written
/// against 3.4.2 and 2.17.3.
///
/// Arcane calls a stack a project, and has no stop for one: what it offers is
/// `down`, which removes the containers. Its long commands answer 200 at once
/// and stream their progress, one JSON object a line, so the last line is the
/// answer.
class ArcaneClient implements ContainerManagerClient {
  ArcaneClient({
    required String baseUrl,
    required String apiKey,
    String? pinnedCertFingerprint,
    Map<String, String> accessHeaders = const {},
    ServiceKey? onlyAtHome,
  }) : _api = ApiClient(
         baseUrl: baseUrl,
         apiKey: apiKey,
         pinnedCertFingerprint: pinnedCertFingerprint,
         accessHeaders: accessHeaders,
         onlyAtHome: onlyAtHome,
       ),
       _pin = pinnedCertFingerprint,
       _onlyAtHome = onlyAtHome,
       _upgradeHeaders = {...accessHeaders, 'X-API-Key': apiKey};

  final ApiClient _api;
  final String? _pin;
  final ServiceKey? _onlyAtHome;
  final Map<String, String> _upgradeHeaders;

  Future<({ArcaneDialect dialect, String? version})>? _about;

  @visibleForTesting
  // ignore: invalid_use_of_visible_for_testing_member
  Dio get dio => _api.dio;

  @override
  ServiceKey get service => ServiceKey.arcane;

  @override
  void close() => _api.close(force: true);

  /// The series this server speaks, asked once and kept. A failure is not
  /// kept: a server that was off when first asked is asked again.
  Future<({ArcaneDialect dialect, String? version})> _identify() {
    final known = _about;
    if (known != null) return known;
    final asking = _askSeries();
    _about = asking;
    asking.then(
      (_) {},
      onError: (Object _) {
        if (identical(_about, asking)) _about = null;
      },
    );
    return asking;
  }

  Future<({ArcaneDialect dialect, String? version})> _askSeries() async {
    Future<String?> read(ArcaneDialect dialect) async {
      final response = await _api.get(dialect.versionPath);
      requireProbeIdentity(service, response.data, url: _api.baseUrl);
      return stringOrNull(mapOrNull(response.data)?['currentVersion']);
    }

    try {
      return (dialect: ArcaneDialect.v3, version: await read(ArcaneDialect.v3));
    } on DioException catch (error) {
      if (error.response?.statusCode != 404) rethrow;
      return (dialect: ArcaneDialect.v2, version: await read(ArcaneDialect.v2));
    }
  }

  /// `3.4.2`: Arcane writes a `v` in front, which the app's own label adds.
  @override
  Future<String?> getVersion() async {
    final version = (await _identify()).version;
    return version != null && version.startsWith('v')
        ? version.substring(1)
        : version;
  }

  Future<String> _hosts() async => '/api/${(await _identify()).dialect.hosts}';

  /// Every page of a list. The server caps a page whatever is asked for, so
  /// its own count says when to stop.
  Future<List<Map<String, dynamic>>> _all(String path) async {
    final rows = <Map<String, dynamic>>[];
    for (var page = 0; page < _maxPages; page++) {
      final response = await _api.get(
        path,
        queryParameters: {'start': rows.length, 'limit': _pageSize},
      );
      final json = mapOrNull(response.data);
      final batch = mapRows(json?['data']);
      rows.addAll(batch);
      final total = intOrNull(mapOrNull(json?['pagination'])?['totalItems']);
      if (batch.isEmpty || total == null || rows.length >= total) break;
    }
    return rows;
  }

  @override
  Future<List<ContainerHost>> getHosts() async => [
    for (final row in await _all(await _hosts()))
      // One switched off in Arcane is not asked anything there either.
      if (row['enabled'] != false)
        ContainerHost(
          id: '${row['id']}',
          name: stringOrNull(row['name']) ?? 'Environment ${row['id']}',
          answering: switch (stringOrNull(row['status'])) {
            'online' => true,
            'offline' || 'error' => false,
            _ => null,
          },
        ),
  ];

  @override
  Future<ContainerSnapshot> getSnapshot(String hostId) async {
    final host = '${await _hosts()}/$hostId';
    final (projects, containers) = await (
      _all('$host/projects'),
      _all('$host/containers'),
    ).wait;
    final running = [
      for (final row in containers)
        ?containerFromWire(row, isManager: _isManager),
    ];
    final projectOf = {
      for (final container in running) container.id: ?container.project,
    };
    return ContainerSnapshot.of([
      for (final row in projects)
        if (row['isArchived'] != true) ?_stackFrom(row, projectOf),
    ], running);
  }

  static ReportedStack? _stackFrom(
    Map<String, dynamic> row,
    Map<String, String> projectOf,
  ) {
    final id = stringOrNull(row['id']);
    if (id == null) return null;
    return ReportedStack(
      id: id,
      name: stringOrNull(row['name']) ?? id,
      // Arcane names a project after its folder, and a Compose file may name
      // itself otherwise. It lists the containers it found, and they carry the
      // name they were deployed under.
      project: [
        for (final service in mapRows(row['runtimeServices']))
          ?projectOf['${service['containerId']}'],
      ].firstOrNull,
      condition: switch (stringOrNull(row['status'])?.toLowerCase()) {
        'running' => StackCondition.running,
        'partially running' => StackCondition.partial,
        'stopped' => StackCondition.stopped,
        'deploying' || 'starting' || 'pulling' => StackCondition.deploying,
        _ => StackCondition.unknown,
      },
      verbs: {
        StackVerb.start,
        StackVerb.stop,
        StackVerb.restart,
        // Arcane marks a project it must not recreate, such as its own.
        if (row['redeployDisabled'] != true) StackVerb.update,
      },
      updateAvailable: mapOrNull(row['updateInfo'])?['hasUpdate'] == true,
    );
  }

  @override
  Future<String?> getCompose(String hostId, String stackId) async {
    final response = await _api.get(
      '${await _hosts()}/$hostId/projects/$stackId/compose',
    );
    final data = mapOrNull(mapOrNull(response.data)?['data']);
    return stringOrNull(data?['composeContent']);
  }

  @override
  Future<void> runStack(
    String hostId,
    ManagedStack stack,
    StackVerb verb,
  ) async {
    final dialect = (await _identify()).dialect;
    final project = '/api/${dialect.hosts}/$hostId/projects/${stack.id}';
    final action = switch (verb) {
      StackVerb.start => 'up',
      StackVerb.stop => 'down',
      StackVerb.restart => 'restart',
      // Pulls every image first, then recreates what changed.
      StackVerb.update => 'redeploy',
    };
    final deploys = verb == StackVerb.start || verb == StackVerb.update;
    await switch (dialect) {
      ArcaneDialect.v2 => _command('$project/$action', streams: deploys),
      ArcaneDialect.v3 => _command(
        deploys ? '$project/deploy' : project,
        action: action,
        streams: deploys,
      ),
    };
  }

  @override
  Future<void> runContainer(
    String hostId,
    ContainerRef container,
    ContainerVerb verb,
  ) async {
    final dialect = (await _identify()).dialect;
    final path = '/api/${dialect.hosts}/$hostId/containers/${container.id}';
    await switch (dialect) {
      ArcaneDialect.v2 => _command('$path/${verb.name}'),
      ArcaneDialect.v3 => _command(path, action: verb.name),
    };
  }

  Future<void> _command(
    String path, {
    String? action,
    bool streams = false,
  }) async {
    final response = await withRefusalReason(
      () => _api.post(
        path,
        queryParameters: {'action': ?action},
        data: const <String, Object>{},
        receiveTimeout: kContainerCommandTimeout,
      ),
      reasonOf: _reasonOf,
    );
    if (streams) {
      requireStreamDone(response.data);
      return;
    }
    final answer = mapOrNull(response.data);
    if (answer?['success'] == false) {
      throw ContainerCommandFailed(_reasonOf(answer));
    }
  }

  /// The tail of the log, over the WebSocket Arcane follows it with.
  ///
  /// Its download route takes no length and answers the whole log since the
  /// container was created. This one takes a tail: asked not to follow, it
  /// sends the lines, one frame each, and hangs up.
  @override
  Future<List<LogLine>> getLog(
    String hostId,
    ContainerRef container, {
    int lines = kContainerLogLines,
  }) async {
    final dialect = (await _identify()).dialect;
    if (_onlyAtHome case final service?) throw ServiceOnlyAtHome(service);
    final base = Uri.parse(_api.baseUrl);
    final secure = base.scheme == 'https';
    final prefix = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    final endpoint = Uri(
      scheme: secure ? 'wss' : 'ws',
      host: base.host,
      port: base.port,
      path:
          '$prefix/api/${dialect.hosts}/$hostId/ws/containers/'
          '${container.id}/logs',
      queryParameters: {
        'follow': 'false',
        'tail': '$lines',
        'timestamps': 'true',
      },
    );
    final http = buildPinnedHttpClient(
      pinnedFingerprint: _pin,
      pinnedHost: endpoint.host,
      pinnedPort: endpoint.port,
    );
    try {
      final socket = await WebSocket.connect(
        endpoint.toString(),
        headers: _upgradeHeaders,
        customClient: NoRedirectUpgradeClient(http),
      ).timeout(_logConnectTimeout);
      final text = <LogLine>[];
      try {
        // Arcane pings nothing and closes when it is done; a server that does
        // neither would leave the page loading, so the wait has an end.
        await for (final frame in socket.timeout(
          _logQuietAfter,
          onTimeout: (sink) => sink.close(),
        )) {
          if (frame is String) {
            text.addAll(logLinesOf(frame.replaceAll(_errorMark, '')));
          }
        }
      } finally {
        unawaited(socket.close().catchError((Object _) => null));
      }
      // 2.x sends one stream and then the other.
      final log = inWrittenOrder(text);
      return log.length <= lines ? log : log.sublist(log.length - lines);
    } on WebSocketException catch (error) {
      final status = error.httpStatusCode;
      throw ArcaneLogUnavailable(
        status == null
            ? ServiceFailureReason.unknown
            : reasonForStatusCode(status),
      );
    } finally {
      http.close(force: true);
    }
  }

  static bool _isManager(String image) => runsImage(image, _ownImages);
}

const int _pageSize = 100;

/// Two thousand containers on one host. A server whose count never settles
/// must not keep the loop going.
const int _maxPages = 20;

const Duration _logConnectTimeout = Duration(seconds: 10);

/// How long the log may say nothing before it is taken as ended. Lines arrive
/// together, so a pause this long is a container with nothing more to say.
const Duration _logQuietAfter = Duration(seconds: 3);

/// What Arcane puts before the time of a line from the error stream. Left
/// there, the time could not be read and the page would show both.
final RegExp _errorMark = RegExp(
  r'^\[STDERR\] (?=\d{4}-\d\d-\d\dT)',
  multiLine: true,
);

/// Its own images, under both organisations it has shipped from, and the agent
/// of a remote host.
const Set<String> _ownImages = {
  'getarcaneapp/manager',
  'getarcaneapp/arcane',
  'getarcaneapp/agent',
  'getarcaneapp/arcane-headless',
  'ofkm/arcane',
};

/// The log's own channel was refused, with why when the refusal said.
class ArcaneLogUnavailable
    implements Exception, HasFailureReason, HasFailureDetail {
  const ArcaneLogUnavailable(this.reason);

  @override
  final ServiceFailureReason reason;

  @override
  String get failureDetail => reason == ServiceFailureReason.unauthorized
      ? ''
      : 'Arcane sends logs over a WebSocket. A reverse proxy in front of it '
            'has to let WebSocket connections through.';

  @override
  String toString() => 'ArcaneLogUnavailable(${reason.name})';
}

/// A command whose progress stopped before it said how it ended.
class ArcaneStreamCutShort implements Exception, HasFailureReason {
  const ArcaneStreamCutShort();

  @override
  ServiceFailureReason get reason => ServiceFailureReason.invalidResponse;

  @override
  String toString() => 'ArcaneStreamCutShort';
}

/// Reads how a deployment ended out of its progress: one JSON object a line,
/// `{"done": true}` last when it worked and `{"error": "…"}` when it did not,
/// both under a 200.
///
/// A stream with neither was cut on the way, by a proxy's own timeout as a
/// rule, and the deployment may still be running: that is not a failure of the
/// deployment, so it stays one [writeMayHaveLanded] says to read back.
@visibleForTesting
void requireStreamDone(Object? body) {
  final lines = body is String ? const LineSplitter().convert(body) : const [];
  var done = false;
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      continue;
    }
    final json = mapOrNull(decoded);
    final error = stringOrNull(json?['error']);
    if (error != null) throw ContainerCommandFailed(error);
    if (json?['done'] == true) done = true;
  }
  // One object and no more is decoded before it reaches us.
  final single = mapOrNull(body);
  final error = stringOrNull(single?['error']);
  if (error != null) throw ContainerCommandFailed(error);
  if (single?['done'] == true) done = true;
  if (!done) throw const ArcaneStreamCutShort();
}

/// Arcane's errors, in the two shapes it has: its own `error`, and the
/// `detail` of a problem document.
String? _reasonOf(Object? body) {
  final json = mapOrNull(body);
  return stringOrNull(json?['error']) ??
      stringOrNull(json?['detail']) ??
      stringOrNull(json?['message']);
}
