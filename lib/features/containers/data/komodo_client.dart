import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/network/connection_failure.dart';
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

/// Komodo, over its RPC-shaped API with a key and its secret
/// (`X-Api-Key: K_…`, `X-Api-Secret: S_…`). Written against 2.4.0.
///
/// Every call is a POST named after what it does (`/read/ListStacks`,
/// `/execute/StopStack`). A command answers at once with an update to follow,
/// so ours follows it to its end.
///
/// Komodo counts refused pairs, and after five it answers 429 to everybody
/// behind the same address for fifteen seconds, good pairs included. That is
/// said for what it is ([KomodoLockedOut]) rather than as a server fault.
class KomodoClient implements ContainerManagerClient {
  KomodoClient({
    required String baseUrl,
    required String key,
    required String secret,
    String? pinnedCertFingerprint,
    Map<String, String> accessHeaders = const {},
    ServiceKey? onlyAtHome,
    this.followEvery = const Duration(seconds: 1),
  }) : _api = ApiClient.authenticatedBy(
         baseUrl: baseUrl,
         headers: {'X-Api-Key': key.trim(), 'X-Api-Secret': secret.trim()},
         pinnedCertFingerprint: pinnedCertFingerprint,
         accessHeaders: accessHeaders,
         onlyAtHome: onlyAtHome,
       );

  final ApiClient _api;

  /// How often a running command is asked how it is going.
  final Duration followEvery;

  var _closed = false;

  @visibleForTesting
  // ignore: invalid_use_of_visible_for_testing_member
  Dio get dio => _api.dio;

  @override
  ServiceKey get service => ServiceKey.komodo;

  @override
  void close() {
    _closed = true;
    _api.close(force: true);
  }

  Future<Object?> _read(
    String name, [
    Map<String, Object> params = const {},
  ]) async => (await _post('/read/$name', params)).data;

  Future<Response> _post(String path, Map<String, Object> params) async {
    try {
      return await _api.post(path, data: params);
    } on DioException catch (error) {
      if (error.response?.statusCode == 429) throw const KomodoLockedOut();
      rethrow;
    }
  }

  @override
  Future<String?> getVersion() async {
    final body = await _read('GetVersion');
    requireProbeIdentity(service, body, url: _api.baseUrl);
    return stringOrNull(mapOrNull(body)?['version']);
  }

  @override
  Future<List<ContainerHost>> getHosts() async => [
    for (final row in mapRows(await _read('ListServers')))
      if (_serverState(row) != 'Disabled')
        ContainerHost(
          id: '${row['id']}',
          name: stringOrNull(row['name']) ?? 'Server ${row['id']}',
          answering: switch (_serverState(row)) {
            'Ok' => true,
            'NotOk' => false,
            _ => null,
          },
        ),
  ];

  static String? _serverState(Map<String, dynamic> row) =>
      stringOrNull(mapOrNull(row['info'])?['state']);

  @override
  Future<ContainerSnapshot> getSnapshot(String hostId) async {
    final (stacks, containers) = await (
      _read('ListStacks'),
      _read('ListDockerContainers', {'server': hostId}),
    ).wait;
    final rows = [
      for (final row in mapRows(stacks))
        if ('${mapOrNull(row['info'])?['server_id']}' == hostId) row,
    ];
    final running = [
      for (final row in mapRows(containers))
        ?containerFromWire(row, isManager: _isManager),
    ];
    final projects = {
      for (final container in running)
        if (container.project case final project?) composeProjectKey(project),
    };

    // A stack may deploy under a project name of its own, which the short list
    // leaves out: a person who adopted an existing project named it so. The
    // full list, with every Compose file in it, is read only when a stack has
    // no containers under its own name and there is something to find: it is
    // up, or the host has a project no stack here is named for. Stopped counts
    // too. Without its containers a stack somebody stopped looked taken down,
    // and Start deployed it again, with whatever was changed in the file since.
    final own = {for (final row in rows) composeProjectKey('${row['name']}')};
    final unclaimed = projects.difference(own).isNotEmpty;
    final lost = rows.any(
      (row) =>
          !projects.contains(composeProjectKey('${row['name']}')) &&
          (unclaimed || _conditionOf(row) != StackCondition.stopped),
    );
    final names = lost ? await _projectNames() : const <String, String>{};

    return ContainerSnapshot.of([
      for (final row in rows)
        ReportedStack(
          id: '${row['id']}',
          name: stringOrNull(row['name']) ?? '${row['id']}',
          project: names['${row['id']}'],
          condition: _conditionOf(row),
          verbs: StackVerb.values.toSet(),
          updateAvailable: mapRows(
            mapOrNull(row['info'])?['services'],
          ).any((service) => service['update_available'] == true),
        ),
    ], running);
  }

