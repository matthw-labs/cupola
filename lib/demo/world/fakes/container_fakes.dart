/// Portainer, Dockhand, Komodo and Arcane over the hosts of
/// `docker_world.dart`.
///
/// Every shape here is the one a live server of July to December 2026 answered
/// with (Portainer 2.45.6, Dockhand 1.0.62, Komodo 2.4.0, Arcane 3.4.2), cut to
/// the fields the app reads.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cupola/demo/world/config_profile.dart';
import 'package:cupola/demo/world/docker_world.dart';
import 'package:cupola/demo/world/fake_socket.dart';
import 'package:cupola/demo/world/profile_network.dart';
import 'package:cupola/demo/world/service_fakes.dart';

/// What the four share: the containers as the world stands now, and a command
/// carried out on them.
abstract class _ContainerManagerFake extends ServiceFake {
  const _ContainerManagerFake();

  List<WorldDockerHost> hosts(ServerContext c) => worldDockerHosts(c.server.id);

  /// The containers of [stack] that exist now: a stack that was taken down has
  /// none until it is started.
  List<WorldDockerContainer> containersOf(
    ServerContext c,
    WorldDockerStack stack,
  ) => [
    for (final container in stack.containers)
      if (_changes(c)[container.name] != _gone) container,
  ];

  List<(WorldDockerStack?, WorldDockerContainer)> everyContainer(
    ServerContext c,
    WorldDockerHost host,
  ) => [
    for (final stack in host.stacks)
      for (final container in containersOf(c, stack)) (stack, container),
    for (final container in host.alone) (null, container),
  ];

  /// What the demo's visitor changed, by container name. Empty for a world that
  /// answers as it was written.
  Map<String, String> _changes(ServerContext c) =>
      c.life?.containers(c.server.id) ?? const {};

  WorldContainerState stateOf(
    ServerContext c,
    WorldDockerContainer container,
  ) => switch (_changes(c)[container.name]) {
    _started => WorldContainerState.up,
    _stopped => WorldContainerState.stopped,
    _ => container.state,
  };

  String ageOf(ServerContext c, WorldDockerContainer container) =>
      _changes(c).containsKey(container.name) ? '5 seconds' : container.age;

  void change(
    ServerContext c,
    Iterable<WorldDockerContainer> containers,
    String to,
  ) {
    final life = c.life;
    if (life == null) return;
    for (final container in containers) {
      life.containers(c.server.id)[container.name] = to;
    }
  }

  /// Carries out `start`, `stop`, `restart` or `down` as the four spell them.
  void run(
    ServerContext c,
    Iterable<WorldDockerContainer> containers,
    String command,
  ) => change(c, containers, switch (command) {
    'stop' => _stopped,
    'down' => _gone,
    _ => _started,
  });

  /// Docker's own line, `Up 3 days (healthy)`.
  String statusOf(ServerContext c, WorldDockerContainer container) {
    final age = ageOf(c, container);
    return switch (stateOf(c, container)) {
      WorldContainerState.up => 'Up $age',
      WorldContainerState.healthy => 'Up $age (healthy)',
      WorldContainerState.unhealthy => 'Up $age (unhealthy)',
      WorldContainerState.restarting => 'Restarting (1) $age ago',
      WorldContainerState.crashed => 'Exited (1) $age ago',
      WorldContainerState.stopped => 'Exited (143) $age ago',
    };
  }

  /// Docker's one word beside it.
  String wordOf(ServerContext c, WorldDockerContainer container) =>
      switch (stateOf(c, container)) {
        WorldContainerState.restarting => 'restarting',
        WorldContainerState.crashed || WorldContainerState.stopped => 'exited',
        _ => 'running',
      };

  String healthOf(ServerContext c, WorldDockerContainer container) =>
      switch (stateOf(c, container)) {
        WorldContainerState.healthy => 'healthy',
        WorldContainerState.unhealthy => 'unhealthy',
        _ => 'none',
      };

  /// How many of a stack's containers are up.
  int upIn(ServerContext c, WorldDockerStack stack) => [
    for (final container in containersOf(c, stack))
      if (stateOf(c, container).isUp) container,
  ].length;

