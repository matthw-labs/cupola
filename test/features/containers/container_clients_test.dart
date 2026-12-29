/// The four clients over recorded answers: what each asks, what it makes of
/// what comes back, and how a command that did not work says so.
///
/// The fixtures were captured on 21 December 2026 from live servers (Portainer
/// 2.45.6, Dockhand 1.0.62, Komodo 2.4.0, Arcane 3.4.2 and 2.17.3), all on one
/// Docker host with the same two kinds of stack: `media`, which runs, and
/// `lab`, with one container that is unhealthy and one that exited with 3.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/features/containers/data/arcane_client.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/data/dockhand_client.dart';
import 'package:cupola/features/containers/data/komodo_client.dart';
import 'package:cupola/features/containers/data/portainer_client.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';

import '../../test_helpers/fixtures.dart';
import '../../test_helpers/real_network.dart';

typedef _Asked = ({
  String method,
  String path,
  Map<String, String> query,
  Map<String, dynamic> headers,
  Object? body,
  Duration? waits,
});

/// A reply: JSON for a map or a list, the bytes for bytes, the text for text.
class _Reply {
  const _Reply(this.body, {this.status = 200, this.headers = const {}});

  final Object? body;
  final int status;
  final Map<String, List<String>> headers;
}

/// Answers by `METHOD /path`, and 404 to anything it was not told about. A
/// list of replies is given in order, its last one from then on.
class _Server implements HttpClientAdapter {
  _Server(Map<String, Object?> routes) : _routes = {...routes};

  final Map<String, Object?> _routes;
  final List<_Asked> asked = [];

  List<String> get calls => [
    for (final request in asked) '${request.method} ${request.path}',
  ];

  _Asked call(String route) =>
      asked.lastWhere((r) => '${r.method} ${r.path}' == route);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final sent = requestStream == null
        ? const <int>[]
        : (await requestStream.toList()).expand((chunk) => chunk).toList();
    final route = '${options.method} ${options.uri.path}';
    asked.add((
      method: options.method,
      path: options.uri.path,
      query: options.uri.queryParameters,
      headers: {...options.headers},
      body: sent.isEmpty ? null : jsonDecode(utf8.decode(sent)),
      waits: options.receiveTimeout,
    ));
    if (!_routes.containsKey(route)) {
      return _send(const _Reply('404 page not found', status: 404));
    }
    var reply = _routes[route];
    if (reply is List<_Reply>) {
      reply = reply.length > 1 ? reply.removeAt(0) : reply.single;
    }
    return _send(reply is _Reply ? reply : _Reply(reply));
  }

  ResponseBody _send(_Reply reply) {
    final body = reply.body;
    return ResponseBody.fromBytes(
      body is Uint8List
          ? body
          : utf8.encode(body is String ? body : jsonEncode(body)),
      reply.status,
      headers: {
        Headers.contentTypeHeader: [
          body is String ? 'text/plain' : Headers.jsonContentType,
        ],
        ...reply.headers,
      },
    );
  }
}

T _opened<T extends ContainerManagerClient>(T client) {
  addTearDown(client.close);
  return client;
}

PortainerClient _portainer(_Server server) {
  final client = PortainerClient(
    baseUrl: 'https://portainer.test:9443',
    apiKey: 'ptr_example',
    accessHeaders: const {'CF-Access-Client-Id': 'gate'},
  );
  client.dio.httpClientAdapter = server;
  return _opened(client);
}

DockhandClient _dockhand(_Server server) {
  final client = DockhandClient(
    baseUrl: 'http://dockhand.test:3000',
    apiKey: ' dh_example\n',
  );
  client.dio.httpClientAdapter = server;
  return _opened(client);
}

KomodoClient _komodo(_Server server) {
  final client = KomodoClient(
    baseUrl: 'http://komodo.test:9120',
    key: 'K_example',
    secret: 'S_example\n',
    followEvery: Duration.zero,
  );
  client.dio.httpClientAdapter = server;
  return _opened(client);
}

ArcaneClient _arcane(_Server server) {
  final client = ArcaneClient(
    baseUrl: 'http://arcane.test:3552',
    apiKey: 'arc_example',
  );
  client.dio.httpClientAdapter = server;
  return _opened(client);
}

Map<String, Object?> _header(_Asked asked) => {
  for (final entry in asked.headers.entries)
    entry.key.toLowerCase(): entry.value,
};

/// `name: summary` of every stack, the short way to say what was folded, with
/// the separator's no-break space written as a plain one.
Map<String, String> _stacks(ContainerSnapshot snapshot) => {
  for (final stack in snapshot.stacks)
    stack.name: stack.summary.replaceAll('\u00A0', ' '),
};

ManagedStack _stack(
  String id, {
  List<ManagedContainer> containers = const [],
}) => ManagedStack(
  id: id,
  name: id,
  condition: StackCondition.running,
  containers: containers,
  verbs: StackVerb.values.toSet(),
);

const _web = ManagedContainer(
  id: 'c0ffee',
  name: 'media-web-1',
  condition: ContainerCondition.running,
);
const _job = ManagedContainer(
  id: 'decaf0',
  name: 'media-job-1',
  condition: ContainerCondition.stopped,
  exitCode: 0,
);

/// The command was refused with a reason, which is what the person reads.
Matcher _refusedWith(String detail) => isA<ContainerCommandFailed>()
    .having((e) => e.failureDetail, 'what it says', detail)
    .having(writeMayHaveLanded, 'may have landed', isFalse);

ServiceFailureReason _reasonOf(Object error) =>
    classifyConnectionFailure(error);