  static StackCondition _conditionOf(Map<String, dynamic> row) =>
      switch (stringOrNull(mapOrNull(row['info'])?['state'])?.toLowerCase()) {
        // `unhealthy` is Komodo's word for a stack whose services do not all
        // agree: some are up, and the containers say which.
        'running' || 'restarting' => StackCondition.running,
        'unhealthy' => StackCondition.partial,
        'deploying' => StackCondition.deploying,
        'stopped' ||
        'paused' ||
        'created' ||
        'dead' ||
        'removing' ||
        'down' => StackCondition.stopped,
        _ => StackCondition.unknown,
      };

  Future<Map<String, String>> _projectNames() async {
    final names = <String, String>{};
    for (final row in mapRows(await _read('ListFullStacks'))) {
      final id = stringOrNull(mapOrNull(row['_id'])?[r'$oid']);
      final name =
          stringOrNull(mapOrNull(row['info'])?['deployed_project_name']) ??
          stringOrNull(mapOrNull(row['config'])?['project_name']);
      if (id != null && name != null) names[id] = name;
    }
    return names;
  }

  /// The file as it was last deployed, or the one written in Komodo for a
  /// stack that was never deployed.
  @override
  Future<String?> getCompose(String hostId, String stackId) async {
    final json = mapOrNull(await _read('GetStack', {'stack': stackId}));
    final deployed = [
      for (final file in mapRows(
        mapOrNull(json?['info'])?['deployed_contents'],
      ))
        ?stringOrNull(file['contents']),
    ];
    if (deployed.isNotEmpty) return deployed.join('\n\n');
    return stringOrNull(mapOrNull(json?['config'])?['file_contents']);
  }

  @override
  Future<void> runStack(String hostId, ManagedStack stack, StackVerb verb) =>
      _execute(
        switch (verb) {
          // Start on a stack that was taken down finds no containers to start:
          // deploying creates them, and does nothing more to one that has them.
          StackVerb.start =>
            stack.containers.isEmpty ? 'DeployStack' : 'StartStack',
          StackVerb.stop => 'StopStack',
          StackVerb.restart => 'RestartStack',
          // Komodo pulls before it deploys unless the stack says otherwise, so
          // the pull is asked for by name.
          StackVerb.update => 'PullStack',
        },
        {'stack': stack.id},
        then: verb == StackVerb.update ? 'DeployStack' : null,
      );

  @override
  Future<void> runContainer(
    String hostId,
    ContainerRef container,
    ContainerVerb verb,
  ) => _execute(
    switch (verb) {
      ContainerVerb.start => 'StartContainer',
      ContainerVerb.stop => 'StopContainer',
      ContainerVerb.restart => 'RestartContainer',
    },
    {'server': hostId, 'container': container.name},
  );

  Future<void> _execute(
    String name,
    Map<String, Object> params, {
    String? then,
  }) async {
    final response = await withRefusalReason(
      () => _post('/execute/$name', params),
      reasonOf: _reasonOf,
    );
    await _follow(mapOrNull(response.data));
    if (then != null) await _execute(then, params);
  }

