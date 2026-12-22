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

/// Portainer CE and BE, over the REST API with an access token
/// (`X-API-Key: ptr_…`). Written against 2.45.6.
///
/// Portainer knows only the stacks it created, and its containers come from
/// Docker itself through its proxy (`/endpoints/{id}/docker/…`). It has no
/// restart for a stack, so ours restarts the containers.
class PortainerClient implements ContainerManagerClient {
  PortainerClient({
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
       );

  final ApiClient _api;

  @visibleForTesting
  // ignore: invalid_use_of_visible_for_testing_member
  Dio get dio => _api.dio;

  @override
  ServiceKey get service => ServiceKey.portainer;

  @override
  void close() => _api.close(force: true);

  @override
  Future<String?> getVersion() async {
    final response = await _api.get('/api/system/status');
    requireProbeIdentity(service, response.data, url: _api.baseUrl);
    return stringOrNull(mapOrNull(response.data)?['Version']);
  }

  @override
  Future<List<ContainerHost>> getHosts() async {
    // A snapshot of every host rides along unless it is declined, and nothing
    // here reads it.
    final response = await _api.get(
      '/api/endpoints',
      queryParameters: const {'excludeSnapshots': true},
    );
    return [
      for (final row in mapRows(response.data))
        if (_dockerTypes.contains(intOrNull(row['Type'])))
          ContainerHost(
            id: '${row['Id']}',
            name: stringOrNull(row['Name']) ?? 'Environment ${row['Id']}',
            // An edge agent calls home instead of being called, so its status
            // never moves and its heartbeat is the answer.
            answering: intOrNull(row['Type']) == _edgeAgent
                ? row['Heartbeat'] == true
                : intOrNull(row['Status']) != 2,
          ),
    ];
  }

  @override
  Future<ContainerSnapshot> getSnapshot(String hostId) async {
    final (stacks, containers) = await (
      _api.get('/api/stacks'),
      _api.get(
        '${_docker(hostId)}/containers/json',
        queryParameters: const {'all': 1},
      ),
    ).wait;
    return ContainerSnapshot.of(
      [
        for (final row in mapRows(stacks.data))
          if ('${row['EndpointId']}' == hostId &&
              intOrNull(row['Type']) != _kubernetesStack)
            _stackFrom(row),
      ],
      [
        for (final row in mapRows(containers.data))
          ?containerFromWire(row, isManager: _isManager),
      ],
    );
  }

  static ReportedStack _stackFrom(Map<String, dynamic> row) {
    final compose = intOrNull(row['Type']) == _composeStack;
    return ReportedStack(
      id: '${row['Id']}',
      name: stringOrNull(row['Name']) ?? 'Stack ${row['Id']}',
      condition: switch (intOrNull(row['Status'])) {
        // 1 is "active", which only says nobody stopped it from Portainer: a
        // stack whose containers are gone is still active. Its containers say
        // whether it runs, so with none of them it does not.
        1 || 2 => StackCondition.stopped,
        3 => StackCondition.deploying,
        _ => StackCondition.unknown,
      },
      verbs: {
        StackVerb.start,
        StackVerb.stop,
        StackVerb.restart,
        // A stack kept in git is redeployed from its repository, through a
        // route that takes the repository's credentials: not ours to send.
        if (compose && row['GitConfig'] == null) StackVerb.update,
      },
    );
  }

  @override
  Future<String?> getCompose(String hostId, String stackId) async {
    final response = await _api.get('/api/stacks/$stackId/file');
    return stringOrNull(mapOrNull(response.data)?['StackFileContent']);
  }

  @override
  Future<void> runStack(
    String hostId,
    ManagedStack stack,
    StackVerb verb,
  ) => withRefusalReason(
    () => switch (verb) {
      StackVerb.start || StackVerb.stop => _api.post(
        '/api/stacks/${stack.id}/${verb.name}',
        queryParameters: {'endpointId': hostId},
        receiveTimeout: kContainerCommandTimeout,
      ),
      // Portainer has no restart for a stack. Its containers restart together,
      // as `docker compose restart` does it.
      StackVerb.restart => Future.wait([
        for (final container in stack.containers)
          if (container.isUp) _container(hostId, container.id, 'restart'),
      ]),
      StackVerb.update => _update(hostId, stack.id),
    },
    reasonOf: _reasonOf,
  );

  /// Redeploys the stack from the file it already has, pulling its images.
  ///
  /// The API takes the whole stack back, so the file and the variables are
  /// read first and sent as they are. Portainer answers at once and deploys
  /// afterwards.
  Future<void> _update(String hostId, String stackId) async {
    final (stack, file) = await (
      _api.get('/api/stacks/$stackId'),
      _api.get('/api/stacks/$stackId/file'),
    ).wait;
    await _api.put(
      '/api/stacks/$stackId',
      queryParameters: {'endpointId': hostId},
      data: {
        'stackFileContent': mapOrNull(file.data)?['StackFileContent'],
        'env': mapOrNull(stack.data)?['Env'] ?? const <Object>[],
        'prune': false,
        'pullImage': true,
      },
    );
  }

  @override
  Future<void> runContainer(
    String hostId,
    ContainerRef container,
    ContainerVerb verb,
  ) => withRefusalReason(
    () => _container(hostId, container.id, verb.name),
    reasonOf: _reasonOf,
  );

  /// Docker answers 304 for a container that is already in the state it was
  /// asked for, which is what was wanted.
  Future<void> _container(String hostId, String id, String command) async {
    try {
      await _api.post(
        '${_docker(hostId)}/containers/$id/$command',
        receiveTimeout: kContainerCommandTimeout,
      );
    } on DioException catch (error) {
      if (error.response?.statusCode != 304) rethrow;
    }
  }

  @override
  Future<List<LogLine>> getLog(
    String hostId,
    ContainerRef container, {
    int lines = kContainerLogLines,
  }) async {
    final response = await _api.getBytes(
      '${_docker(hostId)}/containers/${container.id}/logs',
      queryParameters: {
        'stdout': 1,
        'stderr': 1,
        'timestamps': 1,
        'tail': lines,
      },
    );
    return logLinesOfFrames(response.data ?? const []);
  }

  static String _docker(String hostId) => '/api/endpoints/$hostId/docker';

  static bool _isManager(String image) => runsImage(image, _ownImages);
}

/// Portainer's stack and environment types (`api/portainer.go`).
const int _composeStack = 2;
const int _kubernetesStack = 3;
const int _edgeAgent = 4;

/// The environments with Docker behind them: by socket or address, by agent,
/// and by edge agent. The rest are Azure and Kubernetes.
const Set<int> _dockerTypes = {1, 2, _edgeAgent};

/// Its own image and its agent's: a host with a stopped agent is out of reach
/// until somebody starts it there.
const Set<String> _ownImages = {
  'portainer/portainer',
  'portainer/portainer-ce',
  'portainer/portainer-ee',
  'portainer/agent',
};

/// Portainer's own errors carry `message` and `details`, Docker's (through the
/// proxy) only `message`. The details are the reason, the message what failed.
String? _reasonOf(Object? body) {
  final json = mapOrNull(body);
  return stringOrNull(json?['details']) ?? stringOrNull(json?['message']);
}