  List<JsonMap> portsOf(ServerContext c, WorldDockerContainer container) => [
    if (stateOf(c, container).isUp)
      for (final port in container.ports.entries) ...[
        // Docker says it twice, once for each family of address.
        for (final ip in const ['0.0.0.0', '::'])
          {
            'IP': ip,
            'PrivatePort': port.value,
            'PublicPort': port.key,
            'Type': 'tcp',
          },
      ],
  ];

  JsonMap labelsOf(WorldDockerStack? stack, WorldDockerContainer container) => {
    if (stack != null) 'com.docker.compose.project': stack.name,
    if (stack != null) 'com.docker.compose.service': container.service,
  };

  WorldDockerContainer? containerBy(ServerContext c, String idOrName) {
    for (final host in hosts(c)) {
      for (final (_, container) in everyContainer(c, host)) {
        if (container.id == idOrName || container.name == idOrName) {
          return container;
        }
      }
    }
    return null;
  }

  /// The log, each line stamped a few seconds after the one before it and the
  /// last one just now.
  List<String> logOf(ServerContext c, WorldDockerContainer container) {
    final lines = container.log.isEmpty
        ? [
            'Starting ${container.service ?? container.name}',
            'Configuration loaded',
            'Listening on ${container.ports.values.firstOrNull ?? 'the '
                    'internal network'}',
          ]
        : container.log;
    return [
      for (final (index, line) in lines.indexed)
        '${c.ago(Duration(seconds: 4 * (lines.length - index)))} $line',
    ];
  }
}

const _started = 'started';
const _stopped = 'stopped';
const _gone = 'gone';

const _unauthorizedProblem = {
  'title': 'Unauthorized',
  'status': 401,
  'detail': 'Unauthorized: valid authentication required',
};

/// Portainer CE. A stack it did not create is not in its list, and its
/// containers are.
class PortainerFake extends _ContainerManagerFake {
  const PortainerFake();

  @override
  bool isPublic(NetworkRequest request) => request.path == '/api/system/status';

  @override
  NetworkReply refuseKey(NetworkRequest request) => NetworkReply.json({
    'message': 'A valid authorization token is missing',
    'details': 'Unauthorized',
  }, status: 401);

  @override
  NetworkReply refuseWrite(NetworkRequest request) => NetworkReply.json({
    'message': 'Permission denied to access environment',
    'details': 'Access denied to resource',
  }, status: 403);

  /// The stacks it created, by the number it gives each, over all its hosts.
  List<(int, int, WorldDockerStack)> _stacks(ServerContext c) {
    var id = 0;
    return [
      for (final (index, host) in hosts(c).indexed)
        for (final stack in host.stacks)
          if (stack.managed) (++id, index + 1, stack),
    ];
  }

  @override
  NetworkReply? answer(NetworkRequest r, ServerContext c) {
    if (route(r, 'GET', '/api/system/status')) {
      return NetworkReply.json({
        'Version': '2.45.6',
        'InstanceID': '6f9d2c1e-3b7a-4f58-9a0e-1c5d7e9b2a40',
      });
    }
    if (route(r, 'GET', '/api/endpoints')) {
      return NetworkReply.json([
        for (final (index, host) in hosts(c).indexed)
          {
            'Id': index + 1,
            'Name': host.name,
            'Type': index == 0 ? 1 : 2,
            'Status': 1,
          },
      ]);
    }
    if (route(r, 'GET', '/api/stacks')) {
      return NetworkReply.json([
        for (final (id, endpoint, stack) in _stacks(c))
          _stackJson(c, id, endpoint, stack),
      ]);
    }
    if (_stackPath.firstMatch(r.path) case final match?) {
      return _stackAnswer(r, c, int.parse(match.group(1)!), match.group(2));
    }
    if (_dockerPath.firstMatch(r.path) case final match?) {
      final host = hosts(c).elementAtOrNull(int.parse(match.group(1)!) - 1);
      return host == null ? null : _docker(r, c, host, match.group(2)!);
    }
    return null;
  }

  static final _stackPath = RegExp(r'^/api/stacks/(\d+)(?:/(\w+))?$');
  static final _dockerPath = RegExp(
    r'^/api/endpoints/(\d+)/docker/containers/(.+)$',
  );

