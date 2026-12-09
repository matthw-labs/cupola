import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/nzbget/domain/models/nzbget_models.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_tab_screens.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/settings_scope.dart';

final _configured = settingsWith(
  nzbgetUrl: 'https://nzbget.test',
  nzbgetUsername: 'nzbget',
  nzbgetPassword: 'secret',
);

void main() {
  testWidgets('review shows only the selected job from this connection', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: NzbgetHistoryScreen(
        jobId: '7',
        jobInstance: _configured.instances.single.id,
      ),
      overrides: [
        nzbgetHistoryProvider.overrideWith(
          (ref) async => const [
            NzbgetHistoryItem(
              id: 7,
              name: 'Selected release',
              status: 'FAILURE/UNPACK',
              category: 'movies',
            ),
            NzbgetHistoryItem(
              id: 8,
              name: 'Other release',
              status: 'SUCCESS/ALL',
              category: 'movies',
            ),
          ],
        ),
      ],
    );
    expect(find.text('Selected release'), findsOneWidget);
    expect(find.text('Other release'), findsNothing);
    expect(find.text('Show all history'), findsOneWidget);
  });

  testWidgets('all tab screens stop before providers when not configured', (
    tester,
  ) async {
    for (final screen in const <Widget>[
      NzbgetHistoryScreen(),
      NzbgetServersScreen(),
      NzbgetFeedsScreen(),
      NzbgetMessagesScreen(),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentSettingsProvider.overrideWith(
              (ref) => const SettingsModel(),
            ),
          ],
          child: MaterialApp(home: screen),
        ),
      );
      expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
    }
  });

  testWidgets('history preserves a failed download as an amber fault', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const NzbgetHistoryScreen(),
      overrides: [
        nzbgetHistoryProvider.overrideWith(
          (ref) async => const [
            NzbgetHistoryItem(
              id: 7,
              name: 'Broken release',
              status: 'FAILURE/UNPACK',
              category: 'movies',
            ),
          ],
        ),
      ],
    );

    expect(
      find.semantics.byLabel('Broken release, FAILURE/UNPACK, movies, —'),
      findsOneWidget,
    );
  });

  group('the history filter', () {
    const items = [
      NzbgetHistoryItem(
        id: 1,
        name: 'Good',
        status: 'SUCCESS/ALL',
        category: 'movies',
      ),
      NzbgetHistoryItem(
        id: 2,
        name: 'Broken',
        status: 'FAILURE/UNPACK',
        category: 'movies',
      ),
      NzbgetHistoryItem(
        id: 3,
        name: 'Damaged',
        status: 'WARNING/HEALTH',
        category: 'movies',
      ),
      NzbgetHistoryItem(
        id: 4,
        name: 'Thrown away',
        status: 'DELETED/DUPE',
        category: 'movies',
      ),
    ];

    test('Failed is the two fault arms; Completed is everything else', () {
      expect(nzbgetHistoryFiltered(items, NzbgetHistoryFilter.all).length, 4);
      expect(
        nzbgetHistoryFiltered(
          items,
          NzbgetHistoryFilter.failed,
        ).map((item) => item.name),
        ['Broken', 'Damaged'],
      );
      // A dupe rule doing what it was told is not a failure: it reads as
      // completed, exactly as SABnzbd's own filter reads its rows.
      expect(
        nzbgetHistoryFiltered(
          items,
          NzbgetHistoryFilter.completed,
        ).map((item) => item.name),
        ['Good', 'Thrown away'],
      );
    });

    testWidgets('the pills narrow the list and say why it is empty', (
      tester,
    ) async {
      await _pump(
        tester,
        screen: const NzbgetHistoryScreen(),
        overrides: [nzbgetHistoryProvider.overrideWith((ref) async => items)],
      );

      expect(find.text('Good'), findsWidgets);
      expect(find.text('Broken'), findsWidgets);

      await tester.tap(find.widgetWithText(SelectionPill, 'Failed'));
      await tester.pumpAndSettle();
      expect(find.text('Broken'), findsWidgets);
      expect(find.text('Good'), findsNothing);

      await tester.tap(find.widgetWithText(SelectionPill, 'Completed'));
      await tester.pumpAndSettle();
      expect(find.text('Good'), findsWidgets);
      expect(find.text('Broken'), findsNothing);
    });

    testWidgets('a filter that matches nothing says so in its own words', (
      tester,
    ) async {
      await _pump(
        tester,
        screen: const NzbgetHistoryScreen(),
        overrides: [
          nzbgetHistoryProvider.overrideWith(
            (ref) async => const [
              NzbgetHistoryItem(
                id: 1,
                name: 'Good',
                status: 'SUCCESS/ALL',
                category: 'movies',
              ),
            ],
          ),
        ],
      );

      await tester.tap(find.widgetWithText(SelectionPill, 'Failed'));
      await tester.pumpAndSettle();
      expect(find.text('No failed downloads'), findsOneWidget);
      expect(find.text('Nothing has failed.'), findsOneWidget);
    });
  });

  testWidgets('feeds render configured records without inventing feed items', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const NzbgetFeedsScreen(),
      overrides: [
        nzbgetFeedsProvider.overrideWith(
          (ref) async => const [
            NzbgetFeed(
              index: 1,
              name: 'Linux',
              url: 'https://example.test/rss',
              intervalMinutes: 15,
              category: '',
              priority: 0,
              backlog: false,
              pauseNzb: true,
            ),
          ],
        ),
      ],
    );

    expect(
      find.semantics.byLabel(
        'Linux, Every 15\u00A0min, No category, added stopped',
      ),
      findsOneWidget,
    );
  });

  testWidgets('messages expose faults and preserve unavailable timestamps', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const NzbgetMessagesScreen(),
      overrides: [
        nzbgetMessagesProvider.overrideWith(
          (ref) async => const [
            NzbgetMessage(
              id: 9,
              kind: 'WARNING',
              time: null,
              text: 'Article missing',
            ),
          ],
        ),
      ],
    );

    expect(
      find.semantics.byLabel('WARNING, Article missing, —'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a cold endpoint failure renders Retry instead of an empty list',
    (tester) async {
      await _pump(
        tester,
        screen: const NzbgetMessagesScreen(),
        overrides: [
          nzbgetMessagesProvider.overrideWith(
            (ref) => Future.error(Exception('offline')),
          ),
        ],
      );

      expect(find.byType(AppErrorState), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    },
  );

  group('Servers', () {
    testWidgets('lists what the config says about each news server', (
      tester,
    ) async {
      await _pump(
        tester,
        screen: const NzbgetServersScreen(),
        overrides: [
          nzbgetServersProvider.overrideWith(
            (ref) async => const [
              NzbgetServer(
                index: 1,
                host: 'news.example.net',
                port: 563,
                encryption: 'tls',
                connections: 10,
                joinGroup: false,
              ),
              NzbgetServer(
                index: 2,
                host: 'backup.example.net',
                port: 119,
                encryption: 'no',
                connections: 2,
                joinGroup: true,
              ),
            ],
          ),
        ],
      );

      expect(find.text('Configured servers'), findsOneWidget);
      expect(find.text('news.example.net:563'), findsOneWidget);
      expect(find.text('backup.example.net:119'), findsOneWidget);
      expect(find.text('TLS\u00A0· 10 connections'), findsOneWidget);
      expect(
        find.text('Plain connection\u00A0· 2 connections\u00A0· joins a group'),
        findsOneWidget,
      );
      // One sentence per row, and no credential in it.
      expect(
        find.semantics.byLabel(
          'Server 1, news.example.net:563, TLS, 10 connections',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('password'), findsNothing);
    });

    testWidgets('a server that reported no connections is not called zero', (
      tester,
    ) async {
      await _pump(
        tester,
        screen: const NzbgetServersScreen(),
        overrides: [
          nzbgetServersProvider.overrideWith(
            (ref) async => const [
              NzbgetServer(
                index: 1,
                host: 'news.example.net',
                port: 0,
                encryption: '',
                connections: 0,
                joinGroup: false,
              ),
            ],
          ),
        ],
      );

      expect(find.text('news.example.net'), findsOneWidget);
      expect(find.text('Encryption not reported'), findsOneWidget);
      expect(find.textContaining('connections'), findsNothing);
    });

    testWidgets('a config that failed says so and offers Retry', (
      tester,
    ) async {
      await _pump(
        tester,
        screen: const NzbgetServersScreen(),
        overrides: [
          nzbgetServersProvider.overrideWith(
            (ref) => Future.error(Exception('offline')),
          ),
        ],
      );

      expect(find.byType(InlineErrorRetry), findsOneWidget);
      expect(
        find.textContaining('its news servers are not shown'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a config with no server says so in words', (tester) async {
      await _pump(
        tester,
        screen: const NzbgetServersScreen(),
        overrides: [
          nzbgetServersProvider.overrideWith(
            (ref) async => const <NzbgetServer>[],
          ),
        ],
      );

      expect(find.text('No configured servers'), findsOneWidget);
    });
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required Widget screen,
  required List<Override> overrides,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith((ref) => _configured),
        ...overrides,
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}
