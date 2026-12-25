import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/activity/presentation/widgets/sonarr_wanted_hierarchy.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../../test_helpers/semantics_tree.dart';

void main() {
  group('SonarrWantedHierarchy', () {
    final service = SonarrService(
      ApiClient(baseUrl: 'http://localhost', apiKey: 'test'),
    );

    testWidgets('groups episodes by series title', (tester) async {
      final items = [
        {
          'series': {'title': 'Show B'},
          'seasonNumber': 1,
          'episodeNumber': 2,
          'title': 'Ep2',
        },
        {
          'series': {'title': 'Show A'},
          'seasonNumber': 1,
          'episodeNumber': 1,
          'title': 'Pilot',
        },
        {
          'series': {'title': 'Show B'},
          'seasonNumber': 1,
          'episodeNumber': 1,
          'title': 'Ep1',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(items: items, service: service),
            ),
          ),
        ),
      );

      expect(find.text('Show A'), findsOneWidget);
      expect(find.text('Show B'), findsOneWidget);
      expect(find.text('1 episode'), findsOneWidget);
      expect(find.text('2 episodes'), findsOneWidget);
    });

    testWidgets('two series of one name are two', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(
                items: [
                  for (final id in [1, 2, 2])
                    {
                      'seriesId': id,
                      'series': {'id': id, 'title': 'The Paper Orchard'},
                      'seasonNumber': 1,
                      'episodeNumber': 1,
                      'title': 'Pilot',
                    },
                ],
                service: service,
              ),
            ),
          ),
        ),
      );
      expect(find.text('The Paper Orchard'), findsNWidgets(2));
      expect(find.textContaining('1 episode'), findsOneWidget);
      expect(find.textContaining('2 episodes'), findsOneWidget);
    });

    testWidgets('renders season groups', (tester) async {
      final items = [
        {
          'series': {'title': 'Show'},
          'seasonNumber': 2,
          'episodeNumber': 1,
          'title': 'S2E1',
        },
        {
          'series': {'title': 'Show'},
          'seasonNumber': 1,
          'episodeNumber': 3,
          'title': 'S1E3',
        },
        {
          'series': {'title': 'Show'},
          'seasonNumber': 1,
          'episodeNumber': 1,
          'title': 'S1E1',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(items: items, service: service),
            ),
          ),
        ),
      );

      expect(find.text('Show'), findsOneWidget);
      expect(find.text('Season 1'), findsOneWidget);
      expect(find.text('Season 2'), findsOneWidget);
      expect(find.text('3 episodes${dotSeparator}2 seasons'), findsOneWidget);
    });

    testWidgets('handles seriesTitle fallback field', (tester) async {
      final items = [
        {
          'seriesTitle': 'Fallback Show',
          'seasonNumber': 1,
          'episodeNumber': 1,
          'title': 'Ep1',
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(items: items, service: service),
            ),
          ),
        ),
      );

      expect(find.text('Fallback Show'), findsOneWidget);
    });

    testWidgets('uses Unknown Series when no series info', (tester) async {
      final items = [
        {'seasonNumber': 1, 'episodeNumber': 1, 'title': 'Orphan Episode'},
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(items: items, service: service),
            ),
          ),
        ),
      );

      expect(find.text('Unknown series'), findsOneWidget);
    });

    testWidgets('renders no expansion tiles for empty items', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(items: [], service: service),
            ),
          ),
        ),
      );

      expect(find.byType(ExpansionTile), findsNothing);
    });

    testWidgets('cutoff episodes show episode file size in subtitle', (
      tester,
    ) async {
      final items = [
        {
          'series': {'title': 'Show'},
          'seasonNumber': 2,
          'episodeNumber': 3,
          'title': 'Big Episode',
          'airDateUtc': '2026-04-01T01:48:00Z',
          'episodeFile': {'size': 5307309140},
        },
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(
                items: items,
                service: service,
                isCutoff: true,
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('4.9\u00A0GB'), findsOneWidget);
    });
    // A season number states no status, so its badge is the measured neutral
    // pair, and the series glyph (drawn when a series has no poster) is the
    // room's secondary ink.
    testWidgets('a series is one named button whose value is its line', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(
                items: const [
                  {
                    'series': {'title': 'Show'},
                    'seasonNumber': 1,
                    'episodeNumber': 1,
                    'title': 'Ep1',
                  },
                  {
                    'series': {'title': 'Show'},
                    'seasonNumber': 2,
                    'episodeNumber': 1,
                    'title': 'Ep2',
                  },
                ],
                service: service,
              ),
            ),
          ),
        ),
      );

      final node = tester.getSemantics(find.bySemanticsLabel('Show'));
      final data = node.getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.value, '2 episodes${dotSeparator}2 seasons');
      expect(unnamedTappables(tester), isEmpty);
      handle.dispose();
    });

    testWidgets('tapping a collapsed series opens its seasons', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(
                items: const [
                  {
                    'series': {'title': 'Show A'},
                    'seasonNumber': 1,
                    'episodeNumber': 1,
                    'title': 'Ep1',
                  },
                  {
                    'series': {'title': 'Show B'},
                    'seasonNumber': 1,
                    'episodeNumber': 1,
                    'title': 'Ep2',
                  },
                ],
                service: service,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Season 1'), findsNothing);
      await tester.tap(find.text('Show B'));
      await tester.pumpAndSettle();
      expect(find.text('Season 1'), findsOneWidget);
    });

    testWidgets('the poster is read from an episode record of the series', (
      tester,
    ) async {
      final read = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SonarrWantedHierarchy(
                items: const [
                  {
                    'series': {'title': 'Show'},
                    'seasonNumber': 1,
                    'episodeNumber': 1,
                    'title': 'Ep1',
                  },
                ],
                service: service,
                posterUrlOf: (record) {
                  read.add(record);
                  return '';
                },
              ),
            ),
          ),
        ),
      );

      expect(read, hasLength(1));
      expect(read.single['title'], 'Ep1');
    });

    for (final theme in [AppTheme.darkTheme(), AppTheme.lightTheme()]) {
      final scheme = theme.colorScheme;

      testWidgets('the series glyph and the season badge are neutral '
          '(${theme.brightness.name})', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: SonarrWantedHierarchy(
                  items: const [
                    {
                      'series': {'title': 'Show'},
                      'seasonNumber': 2,
                      'episodeNumber': 1,
                      'title': 'S2E1',
                    },
                  ],
                  service: service,
                ),
              ),
            ),
          ),
        );

        expect(
          tester.widget<Icon>(find.byIcon(ServiceKey.sonarr.icon)).color,
          CupolaRoom.of(
            tester.element(find.byIcon(ServiceKey.sonarr.icon)),
          ).inkSecondary,
        );
        final badge = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
        expect(badge.backgroundColor, scheme.surfaceContainerHighest);
        expect(
          tester.widget<Text>(find.text('2')).style!.color,
          scheme.onSurfaceVariant,
        );
      });
    }
  });
}
