/// The rooms of the four managers in the app itself, over a demo world that
/// lives: the way from a fault to its log, a stack stopped from its row and
/// started again, the hosts, and what a page says when it cannot do its job.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/router.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/containers/presentation/container_host_lens_button.dart';
import 'package:cupola/features/containers/presentation/container_log_screen.dart';
import 'package:cupola/features/containers/presentation/container_screen.dart';
import 'package:cupola/features/containers/presentation/container_stack_screen.dart';
import 'package:cupola/features/containers/presentation/widgets/container_record_tile.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/profiles/profiles.dart';
import '../../test_helpers/tooltip_finders.dart';

final _household =
    [
      WorldConnections.portainer,
      WorldConnections.dockhand,
      WorldConnections.komodo,
      WorldConnections.arcane,
    ].fold(
      Profiles.p1,
      (profile, connection) => profile.withConnection(connection),
    );

class _Room {
  _Room(this.tester, this.harness, this.router);

  final WidgetTester tester;
  final ProfileHarness harness;
  final GoRouter router;

  static Future<_Room> open(
    WidgetTester tester,
    String location, {
    ConfigProfile? profile,
  }) async {
    final harness = await ProfileHarness.start(profile ?? _household);
    harness.network
      ..live()
      ..followFakeTime(tester.binding);
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final container = harness.container(retry: (_, _) => null);
    final router = container.read(routerProvider)..go(location);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AppTheme.darkTheme(),
          routerConfig: router,
        ),
      ),
    );
    final room = _Room(tester, harness, router);
    await room.settle();
    return room;
  }

  /// Turns fake time in steps, letting real isolates answer. Not until idle:
  /// an open room polls, and the shell animates.
  Future<void> settle([int steps = 20]) async {
    for (var i = 0; i < steps; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.tap(finder.first);
    await settle();
  }

  String get location => router.state.uri.toString();

  Future<void> close() async {
    expect(tester.takeException(), isNull);
    await harness.unmount(tester);
    await tester.pump(const Duration(seconds: 10));
  }
}

/// The detail line of the row called [title].
String _detail(WidgetTester tester, String title) => tester
    .widgetList<ContainerRecordTile>(find.byType(ContainerRecordTile))
    .where((tile) => tile.title == title)
    .map((tile) => tile.underway ?? tile.detail)
    .single
    .replaceAll('\u00A0', ' ');

