import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:cupola/core/network/cert_trust.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/no_redirect_upgrade_client.dart';
import 'package:cupola/core/network/redirect_guard.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/settings/domain/probe_identity.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/service_only_at_home.dart';

/// Proxmox VE, over its REST API with an API token
/// (`Authorization: PVEAPIToken=user@realm!name=secret`). Written against
/// 9.3.1.
///
/// Three things are held here and nowhere else, so no screen can forget one:
///
///  * the token never leaves over `http://`;
///  * a call that changes something is sent only when [control] goes that far
///    ([pveControlFor]), and one nobody classified is held back;
///  * there is no password sign-in. A token can be made small and thrown away;
///    a password is the account.
class PveClient {
  PveClient({
    required String baseUrl,
    required String tokenId,
    required String secret,
    this.control = PveControl.look,
    this.certFingerprint,
    this.accessHeaders = const {},
    this.onlyAtHome,
    this.followEvery = const Duration(seconds: 1),
    Dio? dio,
  }) : baseUrl = pveBaseUrl(baseUrl),
       _authorization = 'PVEAPIToken=${tokenId.trim()}=${secret.trim()}' {
    _dio = guardedDio(
      baseUrl: this.baseUrl,
      injected: dio,
      certFingerprint: certFingerprint,
      accessHeaders: accessHeaders,
      onlyAtHome: onlyAtHome,
      headers: {'Authorization': _authorization, 'Accept': 'application/json'},
    );
  }

  final String baseUrl;

  /// How far this connection lets Cupola go.
  final PveControl control;
  final String? certFingerprint;
  final Map<String, String> accessHeaders;
  final ServiceKey? onlyAtHome;

  /// How often a running task is asked how it is going.
  final Duration followEvery;

  final String _authorization;
  late final Dio _dio;
  var _closed = false;

  @visibleForTesting
  Dio get dio => _dio;

  void close() {
    _closed = true;
    _dio.close(force: true);
  }

  // ─── Transport ────────────────────────────────────────────────────────────