  /// Active (1) until somebody stops it from Portainer, whose stop takes the
  /// containers away: one whose containers only stopped is active still.
  JsonMap _stackJson(
    ServerContext c,
    int id,
    int endpoint,
    WorldDockerStack stack,
  ) => {
    'Id': id,
    'Name': stack.name,
    'Type': 2,
    'EndpointId': endpoint,
    'Env': const <Object?>[],
    'Status': containersOf(c, stack).isEmpty ? 2 : 1,
    'GitConfig': null,
  };

  NetworkReply? _stackAnswer(
    NetworkRequest r,
    ServerContext c,
    int id,
    String? part,
  ) {
    final found = _stacks(c).where((entry) => entry.$1 == id).firstOrNull;
    if (found == null) {
      return NetworkReply.json({
        'message': 'Unable to find a stack with the specified identifier',
        'details': 'object not found inside the database',
      }, status: 404);
    }
    final (_, endpoint, stack) = found;
    switch ((r.method, part)) {
      case ('GET', null):
        break;
      case ('GET', 'file'):
        return NetworkReply.json({'StackFileContent': stack.compose});
      // It starts only what it stopped itself (measured on 2.45.6).
      case ('POST', 'start') when containersOf(c, stack).isNotEmpty:
        return NetworkReply.json({
          'message': 'Stack is already active',
          'details': 'Stack is already active',
        }, status: 409);
      case ('POST', 'start'):
        run(c, stack.containers, 'start');
      // Portainer's stop is a `compose down`.
      case ('POST', 'stop'):
        run(c, stack.containers, 'down');
      case ('PUT', null):
        run(c, stack.containers, 'start');
      default:
        return null;
    }
    return NetworkReply.json(_stackJson(c, id, endpoint, stack));
  }

  NetworkReply? _docker(
    NetworkRequest r,
    ServerContext c,
    WorldDockerHost host,
    String rest,
  ) {
    if (rest == 'json') {
      return NetworkReply.json([
        for (final (stack, container) in everyContainer(c, host))
          {
            'Id': container.id,
            'Names': ['/${container.name}'],
            'Image': container.image,
            'State': wordOf(c, container),
            'Status': statusOf(c, container),
            'Ports': portsOf(c, container),
            'Labels': labelsOf(stack, container),
          },
      ]);
    }
    final [id, ...command] = rest.split('/');
    final container = containerBy(c, id);
    if (container == null) {
      return NetworkReply.json({
        'message': 'No such container: $id',
      }, status: 404);
    }
    if (command.firstOrNull == 'logs') {
      return NetworkReply.bytes(
        dockerFrames(logOf(c, container)),
        contentType: 'application/vnd.docker.multiplexed-stream',
      );
    }
    if (r.method != 'POST' || command.isEmpty) return null;
    run(c, [container], command.first);
    return const NetworkReply(204);
  }
}

/// [lines] as Docker frames them on standard output: eight bytes that say the
/// stream and the length, then the text.
List<int> dockerFrames(List<String> lines) {
  final bytes = BytesBuilder();
  for (final line in lines) {
    final text = utf8.encode('$line\n');
    final header = ByteData(8)
      ..setUint8(0, 1)
      ..setUint32(4, text.length);
    bytes
      ..add(header.buffer.asUint8List())
      ..add(text);
  }
  return bytes.takeBytes();
}

/// Dockhand. It lists every project on the host, and says of one it has the
/// Compose file for where the file comes from.
class DockhandFake extends _ContainerManagerFake {
  const DockhandFake();

  @override
  bool isPublic(NetworkRequest request) =>
      request.path == '/api/auth/session' || request.path == '/api/changelog';

  @override
  NetworkReply refuseKey(NetworkRequest request) => NetworkReply.json({
    'error': 'Unauthorized',
    'message': 'Authentication required',
  }, status: 401);

  @override
  NetworkReply refuseWrite(NetworkRequest request) =>
      NetworkReply.json({'error': 'Permission denied'}, status: 403);

