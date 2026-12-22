/// An open room stays on the machine it opened on. Two hosts here each run a
/// `cache`, which is what made the difference: a page that moved to the other
/// host kept its title, and its Stop reached another container.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/profiles/profiles.dart';
import '../../test_helpers/tooltip_finders.dart';

const _service = ServiceKey.portainer;

void main() {
  group('the host a room shows', () {
    final attic = _host('attic');
    final nas = _host('nas');

    test('is asked once, and held when it goes off', () {
      final room = ContainerRoomHost();
      expect(room.of([nas, attic], null), nas);

      final off = _host('nas', answering: false);
      expect(room.of([off, attic], null), off);
      // A list that came back empty does not lose it.
      expect(room.of(const [], null), isNull);
      expect(room.of([off, attic], null), off);
    });

    test('opens on one that answers, and moves when it is chosen', () {
      final off = _host('nas', answering: false);
      final room = ContainerRoomHost();
      expect(room.of([off, attic], null), attic);
      expect(room.of([off, attic], 'nas'), off);
    });
  });

  testWidgets('a page stays on its host when that goes off, and says so', (
    tester,
  ) async {
    final manager = _TwoHosts();
    final container = await _open(tester, manager);
    expect(find.text('nas'), findsOneWidget);

    manager.nasAnswers = false;
    container.invalidate(containerHostsProvider(_service));
    await _settle(tester);

    expect(
      find.text(
        'Portainer answered, and it cannot reach nas, so what is below is from '
        'the last read.',
      ),
      findsOneWidget,
    );
    expect(find.text('attic'), findsNothing);
    await _close(tester);
  });

  testWidgets('the question before a stop names the host', (tester) async {
    final manager = _TwoHosts();
    await _open(tester, manager);

    await tester.tap(find.text('Stop'));
    await _settle(tester);
    expect(find.text('Stop cache on nas?'), findsOneWidget);
    await tester.tap(find.text('Stop container'));
    await _settle(tester);

    expect(manager.stopped, ['nas/nas-cache']);
    await _close(tester);
  });

  testWidgets('a page does not become the same name on a host chosen later', (
    tester,
  ) async {
    final container = await _open(tester, _TwoHosts());

    container
        .read(containerHostLensProvider(_service).notifier)
        .select('attic');
    await _settle(tester);

    expect(
      find.textContaining(
        'This container is on nas, and Portainer shows attic',
      ),
      findsOneWidget,
    );
    expect(find.text('Stop'), findsNothing);
    await _close(tester);
  });

  testWidgets('the rows of one connection are gone when the lens moves to '
      'another', (tester) async {
    final home = _TwoHosts();
    final cabin = _TwoHosts()..reading = Completer<void>();
    var connection = (id: 'home', url: 'https://home.test');
    final container = await _open(
      tester,
      home,
      location: '${ServiceRoutes.portainer}/containers',
      overrides: [
        containerConnectionProvider(_service).overrideWith((ref) => connection),
        containerClientProvider(_service).overrideWith(
          (ref) => ref.watch(containerConnectionProvider(_service)).id == 'home'
              ? home
              : cabin,
        ),
      ],
    );
    expect(find.byUiTooltip('Stop cache'), findsOneWidget);

    connection = (id: 'cabin', url: 'https://cabin.test');
    container.invalidate(containerConnectionProvider(_service));
    await _settle(tester);
    // Home's `cache` under the cabin's name, with a Stop that reached the
    // cabin's: there is nothing to tap until the cabin has answered.
    expect(find.byUiTooltip('Stop cache'), findsNothing);

    cabin.reading!.complete();
    await _settle(tester);
    expect(find.byUiTooltip('Stop cache'), findsOneWidget);
    await _close(tester);
  });
}

ContainerHost _host(String name, {bool answering = true}) =>
    ContainerHost(id: name, name: name, answering: answering);

Future<ProviderContainer> _open(
  WidgetTester tester,
  _TwoHosts manager, {
  String? location,
  List<Override>? overrides,
}) async {
  final harness = await ProfileHarness.start(
    Profiles.p1.withConnection(WorldConnections.portainer),
  );
  await tester.binding.setSurfaceSize(const Size(390, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer(
    overrides: [
      ...harness.overrides,
      ...overrides ??
          [containerClientProvider(_service).overrideWithValue(manager)],
    ],
    retry: (_, _) => null,
  );
  addTearDown(container.dispose);
  final router = container.read(routerProvider)
    ..go(location ?? ServiceRoutes.managedContainer(_service, 'cache'));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: AppTheme.darkTheme(),
        routerConfig: router,
      ),
    ),
  );
  await _settle(tester);
  return container;
}

/// Turns fake time in steps: an open room polls, so it is never idle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _close(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

/// A manager of two hosts, `nas` and `attic`, with a `cache` on each.
class _TwoHosts implements ContainerManagerClient {
  bool nasAnswers = true;

  /// What a read waits for, when a test holds it.
  Completer<void>? reading;
  final stopped = <String>[];

  @override
  ServiceKey get service => _service;

  @override
  Future<List<ContainerHost>> getHosts() async => [
    _host('nas', answering: nasAnswers),
    _host('attic'),
  ];

  @override
  Future<ContainerSnapshot> getSnapshot(String hostId) async {
    await reading?.future;
    return ContainerSnapshot.of(const [], [
      ManagedContainer.fromDocker(
        id: '$hostId-cache',
        name: 'cache',
        state: 'running',
        status: 'Up 3 days',
        image: 'redis:8',
      ),
    ]);
  }

  @override
  Future<void> runContainer(
    String hostId,
    ContainerRef container,
    ContainerVerb verb,
  ) async => stopped.add('$hostId/${container.id}');

  @override
  Future<String?> getVersion() async => '2.45.6';

  @override
  Future<String?> getCompose(String hostId, String stackId) async => null;

  @override
  Future<void> runStack(String hostId, ManagedStack stack, StackVerb verb) =>
      throw UnimplementedError();

  @override
  Future<List<LogLine>> getLog(
    String hostId,
    ContainerRef container, {
    int lines = kContainerLogLines,
  }) async => const [];

  @override
  void close() {}
}
