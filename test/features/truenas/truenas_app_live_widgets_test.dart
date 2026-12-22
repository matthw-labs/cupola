import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_logs_screen.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/release_search/presentation/release_search_lifecycle.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

const _urlLauncherChannel = MethodChannel('plugins.flutter.io/url_launcher');

TrueNasApp _app({
  String state = 'RUNNING',
  List<TrueNasAppContainer> containers = const [],
}) => TrueNasApp(
  name: 'jellyfin',
  title: 'Jellyfin',
  state: state,
  containers: containers,
);

const _container = TrueNasAppContainer(
  serviceName: 'jellyfin',
  image: 'jellyfin:10',
  state: 'running',
  id: 'c1f0',
);

Future<List<dynamic>> _common(TrueNasApp app) async => [
  ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
  capabilityOverride(),
  truenasAppProvider.overrideWith((ref, name) async => app),
  truenasAppUpgradeSummaryProvider.overrideWith(
    (ref, name) async => throw StateError('no changelog in this test'),
  ),
  truenasAppRollbackVersionsProvider.overrideWith(
    (ref, name) async => const [],
  ),
  truenasVersionProvider.overrideWith((ref) async => null),
];

Future<void> _pumpDetail(
  WidgetTester tester, {
  required TrueNasApp app,
  required Stream<TrueNasAppStats?> stats,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await _common(app),
        truenasAppStatsProvider.overrideWith((ref, name) => stats),
      ],
      child: const MaterialApp(home: TrueNasAppDetailScreen(name: 'jellyfin')),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _pumpLogs(
  WidgetTester tester, {
  required Stream<TrueNasContainerLog> log,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await _common(_app(containers: const [_container])),
        truenasContainerLogProvider.overrideWith((ref, key) => log),
      ],
      child: const MaterialApp(
        home: TrueNasAppLogsScreen(appName: 'jellyfin', containerId: 'c1f0'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

final _stats = TrueNasAppStats(
  appName: 'jellyfin',
  cpuPercent: 3.4,
  memoryBytes: 642252800,
  rxBytesPerSecond: 1000000,
  txBytesPerSecond: 200000,
);

Finder _resourceLine() => find.textContaining('CPU');

/// Delivers one value to a stream the page listens to, then lets the page
/// build it: a stream event lands on the next microtask, a frame after that.
Future<void> _emit<T>(
  WidgetTester tester,
  StreamController<T> controller,
  T value,
) async {
  controller.add(value);
  await tester.pump();
  await tester.pump();
}

void main() {
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_urlLauncherChannel, (call) async => null);
  });

  group('the resource line on the app page', () {
    testWidgets('shimmers until the first figures arrive', (tester) async {
      final stats = StreamController<TrueNasAppStats?>();
      addTearDown(() => unawaited(stats.close()));
      await _pumpDetail(tester, app: _app(), stats: stats.stream);

      expect(find.byType(ShimmerPlaceholder), findsOneWidget);
      expect(_resourceLine(), findsNothing);
    });

    testWidgets('reads the figures in the header order', (tester) async {
      final stats = StreamController<TrueNasAppStats?>();
      addTearDown(() => unawaited(stats.close()));
      await _pumpDetail(tester, app: _app(), stats: stats.stream);

      stats.add(_stats);
      await tester.pump();

      final line = tester.widget<Text>(_resourceLine()).data!;
      expect(line, startsWith('CPU\u00A03%'));
      expect(line, contains('Memory\u00A0'));
      expect(line, contains(formatBytesPerSecond(1200000)));
      expect(line.indexOf('CPU'), lessThan(line.indexOf('Memory')));
      expect(line.indexOf('Memory'), lessThan(line.indexOf('Network')));
    });

    testWidgets('a figure the event lacks reads an em dash, not a zero', (
      tester,
    ) async {
      final stats = StreamController<TrueNasAppStats?>();
      addTearDown(() => unawaited(stats.close()));
      await _pumpDetail(tester, app: _app(), stats: stats.stream);

      stats.add(const TrueNasAppStats(appName: 'jellyfin'));
      await tester.pump();

      final line = tester.widget<Text>(_resourceLine()).data!;
      expect(line, contains('CPU\u00A0—'));
      expect(line, contains('Memory\u00A0—'));
      expect(line, contains('Network\u00A0—'));
      expect(line, isNot(contains('0')));
    });

    testWidgets(
      'shimmers at most ten seconds, then draws nothing until a frame',
      (tester) async {
        final stats = StreamController<TrueNasAppStats?>();
        addTearDown(() => unawaited(stats.close()));
        await _pumpDetail(tester, app: _app(), stats: stats.stream);

        await tester.pump(const Duration(seconds: 9));
        expect(find.byType(ShimmerPlaceholder), findsOneWidget);

        await tester.pump(const Duration(seconds: 2));
        expect(find.byType(ShimmerPlaceholder), findsNothing);
        expect(_resourceLine(), findsNothing);

        await tester.pump(const Duration(seconds: 19));
        expect(_resourceLine(), findsNothing);

        stats.add(_stats);
        await tester.pump();
        await tester.pump();
        expect(_resourceLine(), findsOneWidget);
      },
    );

    testWidgets('draws no line on an error or a refusal', (tester) async {
      final stats = StreamController<TrueNasAppStats?>();
      addTearDown(() => unawaited(stats.close()));
      await _pumpDetail(tester, app: _app(), stats: stats.stream);

      stats.addError(const TrueNasException('Apps are not available'));
      await tester.pump();
      await tester.pump();

      expect(_resourceLine(), findsNothing);
      expect(find.byType(InlineErrorRetry), findsNothing);
    });

    testWidgets('is absent for an app that is not running', (tester) async {
      final stats = StreamController<TrueNasAppStats?>();
      addTearDown(() => unawaited(stats.close()));
      await _pumpDetail(
        tester,
        app: _app(state: 'STOPPED'),
        stats: stats.stream,
      );

      stats.add(_stats);
      await tester.pump();
      expect(_resourceLine(), findsNothing);
      expect(find.byType(ShimmerPlaceholder), findsNothing);
    });
  });

  group('the containers section', () {
    testWidgets('each container with an id opens its Logs page', (
      tester,
    ) async {
      final stats = StreamController<TrueNasAppStats?>();
      addTearDown(() => unawaited(stats.close()));
      await _pumpDetail(
        tester,
        app: _app(
          containers: const [
            _container,
            TrueNasAppContainer(
              serviceName: 'sidecar',
              image: 'busybox',
              state: 'running',
            ),
          ],
        ),
        stats: stats.stream,
      );

      expect(find.byIcon(Symbols.chevron_right_rounded), findsOneWidget);
    });

    testWidgets('a container row is one button node that says what it does', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final stats = StreamController<TrueNasAppStats?>();
      addTearDown(() => unawaited(stats.close()));
      await _pumpDetail(
        tester,
        app: _app(containers: const [_container]),
        stats: stats.stream,
      );

      expect(
        tester.getSemantics(
          find.bySemanticsLabel('jellyfin, Running, jellyfin:10'),
        ),
        matchesSemantics(
          label: 'jellyfin, Running, jellyfin:10',
          hint: 'Opens its log',
          isButton: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    });

    test('the Logs route names its container in the query', () {
      expect(
        ServiceRoutes.truenasAppLogs('jellyfin', 'c1f0'),
        endsWith('/apps/app/jellyfin/logs?container=c1f0'),
      );
    });
  });

  group('the Logs page', () {
    testWidgets('says no lines yet, then draws the lines with their times', (
      tester,
    ) async {
      final log = StreamController<TrueNasContainerLog>();
      addTearDown(() => unawaited(log.close()));
      await _pumpLogs(tester, log: log.stream);
      await _emit(
        tester,
        log,
        const TrueNasContainerLog(lines: [], ended: false),
      );

      expect(find.text('Logs'), findsWidgets);
      expect(find.textContaining('jellyfin'), findsWidgets);
      expect(find.text('No lines yet.'), findsOneWidget);

      await _emit(
        tester,
        log,
        TrueNasContainerLog(
          lines: [
            TrueNasLogLine(
              text: 'ready to serve',
              timestamp: DateTime(2026, 12, 7, 9, 5, 7),
            ),
          ],
          ended: false,
        ),
      );
      await tester.pump();
      expect(find.textContaining('ready to serve'), findsOneWidget);
      expect(find.text('No lines yet.'), findsNothing);
    });

    testWidgets('a warning or error line is amber, the others are ink', (
      tester,
    ) async {
      final log = StreamController<TrueNasContainerLog>();
      addTearDown(() => unawaited(log.close()));
      await _pumpLogs(tester, log: log.stream);
      await _emit(
        tester,
        log,
        TrueNasContainerLog(
          lines: const [
            TrueNasLogLine(text: '[WRN] slow disk'),
            TrueNasLogLine(text: 'started fine'),
          ],
          ended: false,
        ),
      );
      await tester.pump();

      final context = tester.element(find.byType(TrueNasAppLogsScreen));
      final theme = Theme.of(context);
      final amber = statusToneColor(theme.colorScheme, StatusTone.warning);

      Color? colorOf(String text) {
        final widget = tester.widget<Text>(find.textContaining(text).first);
        final spans = (widget.textSpan! as TextSpan).children!.cast<TextSpan>();
        return spans.last.style?.color;
      }

      expect(colorOf('[WRN] slow disk'), amber);
      expect(colorOf('started fine'), theme.colorScheme.onSurface);
    });

    testWidgets('the ended line closes the list', (tester) async {
      final log = StreamController<TrueNasContainerLog>();
      addTearDown(() => unawaited(log.close()));
      await _pumpLogs(tester, log: log.stream);
      await _emit(
        tester,
        log,
        const TrueNasContainerLog(
          lines: [TrueNasLogLine(text: 'bye')],
          ended: true,
        ),
      );
      await tester.pump();
      expect(find.text('The log ended here.'), findsOneWidget);
      // Nothing new will come: the follow switch is gone.
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('a failure draws the retry, with the lines still there', (
      tester,
    ) async {
      final log = StreamController<TrueNasContainerLog>();
      addTearDown(() => unawaited(log.close()));
      await _pumpLogs(tester, log: log.stream);
      await _emit(
        tester,
        log,
        const TrueNasContainerLog(
          lines: [TrueNasLogLine(text: 'kept')],
          ended: false,
        ),
      );
      await tester.pump();
      log.addError(const TrueNasException('Connection lost'));
      await tester.pump();
      await tester.pump();

      expect(find.byType(InlineErrorRetry), findsOneWidget);
      expect(find.textContaining('kept'), findsOneWidget);
    });

    testWidgets('following lands on the newest line, clear of the nav bar', (
      tester,
    ) async {
      // A phone: 390 pt wide, where long lines wrap onto two or three rows.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final log = StreamController<TrueNasContainerLog>();
      addTearDown(() => unawaited(log.close()));
      await _pumpLogs(tester, log: log.stream);

      final lines = [
        for (var i = 0; i < 150; i++)
          TrueNasLogLine(
            text:
                'row $i ${List.filled(i % 12, 'lorem ipsum dolor').join(' ')}',
          ),
      ];
      await _emit(tester, log, TrueNasContainerLog(lines: lines, ended: false));
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      final list = find.byKey(const ValueKey('truenas-app-logs-list'));
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.pixels, position.maxScrollExtent);

      final context = tester.element(find.byType(TrueNasAppLogsScreen));
      final bottomPadding = FloatingNavBarMetrics.getScrollViewBottomPadding(
        context,
      );
      final newest = tester.getRect(find.textContaining('row 149 '));
      expect(
        newest.bottom,
        lessThanOrEqualTo(tester.getRect(list).bottom - bottomPadding),
      );
    });

    testWidgets('follow keeps the newest line in view until a scroll up', (
      tester,
    ) async {
      final log = StreamController<TrueNasContainerLog>();
      addTearDown(() => unawaited(log.close()));
      await _pumpLogs(tester, log: log.stream);
      final lines = [
        for (var i = 0; i < 80; i++) TrueNasLogLine(text: 'row $i'),
      ];
      await _emit(tester, log, TrueNasContainerLog(lines: lines, ended: false));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final list = find.byKey(const ValueKey('truenas-app-logs-list'));
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      expect(
        scrollable.position.pixels,
        greaterThan(scrollable.position.maxScrollExtent - 20),
        reason: 'follow starts at the newest line',
      );
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      await tester.drag(list, const Offset(0, 300));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      // Pinned above the list: on screen and hit-testable after the scroll.
      final toggle = find.byType(Switch);
      expect(tester.getRect(toggle).top, lessThan(200));
      await tester.tap(toggle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        scrollable.position.pixels,
        greaterThan(scrollable.position.maxScrollExtent - 20),
        reason: 'turning follow back on jumps to the newest line',
      );
    });
  });

  group('the live reads follow the page', () {
    Future<ProviderContainer> mountDetail(
      WidgetTester tester,
      StreamController<TrueNasAppStats?> stats,
    ) async {
      final container = ProviderContainer(
        overrides: [
          ...await _common(_app()),
          truenasAppStatsProvider.overrideWith((ref, name) => stats.stream),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: TrueNasAppDetailScreen(name: 'jellyfin'),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return container;
    }

    Future<ProviderContainer> mountLogs(
      WidgetTester tester,
      StreamController<TrueNasContainerLog> log,
    ) async {
      final container = ProviderContainer(
        overrides: [
          ...await _common(_app(containers: const [_container])),
          truenasContainerLogProvider.overrideWith((ref, key) => log.stream),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: TrueNasAppLogsScreen(
              appName: 'jellyfin',
              containerId: 'c1f0',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return container;
    }

    Future<void> unmount(
      WidgetTester tester,
      ProviderContainer container,
    ) async {
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await tester.pump();
    }

    void setForeground(ProviderContainer container, bool on) {
      container.read(appInForegroundProvider.notifier).set(on);
    }

    testWidgets('a backgrounded app cancels the figures; back in the '
        'foreground it listens again and keeps the last figures meanwhile', (
      tester,
    ) async {
      final stats = StreamController<TrueNasAppStats?>.broadcast();
      addTearDown(() => unawaited(stats.close()));
      final container = await mountDetail(tester, stats);

      await _emit(tester, stats, _stats);
      expect(stats.hasListener, isTrue);
      expect(_resourceLine(), findsOneWidget);

      setForeground(container, false);
      await tester.pump();
      await tester.pump();
      expect(stats.hasListener, isFalse);
      expect(_resourceLine(), findsOneWidget);
      expect(find.byType(ShimmerPlaceholder), findsNothing);

      setForeground(container, true);
      await tester.pump();
      await tester.pump();
      expect(stats.hasListener, isTrue);
      // The new subscription has no frame yet: the line keeps what it showed.
      expect(_resourceLine(), findsOneWidget);
      expect(find.byType(ShimmerPlaceholder), findsNothing);
      expect(
        tester.widget<Text>(_resourceLine()).data,
        startsWith('CPU\u00A03%'),
      );

      await _emit(
        tester,
        stats,
        const TrueNasAppStats(appName: 'jellyfin', cpuPercent: 9),
      );
      expect(
        tester.widget<Text>(_resourceLine()).data,
        startsWith('CPU\u00A09%'),
      );

      await unmount(tester, container);
    });

    testWidgets(
      'a backgrounded app cancels the Logs follow; back in the '
      'foreground the old lines stay until the new tail, with no duplicates',
      (tester) async {
        final log = StreamController<TrueNasContainerLog>.broadcast();
        addTearDown(() => unawaited(log.close()));
        final container = await mountLogs(tester, log);

        TrueNasLogLine line(String text) => TrueNasLogLine(text: text);
        await _emit(
          tester,
          log,
          TrueNasContainerLog(
            lines: [line('row a'), line('row b')],
            ended: false,
          ),
        );
        expect(log.hasListener, isTrue);
        expect(find.textContaining('row a'), findsOneWidget);

        setForeground(container, false);
        await tester.pump();
        await tester.pump();
        expect(log.hasListener, isFalse);
        expect(find.textContaining('row a'), findsOneWidget);
        expect(find.textContaining('row b'), findsOneWidget);

        setForeground(container, true);
        await tester.pump();
        await tester.pump();
        expect(log.hasListener, isTrue);
        expect(find.textContaining('row a'), findsOneWidget);
        expect(find.text('No lines yet.'), findsNothing);

        // The first frame of a new subscription is empty: it must not blank
        // the lines already on screen.
        await _emit(
          tester,
          log,
          const TrueNasContainerLog(lines: [], ended: false),
        );
        expect(find.textContaining('row a'), findsOneWidget);
        expect(find.text('No lines yet.'), findsNothing);

        // The provider starts again from the tail: it repeats the lines it has
        // already shown, and each must appear once.
        await _emit(
          tester,
          log,
          TrueNasContainerLog(
            lines: [line('row a'), line('row b'), line('row c')],
            ended: false,
          ),
        );
        for (final text in ['row a', 'row b', 'row c']) {
          expect(find.textContaining(text), findsOneWidget, reason: text);
        }

        await unmount(tester, container);
      },
    );
  });
}
