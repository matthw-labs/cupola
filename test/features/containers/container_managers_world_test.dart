/// The four managers read through the app's own providers over the demo world's
/// fake servers: the transport, the key, the host lens, the connection test,
/// with nothing stubbed above the socket.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/service_connection_provider.dart';
import 'package:cupola/features/settings/data/service_verification.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/profiles/profiles.dart';

final _connections = {
  ServiceKey.portainer: WorldConnections.portainer,
  ServiceKey.dockhand: WorldConnections.dockhand,
  ServiceKey.komodo: WorldConnections.komodo,
  ServiceKey.arcane: WorldConnections.arcane,
};

final _household = _connections.values.fold(
  Profiles.p1,
  (profile, connection) => profile.withConnection(connection),
);

Future<(ProfileHarness, ProviderContainer)> _open([
  ConfigProfile? profile,
]) async {
  final harness = await ProfileHarness.start(profile ?? _household);
  harness.network.live();
  return (harness, harness.container(retry: (_, _) => null));
}

Map<String, String> _stacksOf(ContainerReading reading) => {
  for (final stack in reading.snapshot.stacks)
    stack.name: stack.summary.replaceAll('\u00A0', ' '),
};

ContainerHost _host(String id, {bool? answering}) =>
    ContainerHost(id: id, name: id, answering: answering);