  @override
  NetworkReply? answer(NetworkRequest r, ServerContext c) {
    switch (r.path) {
      case '/api/auth/session':
        return NetworkReply.json({'authenticated': false, 'authEnabled': true});
      case '/api/changelog':
        return NetworkReply.json([
          {'version': '1.0.62', 'date': '2026-12-20', 'comingSoon': false},
        ]);
      case '/api/environments':
        return NetworkReply.json([
          for (final (index, host) in hosts(c).indexed)
            {
              'id': index + 1,
              'name': host.name,
              'connectionType': 'socket',
              'updateCheckEnabled': true,
            },
        ]);
    }
    final at = int.tryParse(r.query['env'] ?? '');
    final host = at == null ? null : hosts(c).elementAtOrNull(at - 1);
    if (host == null) return null;
    if (route(r, 'GET', '/api/stacks')) {
      return NetworkReply.json([
        for (final stack in host.stacks) _stackJson(c, stack),
      ]);
    }
    if (route(r, 'GET', '/api/containers')) {
      return NetworkReply.json([
        for (final (stack, container) in everyContainer(c, host))
          {
            'id': container.id,
            'name': container.name,
            'image': container.image,
            'state': wordOf(c, container),
            'status': statusOf(c, container),
            'health': healthOf(c, container),
            'ports': portsOf(c, container),
            'labels': labelsOf(stack, container),
            'ownContainer': false,
          },
      ]);
    }
    final [_, _, kind, name, ...command] = [...r.path.split('/'), ''];
    if (command.isEmpty || command.first.isEmpty) return null;
    if (kind == 'containers') {
      final container = containerBy(c, name);
      if (container == null) return null;
      if (command.first == 'logs') {
        return NetworkReply.json({
          'logs': '${logOf(c, container).join('\n')}\n',
        });
      }
      if (r.method != 'POST') return null;
      run(c, [container], command.first);
      return NetworkReply.json({'success': true});
    }
    final stack = host.stacks
        .where((stack) => stack.name == Uri.decodeComponent(name))
        .firstOrNull;
    if (kind != 'stacks' || stack == null) return null;
    if (command.first == 'compose') {
      return NetworkReply.json({
        'content': stack.compose,
        'composePath': '/app/data/stacks/${host.name}/${stack.name}',
      });
    }
    if (r.method != 'POST') return null;
    run(c, stack.containers, command.first);
    return NetworkReply.json({'success': true, 'output': ''});
  }

  JsonMap _stackJson(ServerContext c, WorldDockerStack stack) {
    final up = upIn(c, stack);
    return {
      'name': stack.name,
      'status': up == 0
          ? 'stopped'
          : up == stack.containers.length
          ? 'running'
          : 'partial',
      'containerDetails': [
        for (final container in containersOf(c, stack))
          {
            'id': container.id,
            'name': container.name,
            'updateAvailable': container.update,
          },
      ],
      if (stack.managed) 'sourceType': 'internal',
    };
  }
}

/// Komodo: everything a POST named after what it does, and every command an
/// update to follow. These are complete when they are answered.
class KomodoFake extends _ContainerManagerFake {
  const KomodoFake();

  @override
  bool isWrite(NetworkRequest request) => request.path.startsWith('/execute/');

  @override
  NetworkReply refuseKey(NetworkRequest request) => NetworkReply.json({
    'error': 'Invalid client credentials',
    'trace': const <Object?>[],
  }, status: 401);

  @override
  NetworkReply refuseWrite(NetworkRequest request) => NetworkReply.json({
    'error': 'User does not have required permissions on this Stack.',
    'trace': const <Object?>[],
  }, status: 403);

  static String _serverId(int index) =>
      '6b2995f3efe856d009e6${(0x1000 + index).toRadixString(16)}';

  static String _stackId(WorldDockerStack stack) => stack.name.codeUnits
      .map((unit) => unit.toRadixString(16))
      .join()
      .padRight(24, '0')
      .substring(0, 24);

