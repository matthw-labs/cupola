@Tags(['e2e'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/data/container_managers.dart';
import 'package:cupola/features/containers/data/komodo_client.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/settings/data/service_verification.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/testlab_host.dart';

/// The four container managers for real, Arcane in both of its series: the
/// `homelab` house of the testlab (`test/e2e/testlab/homelab.py`), which this
/// runs in by `testlab.py --house homelab e2e containers`.
///
/// They run on the one Docker host they manage. Each made a few of its stacks,
/// so what one drives the others find, and what a command did is read back
/// through a manager that did not run it: Portainer, which gives Docker's own
/// answer, or Dockhand for Portainer's. Every write is undone by the test that
/// made it.
void main() {
  final lab = _credentials();

  _Manager manager(
    ServiceKey service,
    int port, {
    String name = '',
    String user = '',
    String? secret,
    required Map<String, StackCondition> made,
  }) {
    final key = name.isEmpty ? service.name.toUpperCase() : name;
    final secure = service == ServiceKey.portainer;
    return _Manager(
      service: service,
      url: '${secure ? 'https' : 'http'}://$labHost:$port',
      username: user,
      secret: secret ?? lab['${key}_API_KEY']!,
      pin: secure ? lab['${key}_CERT_FINGERPRINT'] : null,
      made: made,
    );
  }

  final managers = {
    'Portainer': manager(
      ServiceKey.portainer,
      9443,
      made: {
        'paperless': StackCondition.running,
        'wiki': StackCondition.stopped,
      },
    ),
    'Dockhand': manager(
      ServiceKey.dockhand,
      3000,
      made: {
        'photos': StackCondition.partial,
        'recipes': StackCondition.running,
      },
    ),
    'Komodo': manager(
      ServiceKey.komodo,
      9120,
      user: lab['KOMODO_USERNAME']!,
      secret: lab['KOMODO_PASSWORD'],
      made: {
        'monitoring': StackCondition.running,
        'notes': StackCondition.stopped,
      },
    ),
    'Arcane 3': manager(
      ServiceKey.arcane,
      3552,
      made: {
        'finance': StackCondition.running,
        'games': StackCondition.stopped,
      },
    ),
    'Arcane 2': manager(
      ServiceKey.arcane,
      3562,
      name: 'ARCANE_2',
      made: {'budget': StackCondition.running},
    ),
  };

  for (final MapEntry(key: name, value: manager) in managers.entries) {
    group(name, () {
      late ContainerManagerClient client;
      late String host;

      setUp(() async {
        client = manager.open();
        addTearDown(client.close);
        host = (await client.getHosts()).first.id;
      });

      Future<ManagedStack> stack(String named) async =>
          (await client.getSnapshot(host)).named(named);

      test('passes the connection test and says its version', () async {
        final diagnosis = await diagnoseCredentials(
          manager.service,
          url: manager.url,
          apiKey: manager.username.isEmpty ? manager.secret : '',
          username: manager.username,
          password: manager.username.isEmpty ? '' : manager.secret,
          certFingerprint: manager.pin ?? '',
        );
        expect(
          diagnosis.isConnected,
          isTrue,
          reason: diagnosis.messageFor(manager.service),
        );
        expect(await client.getVersion(), matches(RegExp(r'^\d+\.\d+\.\d+$')));
      });

      test('a wrong key is refused as a wrong key', () async {
        final stranger = manager.open(secret: 'not-the-key');
        addTearDown(stranger.close);
        await expectLater(
          stranger.getHosts(),
          throwsA(
            predicate(
              (error) =>
                  classifyConnectionFailure(error!) ==
                  ServiceFailureReason.unauthorized,
              'an unauthorized failure',
            ),
          ),
        );
      });

      test('its hosts, and the one that is switched off', () async {
        final hosts = await client.getHosts();
        expect(hosts, hasLength(2));
        final garage = hosts.singleWhere((host) => host.name == 'garage');
        expect(garage.answering, isNot(isTrue));
        // Its containers are unknown, never none. Where the list already says
        // that it does not answer, the app does not ask for them.
        if (garage.answering == null) {
          await expectLater(client.getSnapshot(garage.id), throwsA(anything));
        }
      });

      test('its own stacks, and the ones it only finds', () async {
        final snapshot = await client.getSnapshot(host);
        for (final MapEntry(key: made, value: condition)
            in manager.made.entries) {
          final found = snapshot.named(made);
          expect(found.condition, condition, reason: made);
          expect(found.managed, isTrue, reason: made);
          final file = await client.getCompose(host, found.id);
          expect(file, contains('registry.home.test:5000/home/'), reason: made);
        }
        final byHand = snapshot.named('proxy');
        expect(byHand.managed, isFalse);
        // One service serves, the other did its job and left: nothing is wrong.
        expect(byHand.condition, StackCondition.running);
        expect(byHand.faults, isEmpty);
        expect(byHand.containers, hasLength(2));

        // Komodo is a few seconds behind Docker, and the manager before it has
        // just stopped and started this one.
        final alone = await _until(
          () async => (await client.getSnapshot(
            host,
          )).containers.singleWhere((container) => container.name == 'scanner'),
          (now) => now.condition == ContainerCondition.running,
        );
        expect(alone.project, isNull);
        final photos = snapshot.named('photos');
        expect(photos.condition, StackCondition.partial);
        expect(photos.faults.single.name, contains('machine-learning'));
        expect(photos.faults.single.exitCode, 1);
      });

      test('finds itself among the containers it lists', () async {
        final snapshot = await client.getSnapshot(host);
        final own = snapshot.containers.where((c) => c.isManagerItself);
        expect(own.map((c) => c.name), contains(manager.container));
      });

      test('stops a stack, starts it and restarts it', () async {
        final name = manager.made.keys.first;
        final before = (await stack(name)).condition;
        addTearDown(() async {
          final now = await stack(name);
          if (now.upCount == 0) {
            await client.runStack(host, now, StackVerb.start);
          }
        });
        await client.runStack(host, await stack(name), StackVerb.stop);
        final stopped = await _until(
          () => stack(name),
          (now) => now.upCount == 0,
        );
        expect(stopped.condition, StackCondition.stopped);
        expect(stopped.offeredVerbs, contains(StackVerb.start));
        await client.runStack(host, stopped, StackVerb.start);
        final started = await _until(
          () => stack(name),
          (now) => now.condition == before && now.upCount > 0,
        );
        await client.runStack(host, started, StackVerb.restart);
        await _until(() => stack(name), (now) => now.condition == before);
      });

      test('stops and starts one container', () async {
        Future<ManagedContainer> alone() async => (await client.getSnapshot(
          host,
        )).containers.singleWhere((container) => container.name == 'scanner');
        Future<void> run(ContainerVerb verb) async {
          final now = await alone();
          await client.runContainer(host, (id: now.id, name: now.name), verb);
        }

        addTearDown(() async {
          if (!(await alone()).isUp) await run(ContainerVerb.start);
        });
        await run(ContainerVerb.stop);
        final stopped = await _until(alone, (now) => !now.isUp);
        // It left when it was asked to: not a fault.
        expect(stopped.condition, ContainerCondition.stopped);
        await run(ContainerVerb.start);
        await _until(alone, (now) => now.isUp);
        await run(ContainerVerb.restart);
        await _until(alone, (now) => now.isUp);
      });

      test('the end of a log, both of its streams in order', () async {
        final snapshot = await client.getSnapshot(host);
        final crashed = snapshot.named('photos').faults.single;
        final said = await client.getLog(host, (
          id: crashed.id,
          name: crashed.name,
        ));
        expect(
          said.map((line) => line.text),
          contains(contains('password authentication failed')),
        );

        final gateway = snapshot
            .named('proxy')
            .containers
            .singleWhere((container) => container.isUp);
        final lines = await client.getLog(host, (
          id: gateway.id,
          name: gateway.name,
        ), lines: 9);
        expect(lines, hasLength(9));
        final times = [for (final line in lines) line.timestamp];
        expect(times, everyElement(isNotNull));
        expect(times, [...times]..sort((a, b) => a!.compareTo(b!)));
        expect(
          lines.map((line) => line.text),
          everyElement(contains('gateway')),
        );
        expect(
          lines.map((line) => line.text),
          everyElement(isNot(contains('STDERR'))),
        );
      });
    });
  }

  test('Portainer starts a stack somebody stopped on the host', () async {
    final portainer = managers['Portainer']!.open();
    final dockhand = managers['Dockhand']!.open();
    addTearDown(portainer.close);
    addTearDown(dockhand.close);
    final here = (await portainer.getHosts()).first.id;
    final there = (await dockhand.getHosts()).first.id;
    Future<ManagedStack> paperless() async =>
        (await portainer.getSnapshot(here)).named('paperless');

    final found = (await dockhand.getSnapshot(there)).named('paperless');
    await dockhand.runStack(there, found, StackVerb.stop);
    // To Portainer it is still active, and its own start would be refused.
    final stopped = await _until(paperless, (now) => now.upCount == 0);
    await portainer.runStack(here, stopped, StackVerb.start);
    await _until(paperless, (now) => now.upCount == 3);
  });

  test('an update brings the image the registry has moved on to', () async {
    final dockhand = managers['Dockhand']!.open();
    addTearDown(dockhand.close);
    final host = (await dockhand.getHosts()).first.id;
    Future<ManagedStack> recipes() async =>
        (await dockhand.getSnapshot(host)).named('recipes');
    Future<String> version() async {
      final container = (await recipes()).containers.single;
      final log = await dockhand.getLog(host, (
        id: container.id,
        name: container.name,
      ));
      return log
          .lastWhere((line) => line.text.contains('starting'))
          .text
          .split(' ')[1];
    }

    expect(await version(), '1.0.0');
    final before = (await recipes()).containers.single.id;
    await dockhand.runStack(host, await recipes(), StackVerb.update);
    await _until(recipes, (now) => now.containers.single.id != before);
    expect(await version(), '2.0.0');
    // The next lease puts the first image back (`homelab/docker/settle.sh`).
  });

  test(
    'Komodo pulls and deploys in one command, told to by the command',
    () async {
      final komodo = managers['Komodo']!.open() as KomodoClient;
      addTearDown(komodo.close);
      final host = (await komodo.getHosts()).first.id;
      final stack = (await komodo.getSnapshot(host)).named('monitoring');
      Future<Object?> ask(String path, Map<String, Object> params) async =>
          (await komodo.dio.post<Object?>(path, data: params)).data;
      Future<void> pullsByItself(bool on) => ask('/write/UpdateStack', {
        'id': stack.id,
        'config': {'auto_pull': on},
      });
      Future<List<Map<String, dynamic>>> updates() async => mapRows(
        mapOrNull(
          await ask('/read/ListUpdates', {
            'query': {'target.type': 'Stack', 'target.id': stack.id},
          }),
        )?['updates'],
      );

      await pullsByItself(false);
      addTearDown(() => pullsByItself(true));
      final before = {for (final update in await updates()) '${update['id']}'};
      await komodo.runStack(host, stack, StackVerb.update);

      final run = [
        for (final update in await updates())
          if (!before.contains('${update['id']}')) update,
      ];
      expect(run.map((update) => update['operation']), ['DeployStack']);
      final said = mapOrNull(
        await ask('/read/GetUpdate', {'id': '${run.single['id']}'}),
      );
      expect([
        for (final step in mapRows(said?['logs'])) step['stage'],
      ], contains('Compose Pull'));
      expect(
        (await komodo.getSnapshot(host)).named('monitoring').condition,
        StackCondition.running,
      );
    },
  );
}

class _Manager {
  const _Manager({
    required this.service,
    required this.url,
    required this.username,
    required this.secret,
    required this.pin,
    required this.made,
  });

  final ServiceKey service;
  final String url;
  final String username;
  final String secret;
  final String? pin;

  /// The stacks it made, the one the commands are tried on first.
  final Map<String, StackCondition> made;

  String get container => switch (service) {
    ServiceKey.komodo => 'komodo-core',
    ServiceKey.arcane when url.endsWith('3562') => 'arcane-2',
    _ => service.name,
  };

  ContainerManagerClient open({String? secret}) => openContainerManager(
    service,
    url: url,
    secret: secret ?? this.secret,
    username: username,
    pin: pin,
    accessHeaders: const {},
  );
}

extension on ContainerSnapshot {
  ManagedStack named(String name) =>
      stacks.singleWhere((stack) => stack.name == name);
}

Future<T> _until<T>(
  Future<T> Function() read,
  bool Function(T now) holds,
) async {
  final waited = Stopwatch()..start();
  while (true) {
    final now = await read();
    if (holds(now)) return now;
    if (waited.elapsed > const Duration(seconds: 40)) {
      fail('still $now after ${waited.elapsed.inSeconds}s');
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
  }
}

Map<String, String> _credentials() {
  final path = Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE'] ?? '';
  final file = File(path);
  if (path.isEmpty || !file.existsSync()) {
    fail('run it with test/e2e/testlab/testlab.py --house homelab e2e');
  }
  const prefix = 'CUPOLA_TESTLAB_';
  return {
    for (final line in file.readAsLinesSync())
      if (line.startsWith(prefix) && line.contains('='))
        line.substring(prefix.length, line.indexOf('=')): line.substring(
          line.indexOf('=') + 1,
        ),
  };
}