void main() {
  test('the four are all in this file', () {
    expect(_connections.keys, containerManagers);
  });

  group('the connection test', () {
    const versions = {
      ServiceKey.portainer: '2.45.6',
      ServiceKey.dockhand: '1.0.62',
      ServiceKey.komodo: '2.4.0',
      ServiceKey.arcane: '3.4.2',
    };

    for (final service in containerManagers) {
      final id = _connections[service]!.id;

      test('${service.title} answers and names its version', () async {
        final (_, container) = await _open();

        final diagnosis = await container.read(
          instanceDiagnosisProvider(id).future,
        );

        expect(diagnosis.status, ServiceConnectionStatus.connected);
        expect(diagnosis.serverVersion, versions[service]);
      });

      test('${service.title} refusing the key is not up', () async {
        // Three of the four say their version to anybody: a test that stopped
        // there would go green for any key at all.
        final (_, container) = await _open(
          _household.withBehaviour(id, ConnectionBehaviour.refusesKey),
        );

        final diagnosis = await container.read(
          instanceDiagnosisProvider(id).future,
        );

        expect(diagnosis.status, ServiceConnectionStatus.disconnected);
        expect(diagnosis.reason?.name, 'unauthorized');
      });

      test(
        'another service at ${service.title}\'s address is not it',
        () async {
          final (_, container) = await _open(
            _household.withBehaviour(
              id,
              const ConnectionBehaviour.answersAsOtherService(
                ServiceKey.radarr,
              ),
            ),
          );

          final diagnosis = await container.read(
            instanceDiagnosisProvider(id).future,
          );

          expect(diagnosis.status, ServiceConnectionStatus.disconnected);
        },
      );
    }
  });

  group('one read of a manager', () {
    for (final (service, stacks, containers) in const [
      (
        ServiceKey.portainer,
        {
          'immich': 'running · machine-learning restarting',
          'media': 'running · 5 containers',
          'paperless': 'stopped',
          'portainer': 'running · 1 container · not created here',
        },
        13,
      ),
      (
        ServiceKey.dockhand,
        {
          'dns': 'running · 2 containers',
          'dockhand': 'running · 1 container · not created here',
          'home': 'running · 3 containers',
        },
        6,
      ),
      (
        ServiceKey.komodo,
        {
          'blog': 'running · 2 containers',
          'vaultwarden': 'running · 1 container',
        },
        3,
      ),
      (
        ServiceKey.arcane,
        {'books': 'running · 2 containers', 'gitea': 'running · 1 container'},
        3,
      ),
    ]) {
      test('${service.title} fills the same room', () async {
        final (_, container) = await _open();

        final reading = await container.read(
          containerReadingProvider(service).future,
        );

        expect(_stacksOf(reading), stacks);
        expect(reading.snapshot.containers, hasLength(containers));
      });

      test('${service.title} shows a file and a log', () async {
        final (_, container) = await _open();
        final reading = await container.read(
          containerReadingProvider(service).future,
        );
        final stack = reading.snapshot.stacks.firstWhere((s) => s.managed);
        final hostId = reading.host!.id;

        expect(
          await container.read(
            containerComposeProvider((
              service: service,
              hostId: hostId,
              stackId: stack.id,
            )).future,
          ),
          contains('services:'),
        );
        final first = stack.containers.first;
        final log = await container.read(
          containerLogProvider((
            service: service,
            hostId: hostId,
            container: first.ref,
          )).future,
        );
        expect(log, isNotEmpty);
        expect(log!.every((line) => line.timestamp != null), isTrue);
      });

      test('${service.title} carries out a stop and a start', () async {
        final (_, container) = await _open();
        final provider = containerReadingProvider(service);
        final keep = container.listen(provider, (_, _) {});
        addTearDown(keep.close);
        final client = container.read(containerClientProvider(service));

        Future<ManagedStack> stackNow(String name) async {
          container.invalidate(provider);
          final reading = await container.read(provider.future);
          return reading.snapshot.stacks.singleWhere((s) => s.name == name);
        }

        final reading = await container.read(provider.future);
        final hostId = reading.host!.id;
        final stack = reading.snapshot.stacks.firstWhere(
          (s) => s.managed && s.condition == StackCondition.running,
        );

        await client.runStack(hostId, stack, StackVerb.stop);
        final down = await stackNow(stack.name);
        expect(down.condition, StackCondition.stopped);
        expect(down.offeredVerbs, contains(StackVerb.start));

        await client.runStack(hostId, down, StackVerb.start);
        expect((await stackNow(stack.name)).condition, StackCondition.running);

        final one = (await stackNow(stack.name)).containers.first;
        await client.runContainer(hostId, one.ref, ContainerVerb.stop);
        expect(
          (await stackNow(
            stack.name,
          )).containers.singleWhere((c) => c.name == one.name).condition,
          ContainerCondition.stopped,
        );
      });
    }
  });

  group('the host in view', () {
    test('is the one chosen, then the first that answers', () {
      final off = _host('attic', answering: false);
      final on = _host('nas', answering: true);
      final silent = _host('pi');

      expect(hostInView([off, on, silent], null), on);
      expect(hostInView([off, silent], null), silent);
      expect(hostInView([off], null), off);
      expect(hostInView([off, on], 'attic'), off);
      // One the manager no longer lists.
      expect(hostInView([off, on], 'gone'), on);
      expect(hostInView(const [], null), isNull);
    });

    test('moves the whole room with it', () async {
      final (_, container) = await _open();
      final provider = containerReadingProvider(ServiceKey.portainer);
      final keep = container.listen(provider, (_, _) {});
      addTearDown(keep.close);

      final first = await container.read(provider.future);
      expect(first.host!.name, 'nas');

      container
          .read(containerHostLensProvider(ServiceKey.portainer).notifier)
          .select(first.hosts.last.id);
      final second = await container.read(provider.future);

      expect(second.host!.name, 'tower');
      expect(_stacksOf(second).keys, ['monitoring']);
    });
  });

  test('the Stack\'s card counts every host', () async {
    final (_, container) = await _open();

    final census = await container.read(
      containerCensusProvider((
        service: ServiceKey.portainer,
        instanceId: '',
      )).future,
    );

    expect((census.hosts, census.answered), (2, 2));
    expect((census.stacks, census.runningStacks), (5, 4));
    expect((census.containers, census.upContainers), (15, 13));
    expect(census.faults, 1);

    final kpis = await container.read(
      serviceKpiProvider(ServiceKey.portainer).future,
    );
    expect({
      for (final kpi in kpis) kpi.label: kpi.value,
    }, containsPair('Containers', '13 of 15'));
  });

  group('a command under way', () {
    test('keeps its mark until the host has been read again', () async {
      final (_, container) = await _open();
      const service = ServiceKey.komodo;
      final reading = containerReadingProvider(service);
      final commands = containerCommandsProvider(service);
      final keep = container.listen(reading, (_, _) {});
      addTearDown(keep.close);
      await container.read(reading.future);

      final marks = <bool>[];
      container.listen(reading, (_, next) {
        if (!next.isLoading) {
          marks.add(container.read(commands).containsKey('h/s'));
        }
      });
      await container.read(commands.notifier).during(
        'h/s',
        'Stopping',
        () async {
          expect(container.read(commands), {'h/s': 'Stopping'});
        },
      );

      expect(marks, [true], reason: 'the new state arrived under the mark');
      expect(container.read(commands), isEmpty);
    });

    test(
      'takes its mark off when it fails, and lets the failure out',
      () async {
        final (_, container) = await _open();
        final commands = containerCommandsProvider(ServiceKey.komodo);

        await expectLater(
          container
              .read(commands.notifier)
              .during(
                'h/s',
                'Stopping',
                () async => throw ContainerCommandFailed('no'),
              ),
          throwsA(isA<ContainerCommandFailed>()),
        );
        expect(container.read(commands), isEmpty);
      },
    );

    test('is told apart by its host and its connection', () {
      expect(
        containerCommandKey('a', '1', 'media'),
        isNot(containerCommandKey('a', '2', 'media')),
      );
      expect(
        containerCommandKey('a', '1', 'media'),
        isNot(containerCommandKey('b', '1', 'media')),
      );
    });
  });
}