void main() {
  group('Portainer', () {
    test('proves who answers without the key, then the key', () async {
      final server = _Server({
        'GET /api/system/status': jsonFixture('portainer/system_status.json'),
        'GET /api/endpoints': jsonFixture('portainer/endpoints.json'),
      });

      expect(await _portainer(server).checkCredentialAndVersion(), '2.45.6');
      expect(server.calls, ['GET /api/system/status', 'GET /api/endpoints']);
      final headers = _header(server.call('GET /api/endpoints'));
      expect(headers['x-api-key'], 'ptr_example');
      expect(headers['cf-access-client-id'], 'gate');
    });

    test('a refused key is a refused key', () async {
      final server = _Server({
        'GET /api/endpoints': _Reply(
          jsonFixture('portainer/refused.json'),
          status: 401,
        ),
      });

      await expectLater(
        _portainer(server).getHosts(),
        throwsA(
          predicate((e) => _reasonOf(e!) == ServiceFailureReason.unauthorized),
        ),
      );
    });

    test('lists the hosts with Docker behind them', () async {
      final server = _Server({
        'GET /api/endpoints': [
          for (final (type, status, heartbeat) in const [
            (1, 1, false),
            (2, 2, false),
            (3, 1, false),
            (4, 1, false),
            (4, 1, true),
            (5, 1, false),
          ])
            {
              'Id': type * 10 + (heartbeat ? 1 : 0),
              'Name': 'type $type',
              'Type': type,
              'Status': status,
              'Heartbeat': heartbeat,
            },
        ],
      });

      final hosts = await _portainer(server).getHosts();

      // Azure and Kubernetes have no containers of Docker's to show, and an
      // edge agent answers by its heartbeat.
      expect(
        [for (final host in hosts) (host.id, host.answering)],
        [('10', true), ('20', false), ('40', false), ('41', true)],
      );
      expect(server.asked.single.query, {
        'excludeSnapshots': 'true',
      }, reason: 'the snapshots are megabytes nothing here reads');
    });

    test('reads its own stacks, and the projects it did not create', () async {
      final server = _Server({
        'GET /api/stacks': jsonFixture('portainer/stacks.json'),
        'GET /api/endpoints/2/docker/containers/json': jsonFixture(
          'portainer/containers.json',
        ),
      });

      final snapshot = await _portainer(server).getSnapshot('2');

      expect(_stacks(snapshot), {
        'lab': 'running · 6 containers · not created here',
        'pt-lab': '1 of 2 running · 2 faults',
        'pt-media': 'running · 2 containers',
      });
      expect(snapshot.stack('2')!.verbs, StackVerb.values.toSet());
      // A project somebody else made takes no command as a whole.
      expect(snapshot.stack('compose:lab')!.offeredVerbs, isEmpty);
      expect(snapshot.stack('compose:lab')!.holdsManager, isTrue);
      expect(
        snapshot.containers.where((c) => c.isManagerItself).map((c) => c.name),
        ['lab-portainer-1'],
      );
      expect(
        snapshot.containers.singleWhere((c) => c.name == 'arcane2').project,
        isNull,
      );
    });

    test('leaves out the stacks of another host and of Kubernetes', () async {
      Map<String, Object?> stack(int id, int endpoint, int type, Object? git) =>
          {
            'Id': id,
            'Name': 's$id',
            'Type': type,
            'EndpointId': endpoint,
            'Status': 2,
            'GitConfig': git,
          };
      final server = _Server({
        'GET /api/stacks': [
          stack(1, 2, 2, null),
          stack(2, 7, 2, null),
          stack(3, 2, 3, null),
          stack(4, 2, 2, {'URL': 'https://example.test/repo.git'}),
        ],
        'GET /api/endpoints/2/docker/containers/json': const <Object>[],
      });

      final stacks = (await _portainer(server).getSnapshot('2')).stacks;

      expect([for (final s in stacks) s.name], ['s1', 's4']);
      expect(stacks.first.condition, StackCondition.stopped);
      expect(stacks.first.offeredVerbs, [StackVerb.start, StackVerb.update]);
      // One kept in git is redeployed with the repository's credentials.
      expect(stacks.last.offeredVerbs, [StackVerb.start]);
    });

    test('starts and stops a stack on its host', () async {
      final server = _Server({
        'POST /api/stacks/2/stop': const <String, Object>{},
      });

      await _portainer(server).runStack('5', _stack('2'), StackVerb.stop);

      expect(server.asked.single.query, {'endpointId': '5'});
    });

    test('starts a stack it stopped itself', () async {
      final server = _Server({
        'GET /api/stacks/2': const {'Id': 2, 'Status': 2},
        'POST /api/stacks/2/start': const <String, Object>{},
      });

      await _portainer(server).runStack('5', _stack('2'), StackVerb.start);

      expect(server.calls.last, 'POST /api/stacks/2/start');
      expect(server.asked.last.query, {'endpointId': '5'});
    });

    group('starts a stack that is still active to it', () {
      // It answers `Stack is already active` to a start of its own.
      Map<String, Object?> active({int type = 2, Object? git}) => {
        'Id': 2,
        'Name': 'media',
        'Type': type,
        'EndpointId': 5,
        'Status': 1,
        'Env': const <Object>[],
        'GitConfig': git,
      };
      Map<String, Object?> container(String id, String state) => {
        'Id': id,
        'Names': ['/media-$id-1'],
        'Image': 'nginx',
        'State': state,
        'Status': state == 'running' ? 'Up 2 hours' : 'Exited (1) 1 minute ago',
        'Labels': const {'com.docker.compose.project': 'media'},
      };
      const list = 'GET /api/endpoints/5/docker/containers/json';

      test(
        'by the containers that are down now, not by those of an old row',
        () async {
          final server = _Server({
            'GET /api/stacks/2': active(),
            'GET /api/stacks': [active()],
            list: [container('web', 'running'), container('db', 'exited')],
            'POST /api/endpoints/5/docker/containers/db/start': const _Reply(
              '',
              status: 204,
            ),
          });

          // The row had none: it was drawn before they were there.
          await _portainer(server).runStack('5', _stack('2'), StackVerb.start);

          expect(server.calls.where((call) => call.startsWith('POST')), [
            'POST /api/endpoints/5/docker/containers/db/start',
          ]);
        },
      );

      test('by deploying its file when the containers were removed', () async {
        final server = _Server({
          'GET /api/stacks/2': active(),
          'GET /api/stacks': [active()],
          list: const <Object>[],
          'GET /api/stacks/2/file': jsonFixture('portainer/stack_file.json'),
          'PUT /api/stacks/2': const <String, Object>{},
        });

        await _portainer(server).runStack('5', _stack('2'), StackVerb.start);

        final sent = server.call('PUT /api/stacks/2').body! as Map;
        expect(sent['pullImage'], isFalse);
        expect(server.calls, isNot(contains(contains('/stop'))));
      });

      test('never by stopping one it cannot deploy', () async {
        for (final stack in [
          active(type: 1),
          active(git: const {'URL': 'https://git.test/media'}),
        ]) {
          final server = _Server({
            'GET /api/stacks/2': stack,
            'GET /api/stacks': [stack],
            list: const <Object>[],
            'POST /api/stacks/2/start': const _Reply({
              'message': 'Stack is already active',
              'details': 'Stack is already active',
            }, status: 409),
          });

          await expectLater(
            _portainer(server).runStack('5', _stack('2'), StackVerb.start),
            throwsA(_refusedWith('Stack is already active')),
          );
          expect(server.calls, isNot(contains(contains('/stop'))));
        }
      });
    });

    test('restarts a stack by restarting what is up in it', () async {
      final server = _Server({
        'POST /api/endpoints/5/docker/containers/c0ffee/restart': const _Reply(
          '',
          status: 204,
        ),
      });

      await _portainer(server).runStack(
        '5',
        _stack('2', containers: const [_web, _job]),
        StackVerb.restart,
      );

      expect(server.calls, [
        'POST /api/endpoints/5/docker/containers/c0ffee/restart',
      ]);
    });

    test('updates a stack from the file and the variables it has', () async {
      final server = _Server({
        'GET /api/stacks/2': {
          'Id': 2,
          'Env': [
            {'name': 'TZ', 'value': 'Europe/Rome'},
          ],
        },
        'GET /api/stacks/2/file': jsonFixture('portainer/stack_file.json'),
        'PUT /api/stacks/2': const <String, Object>{},
      });

      await _portainer(server).runStack('5', _stack('2'), StackVerb.update);

      final sent = server.call('PUT /api/stacks/2');
      expect(sent.query, {'endpointId': '5'});
      // One that deploys before it answers takes as long as the images do.
      expect(sent.waits, kContainerCommandTimeout);
      expect(sent.body, {
        'stackFileContent': contains('image: nginx:alpine'),
        'env': [
          {'name': 'TZ', 'value': 'Europe/Rome'},
        ],
        'prune': false,
        'pullImage': true,
      });
    });

    test('a refused command says why, by the details', () async {
      final server = _Server({
        'GET /api/stacks/2': const {'Id': 2, 'Status': 2},
        'POST /api/stacks/2/start': const _Reply({
          'message': 'Unable to start stack',
          'details': 'Stack deployment is already in progress',
        }, status: 409),
      });

      await expectLater(
        _portainer(server).runStack('5', _stack('2'), StackVerb.start),
        throwsA(_refusedWith('Stack deployment is already in progress')),
      );
    });

    test('a container already as asked is done', () async {
      final server = _Server({
        'POST /api/endpoints/5/docker/containers/c0ffee/stop': const _Reply(
          '',
          status: 304,
        ),
      });

      await _portainer(server).runContainer('5', _web.ref, ContainerVerb.stop);
    });

    test('reads the log out of the frames Docker sends', () async {
      final server = _Server({
        'GET /api/endpoints/5/docker/containers/c0ffee/logs': _Reply(
          _frames([
            (1, '2026-12-21T21:20:24.439966949Z pt line 169\n'),
            (2, '2026-12-21T21:20:26.441275198Z ERROR disk slow\n'),
          ]),
        ),
      });

      final log = await _portainer(
        server,
      ).getLog('5', (id: 'c0ffee', name: 'media-web-1'), lines: 40);

      expect(
        [for (final line in log) line.text],
        ['pt line 169', 'ERROR disk slow'],
      );
      expect(
        log.first.timestamp,
        DateTime.utc(2026, 12, 21, 21, 20, 24, 439, 966),
      );
      expect(server.asked.single.query, {
        'stdout': '1',
        'stderr': '1',
        'timestamps': '1',
        'tail': '40',
      });
    });
  });

  group('Dockhand', () {
    test('its version is the newest change already out', () async {
      final server = _Server({
        'GET /api/auth/session': jsonFixture('dockhand/auth_session.json'),
        'GET /api/changelog': [
          {'version': '1.0.63', 'comingSoon': true},
          ...jsonFixtureList('dockhand/changelog.json'),
        ],
        'GET /api/environments': jsonFixture('dockhand/environments.json'),
      });

      expect(await _dockhand(server).checkCredentialAndVersion(), '1.0.62');
      expect(
        _header(server.call('GET /api/environments'))['authorization'],
        'Bearer dh_example',
      );
    });

    test('its list of hosts does not say which answer', () async {
      final server = _Server({
        'GET /api/environments': jsonFixture('dockhand/environments.json'),
      });

      final host = (await _dockhand(server).getHosts()).single;

      expect((host.id, host.name, host.answering), ('1', 'local', null));
    });

    test(
      'lists every project and updates the ones it has a file for',
      () async {
        final server = _Server({
          'GET /api/stacks': jsonFixture('dockhand/stacks.json'),
          'GET /api/containers': jsonFixture('dockhand/containers.json'),
        });

        final snapshot = await _dockhand(server).getSnapshot('1');

        expect(_stacks(snapshot), {
          'dh-lab': '1 of 2 running · 2 faults',
          // Its web server was stopped and left with 0, as a finished job does.
          'dh-media': 'running · 1 of 2 up',
          'lab': 'running · 6 containers · not created here',
        });
        expect(snapshot.stack('dh-lab')!.verbs, contains(StackVerb.update));
        expect(snapshot.stack('lab')!.verbs, {
          StackVerb.start,
          StackVerb.stop,
          StackVerb.restart,
        });
        expect(
          snapshot.containers
              .where((c) => c.isManagerItself)
              .map((c) => c.name),
          ['lab-dockhand-1'],
        );
      },
    );

    test('an update it found on the stack shows on the container', () async {
      final stacks = [
        for (final row in jsonFixtureList('dockhand/stacks.json'))
          {...row as Map<String, dynamic>},
      ];
      final media = stacks.singleWhere((s) => s['name'] == 'dh-media');
      media['containerDetails'] = [
        for (final detail in media['containerDetails'] as List)
          {...detail as Map, 'updateAvailable': detail['service'] == 'worker'},
      ];
      final server = _Server({
        'GET /api/stacks': stacks,
        'GET /api/containers': jsonFixture('dockhand/containers.json'),
      });

      final snapshot = await _dockhand(server).getSnapshot('1');

      expect(
        [
          for (final c in snapshot.containers)
            if (c.updateAvailable) c.name,
        ],
        ['dh-media-worker-1'],
      );
      expect(snapshot.stack('dh-media')!.updateAvailable, isTrue);
      expect(snapshot.stack('dh-lab')!.updateAvailable, isFalse);
    });

    test('a host that is off is said to be off, not empty', () async {
      const off = _Reply(
        <Object>[],
        headers: {
          'x-dockhand-env-error': ['connect ECONNREFUSED'],
        },
      );
      final server = _Server({
        'GET /api/stacks': off,
        'GET /api/containers': off,
      });

      await expectLater(
        _dockhand(server).getSnapshot('1'),
        throwsA(isA<ContainerHostUnanswered>()),
      );
    });

    test('a 200 that says it failed is a failure', () async {
      final server = _Server({
        'POST /api/stacks/dh%20media/deploy': const {
          'success': false,
          'error':
              'Pulling web\nError response from daemon: toomanyrequests: '
              'You have reached your pull rate limit.\n',
        },
      });

      await expectLater(
        _dockhand(server).runStack('1', _stack('dh media'), StackVerb.update),
        throwsA(
          _refusedWith(
            'Error response from daemon: toomanyrequests: You have reached '
            'your pull rate limit.',
          ),
        ),
      );
      expect(server.asked.single.query, {'env': '1'});
      expect(server.asked.single.body, {'pull': true});
    });

    test('reads the log out of its envelope', () async {
      final server = _Server({
        'GET /api/containers/c0ffee/logs': jsonFixture('dockhand/log.json'),
      });

      final log = await _dockhand(
        server,
      ).getLog('1', (id: 'c0ffee', name: 'media-web-1'));

      expect(log, hasLength(5));
      expect(log.first.text, 'dh line 3');
      expect(log.every((line) => line.timestamp != null), isTrue);
    });

    test('puts what went wrong back where it happened in the log', () async {
      // As the testlab's Dockhand 1.0.62 sent it: the output, then the errors.
      final server = _Server({
        'GET /api/containers/c0ffee/logs': {
          'logs':
              '2026-12-24T23:48:01.365784000Z request 1\n'
              '2026-12-24T23:48:11.369019000Z request 2\n'
              '2026-12-24T23:48:06.365968000Z WARN slow answer\n',
        },
      });

      final log = await _dockhand(
        server,
      ).getLog('1', (id: 'c0ffee', name: 'media-web-1'));

      expect(
        [for (final line in log) line.text],
        ['request 1', 'WARN slow answer', 'request 2'],
      );
    });
  });

  group('Komodo', () {
    Map<String, Object?> update(
      String status, {
      bool success = true,
      List<Object> logs = const [],
    }) => {
      ...jsonFixtureMap('komodo/update.json'),
      'status': status,
      'success': success,
      'logs': logs,
    };

    test('signs with the pair, trimmed', () async {
      final server = _Server({
        'POST /read/GetVersion': jsonFixture('komodo/version.json'),
        'POST /read/ListServers': jsonFixture('komodo/servers.json'),
      });

      expect(await _komodo(server).checkCredentialAndVersion(), '2.4.0');
      final headers = _header(server.asked.last);
      expect(headers['x-api-key'], 'K_example');
      expect(headers['x-api-secret'], 'S_example');
    });

    test('leaves out a server switched off in Komodo', () async {
      Map<String, Object?> server(String state) => {
        'id': state,
        'name': state,
        'info': {'state': state},
      };
      final hosts = await _komodo(
        _Server({
          'POST /read/ListServers': [
            server('Ok'),
            server('NotOk'),
            server('Disabled'),
          ],
        }),
      ).getHosts();

      expect(
        [for (final host in hosts) (host.name, host.answering)],
        [('Ok', true), ('NotOk', false)],
      );
    });

    test('reads its stacks and the containers of the server', () async {
      final server = _Server({
        'POST /read/ListStacks': jsonFixture('komodo/stacks.json'),
        'POST /read/ListDockerContainers': jsonFixture(
          'komodo/containers.json',
        ),
      });
      final host =
          (jsonFixtureList('komodo/servers.json').single as Map)['id']
              as String;

      final snapshot = await _komodo(server).getSnapshot(host);

      expect(_stacks(snapshot), {
        'ko-lab': '1 of 2 running · 2 faults',
        'ko-media': 'running · 2 containers',
        'lab': 'running · 6 containers · not created here',
      });
      expect(server.call('POST /read/ListDockerContainers').body, {
        'server': host,
      });
      // Both its core and the agent on the server are out of bounds.
      expect(
        snapshot.containers.where((c) => c.isManagerItself).map((c) => c.name),
        ['lab-komodo-1', 'lab-periphery-1'],
      );
      expect(
        server.calls,
        isNot(contains('POST /read/ListFullStacks')),
        reason: 'the full list is read only when a stack lost its containers',
      );
    });

    test(
      'finds the containers of a stack deployed under another name',
      () async {
        final server = _Server({
          'POST /read/ListStacks': [
            {
              'id': 's1',
              'name': 'Media at home',
              'info': {'server_id': 'h1', 'state': 'running'},
            },
          ],
          'POST /read/ListFullStacks': [
            {
              '_id': {r'$oid': 's1'},
              'config': {'project_name': 'media'},
            },
          ],
          'POST /read/ListDockerContainers': [
            {
              'id': 'c1',
              'name': 'media-web-1',
              'state': 'running',
              'status': 'Up 2 hours',
              'compose_project': 'media',
            },
          ],
        });

        final stacks = (await _komodo(server).getSnapshot('h1')).stacks;

        expect(stacks.single.name, 'Media at home');
        expect(stacks.single.containers.single.name, 'media-web-1');
      },
    );

    test('a stopped stack keeps the containers it has under another name, and '
        'one that has none does not have the files read for it', () async {
      Map<String, Object?> stack(String id, String name) => {
        'id': id,
        'name': name,
        'info': {'server_id': 'h1', 'state': 'stopped'},
      };
      Map<String, Object?> container(String project) => {
        'id': 'c-$project',
        'name': '$project-web-1',
        'state': 'exited',
        'status': 'Exited (143) 1 minute ago',
        'compose_project': project,
      };
      final server = _Server({
        'POST /read/ListStacks': [stack('s1', 'Media at home')],
        'POST /read/ListFullStacks': [
          {
            '_id': {r'$oid': 's1'},
            'config': {'project_name': 'media'},
          },
        ],
        'POST /read/ListDockerContainers': [container('media')],
      });

      final stacks = (await _komodo(server).getSnapshot('h1')).stacks;

      // Without them Start would deploy it again, changes in the file included.
      expect(stacks.single.containers.single.name, 'media-web-1');

      final down = _Server({
        'POST /read/ListStacks': [stack('s1', 'blog'), stack('s2', 'wiki')],
        'POST /read/ListDockerContainers': [container('blog')],
      });
      await _komodo(down).getSnapshot('h1');
      expect(down.calls, isNot(contains('POST /read/ListFullStacks')));
    });

    test('a command it took is never a failure for want of its news', () async {
      for (final status in [429, 502]) {
        final server = _Server({
          'POST /execute/StopStack': update('InProgress'),
          'POST /read/GetUpdate': _Reply(const {'error': 'no'}, status: status),
        });

        await expectLater(
          _komodo(server).runStack('h1', _stack('s1'), StackVerb.stop),
          throwsA(
            isA<KomodoUpdateLost>().having(
              writeMayHaveLanded,
              'may have landed',
              isTrue,
            ),
          ),
          reason: '$status',
        );
      }
    });

    test('follows a command to its end', () async {
      final server = _Server({
        'POST /execute/RestartStack': update('InProgress'),
        'POST /read/GetUpdate': [
          _Reply(update('InProgress')),
          _Reply(update('Complete')),
        ],
      });

      await _komodo(server).runStack('h1', _stack('s1'), StackVerb.restart);

      expect(server.calls, [
        'POST /execute/RestartStack',
        'POST /read/GetUpdate',
        'POST /read/GetUpdate',
      ]);
      expect(server.asked.first.body, {'stack': 's1'});
      expect(server.asked.last.body, {
        'id': (jsonFixtureMap('komodo/update.json')['_id'] as Map)[r'$oid'],
      });
    });

    test('an update is one command, so Komodo ends it without us', () async {
      for (final version in ['2.4.0', 'v2.10.1', '3.0.0']) {
        final server = _Server({
          'POST /read/GetVersion': {'version': version},
          'POST /execute/DeployStack': update('Complete'),
        });

        await _komodo(server).runStack('h1', _stack('s1'), StackVerb.update);

        expect(server.calls, [
          'POST /read/GetVersion',
          'POST /execute/DeployStack',
        ], reason: version);
        expect(server.asked.last.body, {'stack': 's1', 'auto_pull': true});
      }
    });

    test('on an older Komodo too, for a stack that pulls by itself', () async {
      final server = _Server({
        'POST /read/GetVersion': {'version': '2.3.4'},
        'POST /read/GetStack': {
          'config': {'auto_pull': true},
        },
        'POST /execute/DeployStack': update('Complete'),
      });

      await _komodo(server).runStack('h1', _stack('s1'), StackVerb.update);

      expect(server.calls, [
        'POST /read/GetVersion',
        'POST /read/GetStack',
        'POST /execute/DeployStack',
      ]);
    });

    test('and pulls, then deploys, one that does not', () async {
      final server = _Server({
        'POST /read/GetVersion': {'version': '1.19.5'},
        'POST /read/GetStack': {
          'config': {'auto_pull': false},
        },
        'POST /execute/PullStack': update('Complete'),
        'POST /execute/DeployStack': update('Complete'),
      });

      await _komodo(server).runStack('h1', _stack('s1'), StackVerb.update);

      expect(server.calls.skip(2), [
        'POST /execute/PullStack',
        'POST /execute/DeployStack',
      ]);
    });

    test('a pull that fails is not followed by a deploy', () async {
      final server = _Server({
        'POST /read/GetVersion': {'version': '2.3.4'},
        'POST /read/GetStack': {
          'config': {'auto_pull': false},
        },
        'POST /execute/PullStack': update(
          'Complete',
          success: false,
          logs: const [
            {'stage': 'Write', 'success': true, 'stdout': 'ok'},
            {
              'stage': 'Compose Pull',
              'success': false,
              'stderr': 'web Pulling\nmanifest unknown',
            },
          ],
        ),
      });

      await expectLater(
        _komodo(server).runStack('h1', _stack('s1'), StackVerb.update),
        throwsA(_refusedWith('manifest unknown')),
      );
      expect(server.calls.last, 'POST /execute/PullStack');
    });

    test('a stack with no containers is deployed, not started', () async {
      final server = _Server({
        'POST /execute/DeployStack': update('Complete'),
        'POST /execute/StartStack': update('Complete'),
      });

      await _komodo(server).runStack('h1', _stack('s1'), StackVerb.start);
      await _komodo(
        server,
      ).runStack('h1', _stack('s1', containers: const [_web]), StackVerb.start);

      expect(server.calls, [
        'POST /execute/DeployStack',
        'POST /execute/StartStack',
      ]);
    });

    test('asks a container by its name', () async {
      final server = _Server({
        'POST /execute/StopContainer': update('Complete'),
      });

      await _komodo(server).runContainer('h1', _web.ref, ContainerVerb.stop);

      expect(server.asked.single.body, {
        'server': 'h1',
        'container': 'media-web-1',
      });
    });

    test('says it asked for a wait, not that it broke', () async {
      final server = _Server({
        'POST /read/ListServers': const _Reply({
          'error': 'Too many attempts',
        }, status: 429),
      });

      await expectLater(
        _komodo(server).getHosts(),
        throwsA(
          isA<KomodoLockedOut>().having(
            (e) => e.reason,
            'reason',
            ServiceFailureReason.unauthorized,
          ),
        ),
      );
    });

    test('a log it could not read is a failure, never a line of it', () async {
      final server = _Server({
        'POST /read/GetContainerLog': const {
          'stdout': '',
          'stderr': 'Error response from daemon: No such container: gone',
          'success': false,
        },
      });

      await expectLater(
        _komodo(server).getLog('h1', (id: 'c0ffee', name: 'gone')),
        throwsA(
          _refusedWith('Error response from daemon: No such container: gone'),
        ),
      );
    });

    test('puts the two streams of a log back in order', () async {
      final server = _Server({
        'POST /read/GetContainerLog': const {
          'stdout':
              '2026-12-21T21:00:01Z one\n2026-12-21T21:00:03Z three\n'
              '2026-12-21T21:00:05Z five\n',
          'stderr': '2026-12-21T21:00:02Z two\n2026-12-21T21:00:04Z four\n',
          'success': true,
        },
      });

      final log = await _komodo(
        server,
      ).getLog('h1', (id: 'c0ffee', name: 'media-web-1'), lines: 5);

      expect(
        [for (final line in log) line.text],
        ['one', 'two', 'three', 'four', 'five'],
      );
      expect(server.asked.single.body, {
        'server': 'h1',
        'container': 'media-web-1',
        'tail': 5,
        'timestamps': true,
      });
    });

    test(
      'shows the file as deployed, or as written when it never was',
      () async {
        final deployed = jsonFixtureMap('komodo/stack.json');
        expect(
          await _komodo(
            _Server({'POST /read/GetStack': deployed}),
          ).getCompose('h1', 's1'),
          contains('ko line'),
        );
        expect(
          await _komodo(
            _Server({
              'POST /read/GetStack': {
                'info': {'deployed_contents': null},
                'config': {'file_contents': 'services: {}'},
              },
            }),
          ).getCompose('h1', 's1'),
          'services: {}',
        );
      },
    );
  });

  group('Arcane', () {
    Map<String, Object?> v3(Map<String, Object?> routes) => {
      'GET /api/app/version': jsonFixture('arcane/version.json'),
      ...routes,
    };
    Map<String, Object?> v2(Map<String, Object?> routes) => {
      'GET /api/app-version': jsonFixture('arcane/version_2.json'),
      ...routes,
    };

    test('speaks to 3.x as agents', () async {
      final server = _Server(
        v3({'GET /api/agents': jsonFixture('arcane/agents.json')}),
      );

      expect(await _arcane(server).checkCredentialAndVersion(), '3.4.2');
      expect(server.calls, ['GET /api/app/version', 'GET /api/agents']);
      expect(_header(server.asked.last)['x-api-key'], 'arc_example');
    });

    test('speaks to 2.x as environments', () async {
      final server = _Server(
        v2({
          'GET /api/environments': jsonFixture('arcane/environments_2.json'),
        }),
      );
      final client = _arcane(server);

      expect(await client.checkCredentialAndVersion(), '2.17.3');
      expect((await client.getHosts()).single.answering, isTrue);
      // Asked once, and kept.
      expect(server.calls, [
        'GET /api/app/version',
        'GET /api/app-version',
        'GET /api/environments',
        'GET /api/environments',
      ]);
    });

    test('asks again which series it is after a failure', () async {
      final server = _Server({
        'GET /api/app/version': [
          const _Reply('bad gateway', status: 502),
          _Reply(jsonFixture('arcane/version.json')),
        ],
      });
      final client = _arcane(server);

      await expectLater(client.getVersion(), throwsA(isA<DioException>()));
      expect(await client.getVersion(), '3.4.2');
    });

    test('reads its projects as stacks', () async {
      final server = _Server(
        v3({
          'GET /api/agents/0/projects': jsonFixture('arcane/projects.json'),
          'GET /api/agents/0/containers': jsonFixture('arcane/containers.json'),
        }),
      );

      final snapshot = await _arcane(server).getSnapshot('0');

      expect(_stacks(snapshot), {
        'ar-lab': '1 of 2 running · 2 faults',
        'ar-media': 'running · 2 containers',
        'lab': 'running · 6 containers · not created here',
      });
      // 0 is Arcane's way to say a port is not published.
      expect(
        snapshot.containers
            .singleWhere((c) => c.name == 'ar-media-web-1')
            .ports
            .single
            .hostPort,
        isNull,
      );
    });

    test(
      'a project whose file names itself otherwise keeps its containers',
      () async {
        final server = _Server(
          v3({
            'GET /api/agents/0/projects': {
              'data': [
                {
                  'id': 'p1',
                  'name': 'media-folder',
                  'status': 'running',
                  'runtimeServices': [
                    {'name': 'web', 'containerId': 'c1'},
                  ],
                },
                {'id': 'p2', 'name': 'old', 'isArchived': true},
              ],
            },
            'GET /api/agents/0/containers': {
              'data': [
                {
                  'id': 'c1',
                  'names': ['media-web-1'],
                  'state': 'running',
                  'status': 'Up 2 hours',
                  'labels': {composeProjectLabel: 'media'},
                },
              ],
            },
          }),
        );

        final stacks = (await _arcane(server).getSnapshot('0')).stacks;

        expect(stacks.single.name, 'media-folder');
        expect(stacks.single.containers.single.name, 'media-web-1');
      },
    );

    test('reads every page of a long list', () async {
      Map<String, Object?> page(String first) => {
        'data': [
          {'id': first, 'name': first, 'status': 'online', 'enabled': true},
        ],
        'pagination': {'totalItems': 2},
      };
      final server = _Server(
        v3({
          'GET /api/agents': [_Reply(page('a')), _Reply(page('b'))],
        }),
      );

      final hosts = await _arcane(server).getHosts();

      expect([for (final host in hosts) host.id], ['a', 'b']);
      expect(
        [for (final r in server.asked.skip(1)) r.query['start']],
        ['0', '1'],
      );
    });

    test('sends each series its own spelling of a command', () async {
      const done = {'success': true};
      const deployed = '{"message":"Pulling"}\n{"done":true}\n';
      final three = _Server(
        v3({
          'POST /api/agents/0/projects/p1': done,
          'POST /api/agents/0/projects/p1/deploy': deployed,
          'POST /api/agents/0/containers/c0ffee': done,
        }),
      );
      final two = _Server(
        v2({
          'POST /api/environments/0/projects/p1/down': done,
          'POST /api/environments/0/projects/p1/redeploy': deployed,
          'POST /api/environments/0/containers/c0ffee/stop': done,
        }),
      );

      for (final server in [three, two]) {
        final client = _arcane(server);
        await client.runStack('0', _stack('p1'), StackVerb.stop);
        await client.runStack('0', _stack('p1'), StackVerb.update);
        await client.runContainer('0', _web.ref, ContainerVerb.stop);
      }

      expect(
        [
          for (final r in three.asked)
            if (r.method == 'POST') '${r.path} ${r.query['action']}',
        ],
        [
          '/api/agents/0/projects/p1 down',
          '/api/agents/0/projects/p1/deploy redeploy',
          '/api/agents/0/containers/c0ffee stop',
        ],
      );
      expect(
        [
          for (final r in two.asked)
            if (r.method == 'POST') r.path,
        ],
        [
          '/api/environments/0/projects/p1/down',
          '/api/environments/0/projects/p1/redeploy',
          '/api/environments/0/containers/c0ffee/stop',
        ],
      );
    });

    test('a deployment ends as its last line says', () {
      expect(
        () => requireStreamDone('{"message":"Pulling"}\n{"done":true}\n'),
        returnsNormally,
      );
      // One object and no more is decoded on the way.
      expect(() => requireStreamDone(const {'done': true}), returnsNormally);
      expect(
        () => requireStreamDone(
          '{"message":"Pulling"}\n{"error":"manifest unknown"}\n',
        ),
        throwsA(_refusedWith('manifest unknown')),
      );
    });

    test('a stream cut on the way may still be running', () {
      expect(
        () => requireStreamDone('{"message":"Pulling"}\n{"mess'),
        throwsA(
          isA<ArcaneStreamCutShort>().having(
            writeMayHaveLanded,
            'may have landed',
            isTrue,
          ),
        ),
      );
    });

    group('the log', () {
      useRealNetwork();

      Future<(HttpServer, List<HttpRequest>)> logServer(
        Future<void> Function(HttpRequest request) onLog,
      ) async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final asked = <HttpRequest>[];
        server.listen((request) async {
          asked.add(request);
          if (request.uri.path == '/api/app/version') {
            request.response
              ..headers.contentType = ContentType.json
              ..write(jsonEncode(jsonFixture('arcane/version.json')));
            await request.response.close();
            return;
          }
          await onLog(request);
        });
        return (server, asked);
      }

      ArcaneClient clientOf(HttpServer server) => _opened(
        ArcaneClient(
          baseUrl: 'http://127.0.0.1:${server.port}',
          apiKey: 'arc_example',
          accessHeaders: const {'CF-Access-Client-Id': 'gate'},
        ),
      );

      test('reads the time of an error, which Arcane marks', () async {
        // As the testlab's Arcane 2.17.3 sent it: the output, then the errors.
        final (server, _) = await logServer((request) async {
          final socket = await WebSocketTransformer.upgrade(request);
          socket
            ..add('2026-12-24T23:53:01.267566687Z request 6')
            ..add('2026-12-24T23:53:11.270934770Z request 8')
            ..add('[STDERR] 2026-12-24T23:53:06.269631705Z WARN slow answer')
            ..add('[STDERR] of the application');
          await socket.close();
        });

        final log = await clientOf(
          server,
        ).getLog('0', (id: 'c0ffee', name: 'media-web-1'));

        expect(
          [for (final line in log) line.text],
          [
            'request 6',
            'WARN slow answer',
            '[STDERR] of the application',
            'request 8',
          ],
        );
        expect(
          log[1].timestamp,
          DateTime.utc(2026, 12, 24, 23, 53, 6, 269, 631),
        );
      });

      test(
        'arrives over a socket that carries the key and the access',
        () async {
          final (server, asked) = await logServer((request) async {
            final socket = await WebSocketTransformer.upgrade(request);
            for (var i = 1; i <= 4; i++) {
              socket.add('2026-12-21T21:16:4$i.755124127Z ar line $i');
            }
            await socket.close();
          });

          final log = await clientOf(
            server,
          ).getLog('0', (id: 'c0ffee', name: 'media-web-1'), lines: 3);

          expect(
            [for (final line in log) line.text],
            ['ar line 2', 'ar line 3', 'ar line 4'],
          );
          final upgrade = asked.last;
          expect(upgrade.uri.path, '/api/agents/0/ws/containers/c0ffee/logs');
          expect(upgrade.uri.queryParameters, {
            'follow': 'false',
            'tail': '3',
            'timestamps': 'true',
          });
          expect(upgrade.headers.value('x-api-key'), 'arc_example');
          expect(upgrade.headers.value('cf-access-client-id'), 'gate');
        },
      );

      test('says a proxy has to let the socket through', () async {
        final (server, _) = await logServer((request) async {
          request.response.statusCode = 400;
          await request.response.close();
        });

        await expectLater(
          clientOf(server).getLog('0', (id: 'c0ffee', name: 'web')),
          throwsA(
            isA<ArcaneLogUnavailable>().having(
              (e) => e.failureDetail,
              'what it says',
              contains('WebSocket'),
            ),
          ),
        );
      });
    });
  });

  group('What they share', () {
    test('a refused key is never dressed up as a refused command', () async {
      final server = _Server({
        'POST /api/stacks/2/stop': _Reply(
          jsonFixture('portainer/refused.json'),
          status: 401,
        ),
      });

      await expectLater(
        _portainer(server).runStack('5', _stack('2'), StackVerb.stop),
        throwsA(isA<DioException>()),
      );
    });

    test('a server error with no reason stays one', () async {
      final server = _Server({
        'POST /api/stacks/2/stop': const _Reply('oops', status: 502),
      });

      await expectLater(
        _portainer(server).runStack('5', _stack('2'), StackVerb.stop),
        throwsA(
          isA<DioException>().having(
            writeMayHaveLanded,
            'may have landed',
            isTrue,
          ),
        ),
      );
    });

    test('the reason is the last line, cut to what a message holds', () {
      expect(ContainerCommandFailed('one\n two \n\n').failureDetail, 'two');
      expect(ContainerCommandFailed(null).failureDetail, '');
      expect(ContainerCommandFailed('x' * 500).failureDetail, hasLength(240));
      // Never in a log: what a tool printed can hold anything.
      expect('${ContainerCommandFailed('secret')}', 'ContainerCommandFailed');
    });

    test('a manager finds itself under any registry and tag', () {
      const own = {'portainer/portainer-ce'};
      for (final image in [
        'portainer/portainer-ce',
        'portainer/portainer-ce:lts',
        'docker.io/portainer/portainer-ce:2.45.6',
        'registry.lan:5000/portainer/portainer-ce@sha256:abc',
        'Portainer/Portainer-CE:latest',
      ]) {
        expect(runsImage(image, own), isTrue, reason: image);
      }
      expect(runsImage('notportainer/portainer-ce', own), isFalse);
      expect(runsImage('portainer/portainer-ce-extra', own), isFalse);
      expect(runsImage('', own), isFalse);
    });

    test('an entry with no id is no container', () async {
      final server = _Server({
        'GET /api/stacks': const <Object>[],
        'GET /api/containers': const [
          {'name': 'ghost', 'state': 'running'},
        ],
      });

      expect((await _dockhand(server).getSnapshot('1')).containers, isEmpty);
    });
  });
}

/// Docker's multiplexed log: a header of eight bytes and the text, per chunk.
Uint8List _frames(List<(int stream, String text)> chunks) {
  final bytes = BytesBuilder();
  for (final (stream, text) in chunks) {
    final data = utf8.encode(text);
    final header = ByteData(8)
      ..setUint8(0, stream)
      ..setUint32(4, data.length);
    bytes
      ..add(header.buffer.asUint8List())
      ..add(data);
  }
  return bytes.takeBytes();
}
