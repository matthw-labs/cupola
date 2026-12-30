import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import '../../../test_helpers/tooltip_finders.dart';

void main() {
  testWidgets('pushes a service home from the stack and pops back', (
    tester,
  ) async {
    final router = _buildRouter('/stack');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        // The app bar reads settings now: it has to know whether this service
        // has a second connection before it decides to show a lens badge.
        overrides: [
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open-service-radarr')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('service-home-title-radarr')),
      findsOneWidget,
    );
    expect(find.text('Radarr body'), findsOneWidget);

    // The title is the room's name, not a control: the dropdown picker it
    // used to open was retired when the Portal became the one switcher.
    expect(find.byKey(const ValueKey('service-home-switcher')), findsNothing);

    await tester.tap(find.byUiTooltip('Back to Stack'));
    await tester.pumpAndSettle();

    expect(router.state.uri.toString(), '/stack');
    expect(find.text('Stack home'), findsOneWidget);
  });

  testWidgets('back and activity actions navigate to parent routes', (
    tester,
  ) async {
    final router = _buildRouter('/stack');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        // The app bar reads settings now: it has to know whether this service
        // has a second connection before it decides to show a lens badge.
        overrides: [
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open-service-lidarr')));
    await tester.pumpAndSettle();

    await tester.tap(find.byUiTooltip('Activity'));
    await tester.pumpAndSettle();

    expect(router.state.uri.toString(), '/activity');
    expect(find.text('Activity page'), findsOneWidget);

    router.go('/stack/lidarr');
    await tester.pumpAndSettle();

    await tester.tap(find.byUiTooltip('Back to Stack'));
    await tester.pumpAndSettle();

    expect(router.state.uri.toString(), '/stack');
    expect(find.text('Stack home'), findsOneWidget);
  });

  testWidgets('with nothing beneath it, back goes to Stack', (tester) async {
    // A service home that is the first page of its navigator has nothing to
    // pop, and the button used to go to the service itself: it did nothing.
    final router = GoRouter(
      initialLocation: '/stack/lidarr',
      routes: [
        GoRoute(
          path: '/stack',
          builder: (_, _) => const Scaffold(body: Text('Stack home')),
        ),
        GoRoute(
          path: '/stack/lidarr',
          builder: (_, _) => const ServiceHomeScreen(
            service: ServiceKey.lidarr,
            child: Scaffold(body: Text('Lidarr body')),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byUiTooltip('Back to Stack'));
    await tester.pumpAndSettle();

    expect(router.state.uri.toString(), '/stack');
    expect(find.text('Stack home'), findsOneWidget);
  });

  testWidgets('a screen reader hears the service even where its name has no '
      'room beside the connection', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view
      ..physicalSize = const Size(320, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = _buildRouter('/stack/qbittorrent');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialActiveInstancesProvider.overrideWithValue(const {}),
          currentSettingsProvider.overrideWith(
            (ref) => const SettingsModel(
              instances: [
                ServiceInstance(
                  id: 'qbittorrent',
                  service: ServiceKey.qbittorrent,
                  label: 'HD',
                  url: 'https://one.lan',
                  credential: 'k',
                ),
                ServiceInstance(
                  id: 'qbittorrent-2',
                  service: ServiceKey.qbittorrent,
                  label: '4K',
                  url: 'https://two.lan',
                  credential: 'k',
                ),
              ],
            ),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: Material(child: child),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final drawn = tester.widget<Text>(
      find.byKey(const ValueKey('service-home-title-qbittorrent')),
    );
    expect(drawn.data, isEmpty, reason: 'the case this test is about');
    expect(find.semantics.byLabel(ServiceKey.qbittorrent.shortTitle), findsOne);
    expect(find.semantics.byLabel('Lens: HD'), findsOne);
    handle.dispose();
  });

  testWidgets('the activity action sits on the gutter, not short of it', (
    tester,
  ) async {
    // A Flexible title beside a Spacer split the free width in half and kept
    // what it did not use, so the action sat ~56pt in from the edge on a
    // 390pt phone in Inter. The test font's glyphs are a full em wide, so the
    // bar is widened until the title is shorter than its half again.
    tester.view.physicalSize = const Size(600, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = _buildRouter('/stack/plex');
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final action = tester.getRect(
      find.ancestor(
        of: find.byUiTooltip('Activity'),
        matching: find.byType(IconButton),
      ),
    );
    expect(action.right, closeTo(600 - AppSpacing.gutter, 0.5));
  });
}

GoRouter _buildRouter(String initialLocation) {
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      GoRoute(
        path: '/stack',
        builder: (context, state) => Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                const Text('Stack home'),
                for (final service in ServiceKey.values)
                  TextButton(
                    key: ValueKey('open-service-${service.routeParam}'),
                    onPressed: () =>
                        context.push('/stack/${service.routeParam}'),
                    child: Text('Open ${service.title}'),
                  ),
              ],
            ),
          ),
        ),
        routes: [
          for (final service in ServiceKey.values)
            GoRoute(
              path: service.routeParam,
              builder: (context, state) => ServiceHomeScreen(
                service: service,
                child: Scaffold(body: Text('${service.title} body')),
              ),
            ),
        ],
      ),
      GoRoute(
        path: '/activity',
        builder: (context, state) =>
            const Scaffold(body: Text('Activity page')),
      ),
    ],
  );
}