  @override
  NetworkReply? answer(NetworkRequest r, ServerContext c) {
    final body = r.json;
    final params = body is Map ? body : const <Object?, Object?>{};
    final [_, area, call, ...] = [...r.path.split('/'), '', ''];
    if (r.method != 'POST') return null;
    if (area == 'execute') return _execute(c, call, params);
    if (area != 'read') return null;
    switch (call) {
      case 'GetVersion':
        return NetworkReply.json({'version': '2.4.0'});
      case 'ListServers':
        return NetworkReply.json([
          for (final (index, host) in hosts(c).indexed)
            {
              'id': _serverId(index),
              'type': 'Server',
              'name': host.name,
              'info': {'state': 'Ok', 'version': '2.4.0'},
            },
        ]);
      case 'ListStacks':
        return NetworkReply.json([
          for (final (index, host) in hosts(c).indexed)
            for (final stack in host.stacks)
              if (stack.managed)
                {
                  'id': _stackId(stack),
                  'type': 'Stack',
                  'name': stack.name,
                  'info': {
                    'server_id': _serverId(index),
                    'state': _stateOf(c, stack),
                    'services': [
                      for (final container in stack.containers)
                        {
                          'service': container.service,
                          'image': container.image,
                          'update_available': container.update,
                        },
                    ],
                  },
                },
        ]);
      case 'ListDockerContainers':
        final host = _hostBy(c, params['server']);
        if (host == null) return null;
        return NetworkReply.json([
          for (final (stack, container) in everyContainer(c, host))
            {
              'id': container.id,
              'name': container.name,
              'image': container.image,
              'state': wordOf(c, container),
              'status': statusOf(c, container),
              'health': healthOf(c, container),
              'ports': portsOf(c, container),
              'compose_project': ?stack?.name,
            },
        ]);
      case 'GetStack':
        final stack = _stackBy(c, params['stack']);
        if (stack == null) return null;
        return NetworkReply.json({
          '_id': {r'$oid': _stackId(stack)},
          'name': stack.name,
          'info': {
            'deployed_project_name': stack.name,
            'deployed_contents': [
              {'path': 'compose.yaml', 'contents': stack.compose},
            ],
          },
          'config': {'project_name': '', 'file_contents': stack.compose},
        });
      case 'GetContainerLog':
        final container = containerBy(c, '${params['container']}');
        if (container == null) return null;
        return NetworkReply.json({
          'stdout': '${logOf(c, container).join('\n')}\n',
          'stderr': '',
          'success': true,
        });
    }
    return null;
  }

  NetworkReply? _execute(
    ServerContext c,
    String call,
    Map<Object?, Object?> params,
  ) {
    final targets = params['stack'] != null
        ? _stackBy(c, params['stack'])?.containers
        : [?containerBy(c, '${params['container']}')];
    if (targets == null || targets.isEmpty) return null;
    // `StopStack`, `RestartContainer`, `DeployStack`, `PullStack`.
    if (!call.startsWith('Pull')) {
      run(c, targets, call.startsWith('Stop') ? 'stop' : 'start');
    }
    return NetworkReply.json({
      '_id': {r'$oid': '6b2997181248f532fbd613f4'},
      'operation': call,
      'success': true,
      'logs': const <Object?>[],
      'status': 'Complete',
    });
  }

  String _stateOf(ServerContext c, WorldDockerStack stack) {
    final present = containersOf(c, stack).length;
    final up = upIn(c, stack);
    return present == 0
        ? 'down'
        : up == 0
        ? 'stopped'
        : up == present
        ? 'running'
        : 'unhealthy';
  }

  WorldDockerHost? _hostBy(ServerContext c, Object? id) => [
    for (final (index, host) in hosts(c).indexed)
      if (_serverId(index) == id) host,
  ].firstOrNull;

  WorldDockerStack? _stackBy(ServerContext c, Object? id) => [
    for (final host in hosts(c))
      for (final stack in host.stacks)
        if (_stackId(stack) == id) stack,
  ].firstOrNull;
}

/// Arcane 3: agents, projects, commands in a parameter, a deployment as a
/// stream of lines and a log over a WebSocket.
class ArcaneFake extends _ContainerManagerFake {
  const ArcaneFake();

  @override
  bool isPublic(NetworkRequest request) => request.path == '/api/app/version';

  @override
  NetworkReply refuseKey(NetworkRequest request) =>
      NetworkReply.json(_unauthorizedProblem, status: 401);

  @override
  NetworkReply refuseWrite(NetworkRequest request) => NetworkReply.json({
    'title': 'Forbidden',
    'status': 403,
    'detail': 'Forbidden: insufficient permissions',
  }, status: 403);

  static final _agentPath = RegExp(r'^/api/agents/(\d+)/(.+)$');

  static NetworkReply _page(List<JsonMap> rows) => NetworkReply.json({
    'success': true,
    'data': rows,
    'pagination': {
      'totalPages': 1,
      'totalItems': rows.length,
      'currentPage': 1,
      'itemsPerPage': 100,
    },
  });