  /// Asks after an update until Komodo says it is complete, and fails with the
  /// reason of the step that did.
  ///
  /// Komodo has the command by now and carries on without us. A question about
  /// it that gets no answer (the phone changed network, a proxy asked for a
  /// wait) says nothing of the command: it is [KomodoUpdateLost], never a
  /// command that failed.
  Future<void> _follow(Map<String, dynamic>? update) async {
    final id = stringOrNull(mapOrNull(update?['_id'])?[r'$oid']);
    var state = update;
    final asked = Stopwatch()..start();
    while (stringOrNull(state?['status']) != 'Complete') {
      if (id == null) throw const KomodoUpdateLost();
      if (asked.elapsed > kContainerCommandTimeout) {
        throw const KomodoUpdateLost();
      }
      await Future<void>.delayed(followEvery);
      if (_closed) throw const KomodoUpdateLost();
      try {
        state = mapOrNull(await _read('GetUpdate', {'id': id}));
      } catch (_) {
        throw const KomodoUpdateLost();
      }
    }
    if (state?['success'] == true) return;
    final failed = [
      for (final step in mapRows(state?['logs']))
        if (step['success'] == false)
          stringOrNull(step['stderr']) ?? stringOrNull(step['stdout']) ?? '',
    ];
    throw ContainerCommandFailed(failed.lastOrNull);
  }

  /// Asked by the container's name, as Komodo's own pages do: it runs
  /// `docker logs` on the server, which takes either.
  @override
  Future<List<LogLine>> getLog(
    String hostId,
    ContainerRef container, {
    int lines = kContainerLogLines,
  }) async {
    final json = mapOrNull(
      await _read('GetContainerLog', {
        'server': hostId,
        'container': container.name,
        'tail': lines,
        'timestamps': true,
      }),
    );
    // It runs `docker logs` for us and answers 200 whatever came of it: what
    // Docker said about a container that is gone would read as its last line.
    if (json?['success'] == false) {
      throw ContainerCommandFailed(json?['stderr']?.toString());
    }
    // The two streams come apart, each in order; their times put them back
    // together. A line with no time stays after the one above it.
    final out = logLinesOf(json?['stdout']?.toString() ?? '');
    final err = logLinesOf(json?['stderr']?.toString() ?? '');
    return _merge(out, err);
  }

  static bool _isManager(String image) => runsImage(image, _ownImages);
}

/// Its core, and the agent on each server: without that one the server is out
/// of reach until somebody starts it there.
const Set<String> _ownImages = {
  'moghtech/komodo-core',
  'moghtech/komodo-periphery',
  'mbecker20/komodo',
  'mbecker20/periphery',
};

/// A command Komodo took and never said the end of. It may still be running,
/// so the page reads what the server holds.
class KomodoUpdateLost implements Exception, HasFailureReason {
  const KomodoUpdateLost();

  @override
  ServiceFailureReason get reason => ServiceFailureReason.timeout;

  @override
  String toString() => 'KomodoUpdateLost';
}

/// Komodo refused this address after several refused pairs, whoever sent them.
class KomodoLockedOut
    implements
        Exception,
        HasFailureReason,
        HasFailureDetail,
        ServiceRefusedWrite {
  const KomodoLockedOut();

  @override
  ServiceFailureReason get reason => ServiceFailureReason.unauthorized;

  @override
  String get failureDetail =>
      'Komodo refused several keys from this address and asks for a short '
      'wait. Check the key and the secret, then test again.';

  @override
  String toString() => 'KomodoLockedOut';
}

List<LogLine> _merge(List<LogLine> a, List<LogLine> b) {
  if (a.isEmpty) return b;
  if (b.isEmpty) return a;
  final merged = <LogLine>[];
  var i = 0;
  var j = 0;
  while (i < a.length && j < b.length) {
    final left = a[i].timestamp;
    final right = b[j].timestamp;
    final takeLeft = left == null || (right != null && !right.isBefore(left));
    merged.add(takeLeft ? a[i++] : b[j++]);
  }
  return [...merged, ...a.skip(i), ...b.skip(j)];
}

String? _reasonOf(Object? body) => stringOrNull(mapOrNull(body)?['error']);
