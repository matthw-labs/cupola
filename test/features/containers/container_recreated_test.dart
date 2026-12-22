import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// An update recreates a container under its name and a new id. Between the
/// update and the next read of the host, the rows still carry the old one.
void main() {
  const service = ServiceKey.portainer;

  Future<List<LogLine>?> logOf(_Manager manager, {required String id}) async {
    final container = ProviderContainer(
      overrides: [containerClientProvider(service).overrideWithValue(manager)],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    final provider = containerLogProvider((
      service: service,
      hostId: '1',
      container: _ref(id),
    ));
    final keep = container.listen(provider, (_, _) {});
    addTearDown(keep.close);
    return container.read(provider.future);
  }

  test('a container is found by its name, whatever its id is now', () {
    final snapshot = ContainerSnapshot.of(const [], [_radarr('new')]);

    expect(snapshot.container('media-radarr-1')?.id, 'new');
    expect(snapshot.container('new'), isNull);
  });

  test('the log follows a container that was recreated', () async {
    final manager = _Manager(ids: ['new']);

    final log = await logOf(manager, id: 'old');

    expect(log?.single.text, 'log of new');
    expect(manager.asked, ['old', 'new']);
  });

  test('a container that is there is asked for once', () async {
    final manager = _Manager(ids: ['same']);

    expect((await logOf(manager, id: 'same'))?.single.text, 'log of same');
    expect(manager.asked, ['same']);
    expect(manager.snapshots, 0);
  });

  test('a container that is gone has no log, which is not a failure', () async {
    expect(await logOf(_Manager(ids: const []), id: 'old'), isNull);
  });

  test('a log that fails on the same container keeps its failure', () async {
    final manager = _Manager(ids: ['same'], logFails: true);

    await expectLater(logOf(manager, id: 'same'), throwsA(isA<_LogFailed>()));
    expect(manager.asked, ['same']);
  });

  group('a command', () {
    Future<void> stop(_Manager manager) => manager.followingUpdates(
      '1',
      _ref('old'),
      (now) => manager.runContainer('1', now, ContainerVerb.stop),
    );

    test('reaches the container that took the old one\'s place', () async {
      final manager = _Manager(ids: ['new']);
      await stop(manager);
      expect(manager.asked, ['old', 'new']);
    });

    test('on a container that is gone says what the manager said', () async {
      final manager = _Manager(ids: const []);
      await expectLater(stop(manager), throwsA(isA<ContainerCommandFailed>()));
      expect(manager.asked, ['old']);
    });
  });

  test('a host that stops answering does not hide the first failure', () async {
    final manager = _Manager(ids: ['new'], snapshotFails: true);

    await expectLater(logOf(manager, id: 'old'), throwsA(isA<_LogFailed>()));
  });
}

ContainerRef _ref(String id) => (id: id, name: 'media-radarr-1');

ManagedContainer _radarr(String id) => ManagedContainer.fromDocker(
  id: id,
  name: 'media-radarr-1',
  state: 'running',
  status: 'Up 3 seconds',
  image: 'lscr.io/linuxserver/radarr:latest',
);

class _LogFailed implements Exception {}

class _Manager implements ContainerManagerClient {
  _Manager({
    required this.ids,
    this.logFails = false,
    this.snapshotFails = false,
  });

  final List<String> ids;
  final bool logFails;
  final bool snapshotFails;
  final List<String> asked = [];
  int snapshots = 0;

  @override
  ServiceKey get service => ServiceKey.portainer;

  @override
  Future<ContainerSnapshot> getSnapshot(String hostId) async {
    snapshots++;
    if (snapshotFails) throw StateError('off');
    return ContainerSnapshot.of(const [], [for (final id in ids) _radarr(id)]);
  }

  @override
  Future<List<LogLine>> getLog(
    String hostId,
    ContainerRef container, {
    int lines = kContainerLogLines,
  }) async {
    asked.add(container.id);
    if (logFails || !ids.contains(container.id)) throw _LogFailed();
    return [LogLine(text: 'log of ${container.id}')];
  }

  @override
  Future<String?> getVersion() => throw UnimplementedError();

  @override
  Future<List<ContainerHost>> getHosts() => throw UnimplementedError();

  @override
  Future<String?> getCompose(String hostId, String stackId) =>
      throw UnimplementedError();

  @override
  Future<void> runStack(String hostId, ManagedStack stack, StackVerb verb) =>
      throw UnimplementedError();

  @override
  Future<void> runContainer(
    String hostId,
    ContainerRef container,
    ContainerVerb verb,
  ) async {
    asked.add(container.id);
    if (!ids.contains(container.id)) throw ContainerCommandFailed('No such');
  }

  @override
  void close() {}
}
