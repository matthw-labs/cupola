/// The qBittorrent selection bar: two rows on a phone, four actions that each
/// say their word, and enough room at a large reading size to reach Delete.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_screen.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_selection_bar.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_tile.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

import '../../../../test_helpers/profiles/profiles.dart';
import '../../../../test_helpers/settings_scope.dart';
import '../../../../test_helpers/tooltip_finders.dart';

const _deleteKey = ValueKey('torrent-selection-delete');
const _resumeKey = ValueKey('torrent-selection-resume');
const _forceResumeKey = ValueKey('torrent-selection-force-resume');
const _stopKey = ValueKey('torrent-selection-stop');

Torrent _torrent(String hash, String name) => Torrent.fromJson({
  'hash': hash,
  'name': name,
  'size': 1024 * 1024 * 1024,
  'progress': 0.4,
  'state': 'downloading',
  'dlspeed': 1024 * 1024,
  'upspeed': 1024,
  'eta': 3600,
  'category': 'radarr',
  'tags': const <String>[],
  'ratio': 1.2,
  'added_on': 1700000000,
});

/// The real queue screen with two deterministic rows, at a set width and
/// reading size. The providers are the empty queue test's own set: the list,
/// its polling, and the session figures, so nothing leaves the process.
Future<void> _pumpQueue(
  WidgetTester tester, {
  required double width,
  required double textScale,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final torrents = [
    _torrent('a1f0c3d4e5f60718293a4b5c6d7e8f9012345611', 'Alpha.Release'),
    _torrent('a1f0c3d4e5f60718293a4b5c6d7e8f9012345612', 'Bravo.Release'),
  ];

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => settingsWith(qbittorrentUrl: 'http://qb.test'),
        ),
        torrentsProvider.overrideWith((ref) async => torrents),
        allTorrentsProvider.overrideWith((ref) async => torrents),
        torrentPollingProvider.overrideWith((ref) {}),
        serviceKpiProvider.overrideWith(
          (ref, service) async => const <ServiceKpi>[],
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: const QbittorrentScreen(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Long-presses the first row, then the second: the gesture selection is for,
/// on the queue the screen actually draws.
Future<void> _selectTwo(WidgetTester tester) async {
  await tester.longPress(find.text('Alpha.Release'));
  await tester.pumpAndSettle();
  expect(find.text('1 selected'), findsOneWidget);

  final second = find.text('Bravo.Release');
  await tester.ensureVisible(second);
  await tester.pumpAndSettle();
  await tester.longPress(second);
  await tester.pumpAndSettle();
  expect(find.text('2 selected'), findsOneWidget);
}

/// Every action's box, against the frame it has to stay inside.
void _expectActionInBounds(
  WidgetTester tester,
  Key key,
  double width,
  double height,
) {
  final rect = tester.getRect(find.byKey(key));
  expect(rect.left, greaterThanOrEqualTo(0), reason: '$key left');
  expect(rect.top, greaterThanOrEqualTo(0), reason: '$key top');
  expect(rect.right, lessThanOrEqualTo(width), reason: '$key right');
  expect(rect.bottom, lessThanOrEqualTo(height), reason: '$key bottom');
  expect(rect.width, greaterThanOrEqualTo(44), reason: '$key width');
  expect(rect.height, greaterThanOrEqualTo(44), reason: '$key height');
}

void main() {
  testWidgets('a row offers its own menu until a selection starts, and none '
      'while one is being made', (tester) async {
    await _pumpQueue(tester, width: 390, textScale: 1);

    expect(find.byUiTooltip('Actions for Alpha.Release'), findsOneWidget);

    await tester.longPress(find.text('Alpha.Release'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);

    // The bar acts on the selection now: a row's menu would act on another set.
    expect(find.byUiTooltip('Actions for Alpha.Release'), findsNothing);
    expect(find.byUiTooltip('Actions for Bravo.Release'), findsNothing);
  });

  for (final width in <double>[320, 390]) {
    testWidgets(
      'at ${width.toInt()}pt and 200% text, two long-pressed torrents open the '
      'real confirmation, whose cancel leaves the selection and the queue alone',
      (tester) async {
        await _pumpQueue(tester, width: width, textScale: 2);

        await _selectTwo(tester);

        // The count opens the first row and Cancel closes it.
        final count = tester.getRect(find.text('2 selected'));
        expect(count.left, lessThan(width / 2));
        final cancel = tester.getRect(
          find.byKey(const ValueKey('torrent-selection-cancel')),
        );
        expect(cancel.right, greaterThan(width / 2));

        // Every action says its word, whole, and keeps a 44pt target.
        for (final label in [
          'Resume',
          'Force resume',
          'Stop',
          'Remove torrents',
        ]) {
          expect(find.text(label), findsOneWidget, reason: label);
        }
        for (final key in [_resumeKey, _forceResumeKey, _stopKey, _deleteKey]) {
          _expectActionInBounds(tester, key, width, 1600);
        }
        expect(tester.takeException(), isNull);

        // Remove opens the one confirmation, with the files choice intact.
        await tester.tap(find.byKey(_deleteKey));
        await tester.pumpAndSettle();
        expect(find.text('Remove 2 torrents?'), findsOneWidget);
        expect(
          find.widgetWithText(FilledButton, 'Remove torrents'),
          findsOneWidget,
        );
        expect(find.text('Delete files'), findsOneWidget);

        // Cancelling writes nothing and keeps both rows selected.
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(TextButton, 'Cancel'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('2 selected'), findsOneWidget);
        expect(find.text('Alpha.Release'), findsOneWidget);
        expect(find.text('Bravo.Release'), findsOneWidget);
      },
    );
  }

  testWidgets('a phone at 200% reflows the four actions into two equal rows', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeInstanceProvider.overrideWith((ref, service) => null),
          selectedTorrentHashesProvider(
            '',
          ).overrideWith((ref) => {'hash-a', 'hash-b'}),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: TorrentSelectionBar(onConfirmDelete: () {}),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final resume = tester.getRect(find.byKey(_resumeKey));
    final forceResume = tester.getRect(find.byKey(_forceResumeKey));
    final stop = tester.getRect(find.byKey(_stopKey));
    final delete = tester.getRect(find.byKey(_deleteKey));

    expect(forceResume.top, closeTo(resume.top, 0.5));
    expect(stop.top, closeTo(delete.top, 0.5));
    expect(stop.top, greaterThan(resume.bottom));
    expect(resume.width, closeTo(forceResume.width, 0.5));
    expect(stop.width, closeTo(delete.width, 0.5));
    expect(resume.width, closeTo(stop.width, 0.5));
    expect(tester.takeException(), isNull);
  });

  for (final scale in <double>[1, 2]) {
    testWidgets('a roomy frame keeps one row at ${scale}x text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            activeInstanceProvider.overrideWith((ref, service) => null),
            selectedTorrentHashesProvider(
              '',
            ).overrideWith((ref) => {'hash-a', 'hash-b'}),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: TorrentSelectionBar(onConfirmDelete: () {}),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final centres = [
        for (final key in [
          const ValueKey('torrent-selection-cancel'),
          _resumeKey,
          _forceResumeKey,
          _stopKey,
          _deleteKey,
        ])
          tester.getCenter(find.byKey(key)).dy,
      ];
      for (final centre in centres) {
        expect(centre, closeTo(centres.first, 0.5));
      }
      // One row, and every action still clears its 44pt target inside the
      // window: a label that needed more room wrapped in its own bounded cell
      // instead of pushing Delete past the right edge.
      for (final key in [_resumeKey, _forceResumeKey, _stopKey, _deleteKey]) {
        _expectActionInBounds(tester, key, 1200, 900);
      }
      expect(find.text('Force resume'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a frame too narrow for one row at 200% stacks the actions '
      'under the count', (tester) async {
    await tester.binding.setSurfaceSize(const Size(720, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeInstanceProvider.overrideWith((ref, service) => null),
          selectedTorrentHashesProvider(
            '',
          ).overrideWith((ref) => {'hash-a', 'hash-b'}),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: TorrentSelectionBar(onConfirmDelete: () {}),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Two rows: the count and Cancel first, then the actions under them.
    final count = tester.getRect(find.text('2 selected'));
    final resume = tester.getRect(find.byKey(_resumeKey));
    expect(resume.top, greaterThan(count.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Delete is the neutral fill, never a tone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final theme = AppTheme.darkTheme();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeInstanceProvider.overrideWith((ref, service) => null),
          selectedTorrentHashesProvider(
            '',
          ).overrideWith((ref) => {'hash-a', 'hash-b'}),
        ],
        child: MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: TorrentSelectionBar(onConfirmDelete: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = tester.widget<TextButton>(find.byKey(_deleteKey));
    expect(
      button.style?.backgroundColor?.resolve(<WidgetState>{}),
      theme.colorScheme.surfaceContainerHighest,
    );
  });

  testWidgets('every action is a named button, not a glyph', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeInstanceProvider.overrideWith((ref, service) => null),
          selectedTorrentHashesProvider(
            '',
          ).overrideWith((ref) => {'hash-a', 'hash-b'}),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: TorrentSelectionBar(onConfirmDelete: () {}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Force resume was the icon with a tooltip, and Remove named itself only
    // in a tooltip too: both now say their name to assistive tech.
    for (final label in [
      'Resume',
      'Force resume',
      'Stop',
      'Remove selected torrents',
    ]) {
      expect(
        find.semantics.byLabel(label),
        isSemantics(isButton: true, hasTapAction: true),
        reason: label,
      );
    }
  });

  testWidgets('opening the confirmation writes nothing to the queue', (
    tester,
  ) async {
    final harness = await pumpWithProfile(
      tester,
      Profiles.p4,
      surfaceSize: const Size(390, 1600),
      child: const QbittorrentScreen(),
    );

    final before = harness.network.requestsTo(WorldIds.qbittorrent).length;

    await tester.longPress(find.byType(TorrentTile).first);
    await harness.settle(tester);
    final second = find.byType(TorrentTile).at(1);
    await tester.ensureVisible(second);
    await harness.settle(tester);
    await tester.longPress(second);
    await harness.settle(tester);
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.byKey(_deleteKey));
    await harness.settle(tester);
    expect(find.text('Remove 2 torrents?'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Cancel'),
      ),
    );
    await harness.settle(tester);

    final writes = harness.network
        .requestsTo(WorldIds.qbittorrent)
        .skip(before)
        .where((request) => request.path == '/api/v2/torrents/delete');
    expect(writes, isEmpty);
    expect(find.text('2 selected'), findsOneWidget);

    await harness.unmount(tester);
  });
}