  /// Reads [path] under `/api2/json` and gives what is in `data`.
  Future<Object?> read(
    String path, {
    Map<String, Object?> query = const {},
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) => _send(
    'GET',
    path,
    query: query,
    receiveTimeout: receiveTimeout,
    cancelToken: cancelToken,
  );

  /// [read] for a list of rows.
  Future<List<Map<String, dynamic>>> rows(
    String path, {
    Map<String, Object?> query = const {},
    Duration? receiveTimeout,
  }) async =>
      mapRows(await read(path, query: query, receiveTimeout: receiveTimeout));

  /// A page of a list that is given by pages, with how long the whole is:
  /// Proxmox says it beside the rows, not in them.
  Future<({List<Map<String, dynamic>> rows, int? total})> page(
    String path, {
    required int start,
    required int limit,
    Map<String, Object?> query = const {},
  }) async {
    final body = await _envelope(
      'GET',
      path,
      query: {...query, 'start': start, 'limit': limit},
    );
    return (rows: mapRows(body?['data']), total: intOrNull(body?['total']));
  }

  /// What a node's network has that is not applied yet, as Proxmox says it
  /// beside the list of cards: a diff of its file, or null with none.
  Future<String?> pendingNetwork(String node) async => stringOrNull(
    (await _envelope('GET', '/nodes/$node/network'))?['changes'],
  );

  Future<Object?> post(
    String path, [
    Map<String, Object?> body = const {},
    Duration? receiveTimeout,
  ]) => _send('POST', path, body: body, receiveTimeout: receiveTimeout);

  Future<Object?> put(String path, [Map<String, Object?> body = const {}]) =>
      _send('PUT', path, body: body);

  /// Proxmox takes a delete's parameters in the address.
  Future<Object?> delete(
    String path, [
    Map<String, Object?> query = const {},
  ]) => _send('DELETE', path, query: query);

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, Object?> query = const {},
    Map<String, Object?>? body,
    Object? form,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
  }) async => (await _envelope(
    method,
    path,
    query: query,
    body: body,
    form: form,
    receiveTimeout: receiveTimeout,
    cancelToken: cancelToken,
    onSendProgress: onSendProgress,
  ))?['data'];

  /// The one way out of the app to Proxmox, and the two rules that hold for
  /// all of it. Gives the whole answer: a few reads say something beside
  /// `data`.
  Future<Map<String, dynamic>?> _envelope(
    String method,
    String path, {
    Map<String, Object?> query = const {},
    Map<String, Object?>? body,
    Object? form,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
  }) async {
    if (!UrlUtils.isSecureScheme(baseUrl)) throw const PveInsecureTransport();
    final needed = pveControlFor(
      method,
      path,
      parameters: body ?? (method == 'GET' ? null : query),
    );
    if (!control.allows(needed)) throw PveHeldBack(needed);
    try {
      final response = await _dio.request<Object?>(
        '/api2/json$path',
        queryParameters: query.isEmpty ? null : pveParameters(query),
        data: form ?? (body == null ? null : encodePveForm(body)),
        cancelToken: cancelToken,
        onSendProgress: onSendProgress,
        options: Options(
          method: method,
          contentType: body == null ? null : Headers.formUrlEncodedContentType,
          receiveTimeout: receiveTimeout,
        ),
      );
      return mapOrNull(response.data);
    } on DioException catch (error, trace) {
      Error.throwWithStackTrace(pveFailureOf(error, path: path), trace);
    }
  }

  // ─── The cluster ──────────────────────────────────────────────────────────

  /// The release, which any token may read: also the proof that it is Proxmox.
  Future<String?> getVersion() async {
    final body = await read('/version');
    requireProbeIdentity(ServiceKey.proxmox, body, url: baseUrl);
    return stringOrNull(mapOrNull(body)?['version']);
  }

  Future<PvePermissions> getPermissions() async =>
      PvePermissions.fromJson(await read('/access/permissions'));

  /// The cluster as the rooms draw it. The list of tasks and the quorum are
  /// extras: a token that may not read them still gets its guests.
  Future<PveReading> getReading() async {
    Future<Object?> extra(String path) async {
      try {
        return await read(path);
      } on PveRefused {
        return null;
      }
    }

    final (resources, status, tasks) = await (
      read('/cluster/resources'),
      extra('/cluster/status'),
      extra('/cluster/tasks'),
    ).wait;
    return PveReading.fromJson(
      resources: resources,
      status: status,
      tasks: tasks,
    );
  }

  // ─── Tasks ────────────────────────────────────────────────────────────────

  Future<PveTask?> getTask(PveTask task) async {
    final row = mapOrNull(
      await read('/nodes/${task.node}/tasks/${pveSegment(task.upid)}/status'),
    );
    if (row == null) return null;
    final ended = row['status'] == 'stopped';
    final now = PveTask.fromJson({...row, 'status': null});
    return PveTask(
      upid: task.upid,
      node: task.node,
      type: now?.type ?? task.type,
      id: now?.id ?? task.id,
      user: now?.user ?? task.user,
      startedAt: now?.startedAt ?? task.startedAt,
      endedAt: task.endedAt,
      outcome: ended
          ? stringOrNull(row['exitstatus']) ?? 'unexpected status'
          : null,
    );
  }

  /// The lines of a task's log from [start] on.
  Future<List<String>> getTaskLog(
    PveTask task, {
    int start = 0,
    int limit = 500,
  }) async => [
    for (final row in await rows(
      '/nodes/${task.node}/tasks/${pveSegment(task.upid)}/log',
      query: {'start': start, 'limit': limit},
    ))
      '${row['t'] ?? ''}',
  ];

  /// Stops a running task.
  Future<void> stopTask(PveTask task) =>
      delete('/nodes/${task.node}/tasks/${pveSegment(task.upid)}');

  /// Runs a command and follows its task to the end, for the ones that take
  /// seconds. Throws [PveTaskFailed] when the task does not end well: Proxmox
  /// answers 200 as soon as it has taken the task on, whatever comes of it.
  Future<void> carryOut(Future<Object?> Function() command) async {
    final answer = await command();
    final task = answer is String ? PveTask.fromUpid(answer) : null;
    if (task != null) await follow(task);
  }

  /// Runs a command that takes minutes and gives the task to look at.
  Future<PveTask?> begin(Future<Object?> Function() command) async {
    final answer = await command();
    return answer is String ? PveTask.fromUpid(answer) : null;
  }

  /// Waits for [task] to end.
  Future<PveTask> follow(PveTask task) async {
    while (!_closed) {
      final now = await getTask(task);
      if (now != null && !now.isRunning) {
        if (now.succeeded || now.hasWarnings) return now;
        throw PveTaskFailed(now);
      }
      await Future<void>.delayed(followEvery);
    }
    throw const PveClientClosed();
  }

  // ─── Files ────────────────────────────────────────────────────────────────

  /// Sends a file from this device to a storage.
  Future<PveTask?> upload({
    required String node,
    required String storage,
    required String content,
    required String fileName,
    required int length,
    required Stream<List<int>> Function() open,
    void Function(int sent, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final answer = await _send(
      'POST',
      '/nodes/$node/storage/${pveSegment(storage)}/upload',
      // Proxmox reads the fields as they come and wants the file last. It
      // looks for `Content-Disposition` with its capitals, and to anything
      // else it answers `upload failed`.
      form: FormData.fromMap(
        {
          'content': content,
          'filename': MultipartFile.fromStream(
            open,
            length,
            filename: fileName,
          ),
        },
        ListFormat.multi,
        true,
      ),
      receiveTimeout: const Duration(minutes: 10),
      cancelToken: cancelToken,
      onSendProgress: onProgress,
    );
    return answer is String ? PveTask.fromUpid(answer) : null;
  }

  /// The bytes of a file Proxmox hands out, as they come: a backup server's
  /// can be larger than the memory of a phone.
  Future<Stream<Uint8List>> open(
    String path, {
    Map<String, Object?> query = const {},
  }) async {
    if (!UrlUtils.isSecureScheme(baseUrl)) throw const PveInsecureTransport();
    final needed = pveControlFor('GET', path);
    if (!control.allows(needed)) throw PveHeldBack(needed);
    try {
      final response = await _dio.request<ResponseBody>(
        '/api2/json$path',
        queryParameters: pveParameters(query),
        options: Options(
          method: 'GET',
          responseType: ResponseType.stream,
          // The backup server opens the disk of the backup first.
          receiveTimeout: const Duration(minutes: 5),
        ),
      );
      return response.data!.stream;
    } on DioException catch (error, trace) {
      Error.throwWithStackTrace(pveFailureOf(error, path: path), trace);
    }
  }

  // ─── Consoles ─────────────────────────────────────────────────────────────

  /// Opens the socket of a console prepared at [path] (`…/vncwebsocket`), with
  /// the port and the ticket Proxmox gave for it.
  ///
  /// The ticket lives for seconds and is worth one connection. Neither it nor
  /// the address that carries it is ever written anywhere.
  Future<WebSocket> openConsole(
    String path, {
    required int port,
    required String ticket,
  }) async {
    if (!UrlUtils.isSecureScheme(baseUrl)) throw const PveInsecureTransport();
    if (onlyAtHome case final service?) throw ServiceOnlyAtHome(service);
    final needed = pveControlFor('GET', path);
    if (!control.allows(needed)) throw PveHeldBack(needed);
    final base = Uri.parse(baseUrl);
    final address = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: '${base.path}/api2/json$path',
      queryParameters: {'port': '$port', 'vncticket': ticket},
    );
    final client = buildPinnedHttpClient(
      pinnedFingerprint: certFingerprint,
      pinnedHost: base.host,
      pinnedPort: base.port,
    );
    try {
      return await dial(address, client);
    } on WebSocketException {
      // Its message carries the address, ticket and all.
      throw const PveConsoleRefused();
    } on HttpException {
      // So does this one: a server that hangs up before it has answered.
      throw const PveConsoleRefused();
    } finally {
      client.close();
    }
  }

  /// The upgrade itself. Overridden only by the loopback tests, which cannot
  /// speak TLS: everything before it runs as it does in the app.
  @visibleForTesting
  Future<WebSocket> dial(Uri address, HttpClient client) => WebSocket.connect(
    address.toString(),
    protocols: const ['binary'],
    headers: {...accessHeaders, 'Authorization': _authorization},
    customClient: NoRedirectUpgradeClient(client),
  );
}