  @override
  NetworkReply? answer(NetworkRequest r, ServerContext c) {
    if (route(r, 'GET', '/api/app/version')) {
      return NetworkReply.json({
        'currentVersion': 'v3.4.2',
        'displayVersion': 'v3.4.2',
        'updateAvailable': false,
      });
    }
    if (route(r, 'GET', '/api/agents')) {
      return _page([
        for (final (index, host) in hosts(c).indexed)
          {
            'id': '$index',
            'name': host.name,
            'status': 'online',
            'enabled': true,
          },
      ]);
    }
    final match = _agentPath.firstMatch(r.path);
    if (match == null) return null;
    final host = hosts(c).elementAtOrNull(int.parse(match.group(1)!));
    if (host == null) return null;
    final [kind, ...rest] = match.group(2)!.split('/');
    final action = r.query['action'] ?? '';
    switch ((r.method, kind, rest)) {
      case ('GET', 'projects', []):
        return _page([
          for (final stack in host.stacks)
            if (stack.managed) _projectJson(c, stack),
        ]);
      case ('GET', 'containers', []):
        return _page([
          for (final (stack, container) in everyContainer(c, host))
            {
              'id': container.id,
              'names': [container.name],
              'image': container.image,
              'state': wordOf(c, container),
              'status': statusOf(c, container),
              'ports': [
                for (final port in portsOf(c, container))
                  {
                    'privatePort': port['PrivatePort'],
                    'publicPort': port['PublicPort'],
                    'type': port['Type'],
                  },
              ],
              'labels': labelsOf(stack, container),
              'updateInfo': {'hasUpdate': container.update},
            },
        ]);
      case ('GET', 'projects', [final id, 'compose']):
        final stack = _stackBy(host, id);
        return stack == null
            ? null
            : NetworkReply.json({
                'success': true,
                'data': {'id': id, 'composeContent': stack.compose},
              });
      case ('POST', 'projects', [final id, 'deploy']):
        final stack = _stackBy(host, id);
        if (stack == null) return null;
        run(c, stack.containers, action);
        return const NetworkReply(
          200,
          body: '{"phase":"begin"}\n{"done":true}\n',
          contentType: 'application/x-ndjson',
        );
      case ('POST', 'projects', [final id]):
        final stack = _stackBy(host, id);
        if (stack == null) return null;
        run(c, stack.containers, action);
        return _done;
      case ('POST', 'containers', [final id]):
        final container = containerBy(c, id);
        if (container == null) return null;
        run(c, [container], action);
        return _done;
    }
    return null;
  }

  static final _done = NetworkReply.json({
    'success': true,
    'data': {'message': 'Done'},
  });

  JsonMap _projectJson(ServerContext c, WorldDockerStack stack) {
    final up = upIn(c, stack);
    return {
      'id': stack.name,
      'name': stack.name,
      'status': up == 0
          ? 'stopped'
          : up == stack.containers.length
          ? 'running'
          : 'partially running',
      'runtimeServices': [
        for (final container in containersOf(c, stack))
          {'name': container.service, 'containerId': container.id},
      ],
      'updateInfo': {
        'hasUpdate': stack.containers.any((container) => container.update),
      },
    };
  }

  WorldDockerStack? _stackBy(WorldDockerHost host, String id) =>
      host.stacks.where((stack) => stack.name == id).firstOrNull;

  static final _logPath = RegExp(r'/ws/containers/([0-9a-f]+)/logs$');

  @override
  WebSocketPeer? upgrade(NetworkRequest request, ServerContext context) {
    final id = _logPath.firstMatch(request.path)?.group(1);
    final container = id == null ? null : containerBy(context, id);
    return container == null ||
            context.behaviour == ConnectionBehaviour.refusesKey
        ? null
        : _ArcaneLogPeer(logOf(context, container));
  }
}

/// The tail of a log, a frame a line, and then the server hangs up.
class _ArcaneLogPeer extends WebSocketPeer {
  _ArcaneLogPeer(this.lines);

  final List<String> lines;

  @override
  void onOpen() {
    lines.forEach(send);
    close();
  }

  @override
  void onText(String text) {}
}
