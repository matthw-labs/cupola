import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/data/sabnzbd_client.dart';
import 'package:cupola/features/sabnzbd/domain/models/sabnzbd_models.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_overview_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_tab_screens.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/settings_scope.dart';

final _configured = settingsWith(
  sabnzbdUrl: 'https://sab.test',
  sabnzbdApiKey: 'secret',
);

void main() {
  testWidgets('review shows only the selected job from this connection', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: SabnzbdHistoryScreen(
        jobId: 'target',
        jobInstance: _configured.instances.single.id,
      ),
      overrides: [
        sabnzbdOverviewHistoryPageProvider.overrideWith(
          (ref) async => const [
            SabnzbdHistorySlot(
              nzoId: 'target',
              name: 'Selected release',
              status: 'Failed',
              category: 'movies',
              bytes: 0,
              completed: null,
            ),
            SabnzbdHistorySlot(
              nzoId: 'another',
              name: 'Other release',
              status: 'Completed',
              category: 'movies',
              bytes: 0,
              completed: null,
            ),
          ],
        ),
      ],
    );
    expect(find.text('Selected release'), findsOneWidget);
    expect(find.text('Other release'), findsNothing);
    expect(find.text('Show all history'), findsOneWidget);
  });

  testWidgets('every tab stops before its providers when not configured', (
    tester,
  ) async {
    var historyReads = 0;
    var configReads = 0;
    var statsReads = 0;
    var feedReads = 0;
    final overrides = <Override>[
      currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
      sabnzbdHistoryProvider.overrideWith((ref) async {
        historyReads++;
        return const [];
      }),
      sabnzbdServersProvider.overrideWith((ref) async {
        configReads++;
        return const [];
      }),
      sabnzbdServerStatsProvider.overrideWith((ref) async {
        statsReads++;
        return _stats();
      }),
      sabnzbdFeedsProvider.overrideWith((ref) async {
        feedReads++;
        return const [];
      }),
    ];

    for (final screen in const <Widget>[
      SabnzbdHistoryScreen(),
      SabnzbdServersScreen(),
      SabnzbdFeedsScreen(),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: overrides,
          child: MaterialApp(home: screen),
        ),
      );
      await tester.pump();
      expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
    }

    expect(historyReads, 0);
    expect(configReads, 0);
    expect(statsReads, 0);
    expect(feedReads, 0);
  });

  testWidgets('failed history is one amber fault sentence', (tester) async {
    await _pump(
      tester,
      screen: const SabnzbdHistoryScreen(),
      overrides: [
        sabnzbdHistoryProvider.overrideWith(
          (ref) async => const [
            SabnzbdHistorySlot(
              nzoId: 'broken',
              name: 'Broken release',
              status: 'Failed',
              category: 'movies',
              bytes: 0,
              completed: null,
              failMessage: 'Missing articles',
            ),
          ],
        ),
      ],
    );

    expect(
      find.semantics.byLabel(
        'Broken release, Failed, movies, 0\u00A0B, completion time unavailable, Missing articles',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('0\u00A0B'), findsOneWidget);
    expect(find.textContaining('· —\u00A0· Missing articles'), findsOneWidget);

    final icon = tester.widget<Icon>(find.byIcon(Symbols.error_rounded));
    final colorScheme = Theme.of(
      tester.element(find.byType(SabnzbdHistoryScreen)),
    ).colorScheme;
    expect(
      icon.color,
      statusToneColor(
        colorScheme,
        StatusTone.warning,
        surface: colorScheme.surfaceContainer,
      ),
    );
  });

  testWidgets('history filters only the recent window in hand', (tester) async {
    await _pump(
      tester,
      screen: const SabnzbdHistoryScreen(),
      overrides: [
        sabnzbdHistoryProvider.overrideWith(
          (ref) async => [
            const SabnzbdHistorySlot(
              nzoId: 'ok',
              name: 'Finished release',
              status: 'Completed',
              category: 'tv',
              bytes: 1024,
              completed: null,
            ),
            const SabnzbdHistorySlot(
              nzoId: 'bad',
              name: 'Failed release',
              status: 'Failed',
              category: 'tv',
              bytes: 2048,
              completed: null,
            ),
          ],
        ),
      ],
    );

    await tester.tap(find.bySemanticsLabel('Failed'));
    await tester.pump();

    expect(find.text('Failed release'), findsOneWidget);
    expect(find.text('Finished release'), findsNothing);
    expect(find.textContaining('Showing'), findsNothing);
  });

  testWidgets('a full page of history says it is the latest, not the whole', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const SabnzbdHistoryScreen(),
      overrides: [
        sabnzbdHistoryProvider.overrideWith(
          (ref) async => [
            for (var i = 0; i < sabnzbdHistoryTabLimit; i++)
              SabnzbdHistorySlot(
                nzoId: 'job$i',
                name: 'Release $i',
                status: 'Completed',
                category: 'tv',
                bytes: 1024,
                completed: null,
              ),
          ],
        ),
      ],
    );

    await tester.scrollUntilVisible(
      find.textContaining('SABnzbd keeps the rest'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(
      find.text(
        'The latest $sabnzbdHistoryTabLimit jobs. SABnzbd keeps the rest.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('servers keep configuration when volume stats fail', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const SabnzbdServersScreen(),
      overrides: [
        sabnzbdServersProvider.overrideWith(
          (ref) async => const [
            SabnzbdServerConfig(
              name: 'Primary',
              host: 'news.example.test',
              port: 563,
              connections: 20,
              enabled: true,
              ssl: true,
              optional: false,
              priority: 0,
            ),
          ],
        ),
        sabnzbdServerStatsProvider.overrideWith(
          (ref) => Future.error(Exception('stats unavailable')),
        ),
      ],
    );

    expect(find.text('Primary'), findsOneWidget);
    expect(find.text('Enabled'), findsOneWidget);
    expect(
      find.text(
        'The request to SABnzbd did not complete, so the transfer volume is '
        'not shown.',
      ),
      findsOneWidget,
    );
    expect(find.byType(AppErrorState), findsNothing);
    expect(find.text('0\u00A0B'), findsNothing);
  });

  testWidgets('reported zero volume remains zero rather than unavailable', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const SabnzbdServersScreen(),
      overrides: [
        sabnzbdServersProvider.overrideWith((ref) async => const []),
        sabnzbdServerStatsProvider.overrideWith((ref) async => _stats()),
      ],
    );

    expect(find.text('0\u00A0B'), findsNWidgets(4));
    expect(
      find.textContaining('the transfer volume is not shown'),
      findsNothing,
    );
  });

  testWidgets('both server calls failing produce one page error', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const SabnzbdServersScreen(),
      overrides: [
        sabnzbdServersProvider.overrideWith(
          (ref) => Future.error(Exception('config unavailable')),
        ),
        sabnzbdServerStatsProvider.overrideWith(
          (ref) => Future.error(Exception('stats unavailable')),
        ),
      ],
    );

    expect(find.byType(AppErrorState), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('a feed row shows the host only, its category and a filter '
      'count, and nothing the filters mean', (tester) async {
    await _pump(
      tester,
      screen: const SabnzbdFeedsScreen(),
      overrides: [
        sabnzbdFeedsProvider.overrideWith(
          (ref) async => const [
            SabnzbdFeed(
              name: 'zzprobe',
              urls: ['http://127.0.0.1:9/rss.xml?apikey=must-not-show'],
              category: 'tv',
              enabled: true,
              filterCount: 1,
            ),
          ],
        ),
      ],
    );

    expect(find.text('zzprobe'), findsOneWidget);
    expect(
      find.textContaining('127.0.0.1\u00A0· tv\u00A0· 1 filter'),
      findsOneWidget,
    );
    // Host only: no path, no query, nothing that rode along in the address.
    expect(find.textContaining('rss.xml'), findsNothing);
    expect(find.textContaining('must-not-show'), findsNothing);
    expect(
      find.semantics.byLabel('zzprobe, Enabled, 127.0.0.1, tv, 1 filter'),
      findsOneWidget,
    );
    expect(find.byType(Switch), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
  });

  testWidgets('turning a feed off names the feed, and Read now reads them', (
    tester,
  ) async {
    final client = _FeedsClient();
    await _pump(
      tester,
      screen: const SabnzbdFeedsScreen(),
      overrides: [
        sabnzbdClientProvider.overrideWithValue(client),
        sabnzbdFeedsProvider.overrideWith(
          (ref) async => const [
            SabnzbdFeed(
              name: 'zzprobe',
              urls: ['http://127.0.0.1:9/rss.xml'],
              category: 'tv',
              enabled: true,
              filterCount: 0,
            ),
          ],
        ),
      ],
    );

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(client.enabled, [(name: 'zzprobe', value: false)]);
    expect(find.text('Feed disabled'), findsOneWidget);

    await tester.tap(find.text('Read now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(client.readNowCalls, 1);
  });
}

class _FeedsClient implements SabnzbdClient {
  final enabled = <({String name, bool value})>[];
  var readNowCalls = 0;

  @override
  Future<void> setFeedEnabled(String name, bool value) async {
    enabled.add((name: name, value: value));
  }

  @override
  Future<void> readRssNow() async {
    readNowCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SabnzbdServerStats _stats() =>
    const SabnzbdServerStats(total: 0, month: 0, week: 0, day: 0, servers: []);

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
