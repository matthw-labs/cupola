import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/tag_chip.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/activity_provider.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_item_tiles.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import '../../../../test_helpers/tooltip_finders.dart';

void main() {
  group('QueueItemTile', () {
    testWidgets('renders media-first title, release details, and warning', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QueueItemTile(
              item: {
                'title': 'Movie.2024.2160p.WEB-DL-GROUP',
                'movie': {'title': 'Movie', 'year': 2024},
                'status': 'downloading',
                'trackedDownloadStatus': 'warning',
                'protocol': 'torrent',
                'timeleft': '00:12:00',
                'size': 100,
                'sizeleft': 17,
                'statusMessages': [
                  {
                    'title': 'Import Warning',
                    'messages': ['Needs manual import'],
                  },
                ],
              },
              serviceType: ServiceType.movies,
            ),
          ),
        ),
      );

      expect(find.text('Movie (2024)'), findsOneWidget);
      expect(
        find.textContaining('Movie.2024.2160p.WEB-DL-GROUP'),
        findsOneWidget,
      );
      // The chip row still flags the warning, and the message the service
      // supplied is now spelled out instead of being fetched and discarded.
      expect(find.text('Warning'), findsOneWidget);
      expect(find.textContaining('Needs manual import'), findsOneWidget);
      expect(find.text('torrent'), findsOneWidget);
      // The label and the percentage come from StatusBadge now, so the
      // percentage is tabular and no longer concatenated into a subtitle string
      // that re-flowed on every tick.
      expect(find.text('Downloading'), findsOneWidget);
      expect(find.text('83%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byType(InkWell), findsOneWidget);
    });

    testWidgets('renders fallback title for missing fields', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QueueItemTile(item: {}, serviceType: ServiceType.movies),
          ),
        ),
      );

      expect(find.text('Unknown release'), findsOneWidget);
    });

    testWidgets('does not invent episode zero when episode number is missing', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QueueItemTile(
              item: {
                'title': 'Frieren.S02.Pack.1080p.WEB-DL-GROUP',
                'series': {'title': 'Frieren: Beyond Journey\'s End'},
                'seasonNumber': 2,
              },
              serviceType: ServiceType.series,
            ),
          ),
        ),
      );

      expect(find.text('Frieren: Beyond Journey\'s End'), findsOneWidget);
      expect(
        find.textContaining('Frieren.S02.Pack.1080p.WEB-DL-GROUP'),
        findsOneWidget,
      );
      expect(find.textContaining('S2\u00A0E0'), findsNothing);
    });
  });

  group('GlobalActivityItemTile, the blocklist row', () {
    const blocked = GlobalActivityItem(
      kind: GlobalActivityKind.blocklist,
      service: ServiceKey.radarr,
      serviceType: ServiceType.movies,
      instanceId: 'radarr',
      title: 'Blade Runner 2049',
      subtitle: 'Blade.Runner.2049.2017.2160p.UHD.BluRay-GROUP',
      status: MediaStatusInfo(
        availability: MediaAvailability.available,
        labelOverride: 'Blocked',
        hasWarning: true,
        detail: 'Release was rejected: a manual import',
      ),
      raw: {
        'sourceTitle': 'Blade.Runner.2049.2017.2160p.UHD.BluRay-GROUP',
        'id': 7,
        'movie': {'title': 'Blade Runner 2049', 'year': 2017},
        'date': '2026-10-01T10:00:00Z',
      },
    );

    Future<void> pumpRow(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(body: GlobalActivityItemTile(item: blocked)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('says what was blocked, why, and its status', (tester) async {
      await pumpRow(tester);

      expect(find.text('Blade Runner 2049'), findsOneWidget);
      expect(
        find.textContaining('Blade.Runner.2049.2017.2160p.UHD.BluRay-GROUP'),
        findsOneWidget,
      );
      expect(find.text('Blocked'), findsOneWidget);
      expect(
        find.textContaining('Release was rejected: a manual import'),
        findsOneWidget,
      );
    });

    testWidgets('its overflow menu offers removing it from the blocklist', (
      tester,
    ) async {
      await pumpRow(tester);

      await tester.tap(find.byUiTooltip('Actions for Blade Runner 2049'));
      await tester.pumpAndSettle();

      expect(find.text('Remove from blocklist'), findsOneWidget);
    });
  });

  group('tone rule', () {
    Color chipInk(WidgetTester tester, String label) => tester
        .widget<Text>(
          find.descendant(of: find.byType(TagChip), matching: find.text(label)),
        )
        .style!
        .color!;

    for (final theme in [AppTheme.darkTheme(), AppTheme.lightTheme()]) {
      final scheme = theme.colorScheme;
      final name = theme.brightness.name;

      testWidgets('a queue warning is amber, not red ($name)', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: QueueItemTile(
                item: {
                  'title': 'Movie.2024.WEB-DL',
                  'status': 'downloading',
                  'trackedDownloadStatus': 'warning',
                },
                serviceType: ServiceType.movies,
              ),
            ),
          ),
        );

        // The room's own amber (the day room's is deeper than the dark
        // room's) walked over its wash on the tile.
        expect(
          chipInk(tester, 'Warning'),
          ServiceTheme.onTint(
            statusToneFill(scheme, StatusTone.warning),
            surface: scheme.surfaceContainer,
            tintAlpha: 0.12,
          ),
        );
      });

      // A release's protocol and a wanted row's date state no status, so their
      // chips wear no tone: the plain chip, like the quality beside them. They
      // used to wear the info blue.
      Future<void> pumpRow(WidgetTester tester, Widget row) =>
          tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(body: row),
            ),
          );

      Iterable<Color?> chipTones(WidgetTester tester) =>
          tester.widgetList<TagChip>(find.byType(TagChip)).map((c) => c.color);

      testWidgets('a queue row\'s protocol is a plain chip ($name)', (
        tester,
      ) async {
        await pumpRow(
          tester,
          const QueueItemTile(
            item: {'title': 'Movie.2024.WEB-DL', 'protocol': 'torrent'},
            serviceType: ServiceType.movies,
          ),
        );

        expect(chipTones(tester), [null]);
      });

      // The green scheme role (`tertiary`) is a tone too: a download client and
      // an indexer are names, not a status, and wore it.
      testWidgets('a queue row\'s download client is a plain chip ($name)', (
        tester,
      ) async {
        await pumpRow(
          tester,
          const QueueItemTile(
            item: {
              'title': 'Movie.2024.WEB-DL',
              'downloadClient': 'qBittorrent',
            },
            serviceType: ServiceType.movies,
          ),
        );

        expect(find.text('qBittorrent'), findsOneWidget);
        expect(chipTones(tester), [null]);
      });
    }
  });

  group('Queue status normalization', () {
    testWidgets('prefers trackedDownloadState over completed status', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QueueItemTile(
              item: {
                'title': 'Queued Import',
                'trackedDownloadState': 'importPending',
                'status': 'completed',
              },
              serviceType: ServiceType.movies,
            ),
          ),
        ),
      );

      expect(find.text('Waiting to import'), findsOneWidget);
      expect(find.text('Available'), findsNothing);
    });

    testWidgets('shows no inline progress when not downloading', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: QueueItemTile(
              item: {
                'title': 'Completed Item',
                'status': 'completed',
                'size': 100,
                'sizeleft': 0,
              },
              serviceType: ServiceType.movies,
            ),
          ),
        ),
      );

      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('%'), findsNothing);
    });
  });
}