void main() {
  testWidgets('a fault on the Overview leads to the log that explains it', (
    tester,
  ) async {
    final room = await _Room.open(
      tester,
      '${ServiceRoutes.portainer}/overview',
    );

    expect(find.text('Needs you'), findsOneWidget);
    await room.tap(find.text('immich-machine-learning-1'));
    expect(find.byType(ManagedContainerScreen), findsOneWidget);
    expect(
      find.textContaining('immich-machine-learning:release'),
      findsOneWidget,
    );

    await room.tap(find.text('Log'));
    expect(find.byType(ContainerLogScreen), findsOneWidget);
    expect(find.textContaining('no space left on device'), findsOneWidget);

    room.router.pop();
    await room.settle();
    expect(find.byType(ManagedContainerScreen), findsOneWidget);
    await room.close();
  });

  // Portainer has two hosts here, so its question says which one.
  for (final (service, stack, asked, removed) in const [
    (ServiceKey.portainer, 'media', 'media on nas', true),
    (ServiceKey.dockhand, 'home', 'home', false),
    (ServiceKey.komodo, 'blog', 'blog', false),
    (ServiceKey.arcane, 'books', 'books', true),
  ]) {
    testWidgets('${service.title}: a stack stops from its row, after it is '
        'asked, and starts again', (tester) async {
      final room = await _Room.open(
        tester,
        '${ServiceRoutes.forService(service)}/stacks',
      );
      expect(_detail(tester, stack), startsWith('running'));

      await room.tap(find.byUiTooltip('Stop $stack'));
      expect(find.text('Stop $asked?'), findsOneWidget);
      // Said before it is done, because the two are not the same thing.
      expect(
        find.textContaining('removes its containers'),
        removed ? findsOneWidget : findsNothing,
      );
      await room.tap(find.text('Stop stack'));
      expect(_detail(tester, stack), 'stopped');
      expect(find.text('Stopped $stack'), findsOneWidget);

      // Starting adds, so it asks nothing.
      await room.tap(find.byUiTooltip('Start $stack'));
      expect(_detail(tester, stack), startsWith('running'));
      await room.close();
    });
  }

  testWidgets('a stack stopped behind Portainer\'s back starts again', (
    tester,
  ) async {
    final room = await _Room.open(tester, '${ServiceRoutes.portainer}/stacks');
    expect(_detail(tester, 'paperless'), 'stopped');

    await room.tap(find.byUiTooltip('Start paperless'));

    expect(_detail(tester, 'paperless'), startsWith('running'));
    await room.close();
  });

  testWidgets('a stop that is not confirmed does nothing', (tester) async {
    final room = await _Room.open(tester, '${ServiceRoutes.komodo}/stacks');

    await room.tap(find.byUiTooltip('Stop blog'));
    await room.tap(find.text('Cancel'));

    expect(_detail(tester, 'blog'), startsWith('running'));
    expect(
      room.harness.network
          .requestsTo(WorldIds.komodo)
          .where((r) => r.path.startsWith('/execute/')),
      isEmpty,
    );
    await room.close();
  });

  testWidgets('a refused command says so and leaves the row as it was', (
    tester,
  ) async {
    final room = await _Room.open(
      tester,
      '${ServiceRoutes.portainer}/stacks',
      profile: _household.withBehaviour(
        WorldIds.portainer,
        ConnectionBehaviour.readOnly,
      ),
    );

    await room.tap(find.byUiTooltip('Stop media'));
    await room.tap(find.text('Stop stack'));

    expect(find.textContaining('Could not stop media'), findsOneWidget);
    expect(_detail(tester, 'media'), startsWith('running'));
    await room.close();
  });

  testWidgets('a stack page holds its containers, commands and file', (
    tester,
  ) async {
    final room = await _Room.open(tester, '${ServiceRoutes.arcane}/stacks');

    await room.tap(find.text('books'));
    expect(find.byType(ContainerStackScreen), findsOneWidget);
    for (final command in ['Stop', 'Restart', 'Update']) {
      expect(find.text(command), findsOneWidget, reason: command);
    }
    // Read only when somebody asks: a compose file can hold a password.
    bool readTheFile() => room.harness.network
        .requestsTo(WorldIds.arcane)
        .any((r) => r.path.endsWith('/compose'));
    expect(readTheFile(), isFalse);
    await room.tap(find.text('Show'));
    expect(readTheFile(), isTrue);
    expect(find.textContaining('services:'), findsOneWidget);

    // A container opened from here stays under its stack.
    await room.tap(find.text('books-kavita-1'));
    expect(room.location, startsWith('${ServiceRoutes.arcane}/stacks/'));
    room.router.pop();
    await room.settle();
    expect(find.byType(ContainerStackScreen), findsOneWidget);
    await room.close();
  });

  testWidgets('a stack Portainer did not create says why it takes nothing', (
    tester,
  ) async {
    final room = await _Room.open(
      tester,
      ServiceRoutes.containerStack(ServiceKey.portainer, 'compose:portainer'),
    );

    expect(
      find.textContaining('Portainer did not create this stack'),
      findsOneWidget,
    );
    expect(find.text('Stop'), findsNothing);
    expect(find.text('Compose file'), findsNothing);
    await room.close();
  });

  testWidgets('the host is picked in the bar, from two hosts on', (
    tester,
  ) async {
    final room = await _Room.open(tester, '${ServiceRoutes.portainer}/stacks');
    expect(find.textContaining('on nas'), findsOneWidget);

    await room.tap(find.byType(ContainerHostLensButton));
    await room.tap(find.text('tower').last);

    expect(find.textContaining('on tower'), findsOneWidget);
    expect(find.text('monitoring'), findsOneWidget);
    expect(find.text('media'), findsNothing);

    // One host asks nothing.
    room.router.go('${ServiceRoutes.dockhand}/stacks');
    await room.settle();
    expect(find.byUiTooltip('Docker host'), findsNothing);
    expect(find.textContaining('on pi'), findsNothing);
    await room.close();
  });

  testWidgets('a container that is gone says so', (tester) async {
    final room = await _Room.open(
      tester,
      ServiceRoutes.managedContainer(ServiceKey.komodo, 'nothing-here'),
    );

    expect(find.byType(ManagedContainerScreen), findsOneWidget);
    expect(find.textContaining('not on vps any more'), findsOneWidget);
    await room.close();
  });

  testWidgets('a link with no name lands on the list', (tester) async {
    final room = await _Room.open(
      tester,
      '${ServiceRoutes.komodo}/containers/container',
    );

    expect(room.location, '${ServiceRoutes.komodo}/containers');
    expect(
      find.textContaining('3 containers${dotSeparator}3 up'),
      findsOneWidget,
    );
    await room.close();
  });
}