/// The client was closed while it followed a task: the connection changed, and
/// the task goes on without it.
class PveClientClosed implements Exception, ClientClosedFailure {
  const PveClientClosed();
}

/// Proxmox prepared a console and then would not open it.
class PveConsoleRefused
    implements Exception, HasFailureReason, HasFailureDetail {
  const PveConsoleRefused();

  @override
  ServiceFailureReason get reason => ServiceFailureReason.unknown;

  @override
  String get failureDetail =>
      'Proxmox prepared the console and then refused the connection. A proxy '
      'in front of it has to let WebSockets through.';
}

/// The address Proxmox is asked at. One copied out of its web page carries the
/// page it was on (`https://pve:8006/#v1:0:18:4:::::::`), which is cut.
String pveBaseUrl(String typed) =>
    UrlUtils.normalizeBaseUrl(typed.split('#').first);

/// A name inside a path: a volume's has slashes and a colon.
String pveSegment(String name) => Uri.encodeComponent(name);

/// Proxmox writes a flag as 1 or 0.
Object _wire(Object value) => switch (value) {
  bool() => value ? 1 : 0,
  _ => value,
};

/// A read's parameters, without the ones that are not set.
Map<String, dynamic> pveParameters(Map<String, Object?> values) => {
  for (final MapEntry(:key, :value) in values.entries)
    if (value != null) key: _wire(value),
};

/// A write's parameters as Proxmox reads them on every release: a web form,
/// with a list's name said once for each of its entries.
String encodePveForm(Map<String, Object?> values) => [
  for (final MapEntry(:key, :value) in values.entries)
    for (final entry in value is Iterable<Object?> ? value : [value])
      if (entry != null) _pair(key, _wire(entry)),
].join('&');

String _pair(String key, Object value) =>
    '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent('$value')}';
