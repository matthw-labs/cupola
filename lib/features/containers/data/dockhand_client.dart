import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/data/docker_wire.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/settings/domain/probe_identity.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Dockhand, over its REST API with a personal token
/// (`Authorization: Bearer dh_…`). Written against 1.0.62.
///
/// It lists every Compose project on the host, its own or not, and starts,
/// stops and restarts them all; only a stack whose Compose file it knows can be
/// updated.
///
/// Its commands answer 200 whatever happens and say `success: false` in the
/// body. Asked for JSON, which is all [ApiClient] asks for, they answer when
/// the work is done instead of handing back a job to follow.
class DockhandClient implements ContainerManagerClient {
  DockhandClient({
    required String baseUrl,
    required String apiKey,
    String? pinnedCertFingerprint,
    Map<String, String> accessHeaders = const {},
    ServiceKey? onlyAtHome,
  }) : _api = ApiClient.authenticatedBy(
         baseUrl: baseUrl,
         headers: {'Authorization': 'Bearer ${apiKey.trim()}'},
         pinnedCertFingerprint: pinnedCertFingerprint,
         accessHeaders: accessHeaders,
         onlyAtHome: onlyAtHome,
       );

  final ApiClient _api;

  @visibleForTesting
  // ignore: invalid_use_of_visible_for_testing_member
  Dio get dio => _api.dio;

  @override
  ServiceKey get service => ServiceKey.dockhand;

  @override
  void close() => _api.close(force: true);

  /// Dockhand names its version nowhere but in its own list of changes, newest
  /// first, where a release still being written is marked `comingSoon`.
  @override
  Future<String?> getVersion() async {
    final session = await _api.get('/api/auth/session');
    requireProbeIdentity(service, session.data, url: _api.baseUrl);
    final response = await _api.get('/api/changelog');
    for (final entry in mapRows(response.data)) {
      if (entry['comingSoon'] == true) continue;
      return stringOrNull(entry['version']);
    }
    return null;
  }

  /// The list does not say which hosts answer: that comes back with the read
  /// of the host ([_requireHost]).
  @override
  Future<List<ContainerHost>> getHosts() async {
    final response = await _api.get('/api/environments');
    return [
      for (final row in mapRows(response.data))
        ContainerHost(
          id: '${row['id']}',
          name: stringOrNull(row['name']) ?? 'Environment ${row['id']}',
        ),
    ];
  }

  @override
  Future<ContainerSnapshot> getSnapshot(String hostId) async {
    final query = {'env': hostId};
    final (stacks, containers) = await (
      _api.get('/api/stacks', queryParameters: query),
      _api.get('/api/containers', queryParameters: query),
    ).wait;
    _requireHost(stacks);
    _requireHost(containers);

    // The container list has no word about updates; the stack list has it on
    // each of its containers.
    final rows = mapRows(stacks.data);
    final updates = {
      for (final stack in rows)
        for (final detail in mapRows(stack['containerDetails']))
          if (detail['updateAvailable'] == true) '${detail['id']}',
    };
    return ContainerSnapshot.of(
      [for (final row in rows) ?_stackFrom(row)],
      [
        for (final row in mapRows(containers.data))
          ?containerFromWire({
            ...row,
            if (updates.contains('${row['id']}')) 'updateAvailable': true,
          }, isManager: _isManager),
      ],
    );
  }

  static ReportedStack? _stackFrom(Map<String, dynamic> row) {
    final name = stringOrNull(row['name']);
    if (name == null) return null;
    // Where its Compose file comes from: `internal`, `git` or `external` for a
    // stack Dockhand has a file for, and absent for a project it only found
    // running, which it answers cannot be deployed.
    final known = stringOrNull(row['sourceType']) != null;
    return ReportedStack(
      id: name,
      name: name,
      condition: switch (stringOrNull(row['status'])) {
        'running' => StackCondition.running,
        'partial' => StackCondition.partial,
        'stopped' || 'exited' || 'created' => StackCondition.stopped,
        _ => StackCondition.unknown,
      },
      managed: known,
      verbs: {
        StackVerb.start,
        StackVerb.stop,
        StackVerb.restart,
        if (known) StackVerb.update,
      },
    );
  }

  /// An unreachable host answers 200 with an empty list and says so in a
  /// header: read as it stands, a server that is off would have no containers.
  void _requireHost(Response response) {
    if (response.headers.value('x-dockhand-env-error') != null) {
      throw const ContainerHostUnanswered(ServiceKey.dockhand, null);
    }
  }

  @override
  Future<String?> getCompose(String hostId, String stackId) async {
    final response = await _api.get(
      '/api/stacks/${Uri.encodeComponent(stackId)}/compose',
      queryParameters: {'env': hostId},
    );
    return stringOrNull(mapOrNull(response.data)?['content']);
  }

  @override
  Future<void> runStack(String hostId, ManagedStack stack, StackVerb verb) {
    final path = '/api/stacks/${Uri.encodeComponent(stack.id)}';
    return verb == StackVerb.update
        ? _command('$path/deploy', hostId, const {'pull': true})
        : _command('$path/${verb.name}', hostId);
  }

  @override
  Future<void> runContainer(
    String hostId,
    ContainerRef container,
    ContainerVerb verb,
  ) => _command('/api/containers/${container.id}/${verb.name}', hostId);

  Future<void> _command(String path, String hostId, [Object? body]) async {
    final response = await withRefusalReason(
      () => _api.post(
        path,
        queryParameters: {'env': hostId},
        data: body,
        receiveTimeout: kContainerCommandTimeout,
      ),
      reasonOf: _reasonOf,
    );
    final answer = mapOrNull(response.data);
    if (answer?['success'] == false) {
      throw ContainerCommandFailed(_reasonOf(answer));
    }
  }

  @override
  Future<List<LogLine>> getLog(
    String hostId,
    ContainerRef container, {
    int lines = kContainerLogLines,
  }) async {
    final response = await _api.get(
      '/api/containers/${container.id}/logs',
      queryParameters: {'env': hostId, 'tail': lines},
    );
    // It writes the two streams one after the other: without their order, what
    // went wrong would read as the last thing that happened.
    return inWrittenOrder(
      logLinesOf(mapOrNull(response.data)?['logs']?.toString() ?? ''),
    );
  }

  static bool _isManager(String image) => runsImage(image, _ownImages);
}

/// Its own image and the agent it reaches other hosts through.
const Set<String> _ownImages = {'fnsys/dockhand', 'finsys/hawser'};

String? _reasonOf(Object? body) {
  final json = mapOrNull(body);
  return stringOrNull(json?['error']) ?? stringOrNull(json?['message']);
}
