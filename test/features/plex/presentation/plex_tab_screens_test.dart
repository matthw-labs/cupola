import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/plex/data/plex_client.dart';
import 'package:cupola/features/plex/domain/models/plex_models.dart';
import 'package:cupola/features/plex/presentation/plex_provider.dart';
import 'package:cupola/features/plex/presentation/plex_tab_screens.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/presentation/stream_watching.dart';

final _configured = const SettingsModel(
  plexClientId: 'cupola-test',
).copyWithService(ServiceKey.plex, url: 'https://plex.test', apiKey: 'token');

void main() {
  testWidgets('all tabs stop before their providers when not configured', (
    tester,
  ) async {
    var reads = 0;
    final providerOverrides = <Override>[
      plexSessionsProvider.overrideWith((ref) async {
        reads++;
        return const [];
      }),
      plexDevicesProvider.overrideWith((ref) async {
        reads++;
        return const [];
      }),
      plexPlaylistsProvider.overrideWith((ref) async {
        reads++;
        return const [];
      }),
    ];

    for (final screen in const <Widget>[
      PlexActivityScreen(),
      PlexDevicesScreen(),
      PlexPlaylistsScreen(),
      PlexUsersScreen(),
      PlexTasksScreen(),
    ]) {
      await _pump(
        tester,
        screen: screen,
        settings: const SettingsModel(),
        overrides: providerOverrides,
      );
      expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }

    expect(reads, 0);
  });

  testWidgets('activities draw on deck and what was added under Now '
      'playing, the on deck rows with how far in', (tester) async {
    await _pump(
      tester,
      screen: const PlexActivityScreen(),
      overrides: [
        plexSessionsProvider.overrideWith((ref) async => const []),
        streamWatchingProvider.overrideWith(
          (ref, key) async => switch (key.shelf) {
            StreamWatchingShelf.continueWatching => const [
              StreamItem(
                id: '42',
                title: 'Severance',
                subtitle: 'S02E05',
                kind: StreamItemKind.episode,
                posterPath: null,
                year: null,
                runtimeMs: 1000,
                isPlayed: false,
                resumeOffsetMs: 300,
                unplayedChildCount: null,
              ),
            ],
            _ => const [],
          },
        ),
      ],
    );

    expect(find.text('Now playing'), findsOneWidget);
    expect(find.text('On deck'), findsOneWidget);
    expect(find.text('Severance'), findsOneWidget);
    // Plex has no Next up of its own: its on deck is both halves.
    expect(find.text('Next up'), findsNothing);
    // The pill row scrolls sideways too, so the vertical list is named.
    await tester.scrollUntilVisible(
      find.text('Recently added'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Nothing added lately'), findsOneWidget);
  });

  testWidgets('an answered empty on deck rests without a fake count', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const PlexActivityScreen(),
      overrides: [
        plexSessionsProvider.overrideWith((ref) async => const []),
        streamWatchingProvider.overrideWith((ref, key) async => const []),
      ],
    );

    expect(find.text('Nothing part-watched'), findsOneWidget);
    expect(find.textContaining('0'), findsNothing);
  });

  testWidgets('activities reuse the live-session idle state', (tester) async {
    await _pump(
      tester,
      screen: const PlexActivityScreen(),
      overrides: [
        plexSessionsProvider.overrideWith((ref) async => const []),
        streamWatchingProvider.overrideWith((ref, key) async => const []),
      ],
    );

    expect(find.text('Now playing'), findsOneWidget);
    expect(find.text('Nobody is watching right now'), findsOneWidget);
  });

  testWidgets('devices expose product, platform and capabilities', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const PlexDevicesScreen(),
      overrides: [
        plexDevicesProvider.overrideWith(
          (ref) async => const [
            PlexDevice(
              id: 7,
              name: 'Living room TV',
              clientIdentifier: 'tv-id',
              product: 'Plex for Apple TV',
              platform: 'tvOS',
              provides: ['client', 'player'],
              createdAt: null,
              lastSeenAt: null,
            ),
          ],
        ),
      ],
    );

    expect(find.text('1 device'), findsOneWidget);
    expect(
      find.semantics.byLabel(
        'Living room TV, Plex for Apple TV, tvOS, client, player, Last seen unavailable',
      ),
      findsOneWidget,
    );
  });

  testWidgets('playlists never turn an absent item count into zero', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const PlexPlaylistsScreen(),
      overrides: [
        plexPlaylistsProvider.overrideWith(
          (ref) async => const [
            PlexPlaylist(
              ratingKey: '99',
              title: 'Evening mix',
              playlistType: 'audio',
              smart: true,
              itemCount: null,
              durationMs: null,
              addedAt: null,
              updatedAt: null,
            ),
          ],
        ),
      ],
    );

    expect(find.text('1 playlist'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('0'), findsNothing);
    expect(
      tester.getSemantics(find.text('Evening mix')).label,
      'Evening mix, Smart playlist, Items unavailable, audio, Updated unavailable',
    );
  });

  testWidgets('a playlist row opens the playlist page', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const PlexPlaylistsScreen(),
        ),
        GoRoute(
          path: '${ServiceRoutes.plexPlaylistBase}/:id',
          builder: (context, state) => Text('playlist ${state.uri}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.binding.setSurfaceSize(const Size(420, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          currentSettingsProvider.overrideWith((ref) => _configured),
          plexPlaylistsProvider.overrideWith(
            (ref) async => const [
              PlexPlaylist(
                ratingKey: '900',
                title: 'Film night',
                playlistType: 'video',
                smart: false,
                itemCount: 3,
                durationMs: 2282000,
                addedAt: null,
                updatedAt: null,
              ),
            ],
          ),
        ],
        child: MaterialApp.router(
          theme: AppTheme.darkTheme(),
          themeAnimationDuration: Duration.zero,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Film night'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'playlist ${ServiceRoutes.plexPlaylistBase}/900?title=Film+night',
      ),
      findsOneWidget,
    );
  });

  testWidgets('users are the Home accounts', (tester) async {
    await _pump(
      tester,
      screen: const PlexUsersScreen(),
      overrides: [
        plexAccountsProvider.overrideWith(
          (ref) async => const [
            PlexAccount(id: '1', name: 'matt'),
            PlexAccount(id: '2', name: 'Anna'),
          ],
        ),
      ],
    );

    expect(find.text('2 accounts'), findsOneWidget);
    expect(find.text('matt'), findsOneWidget);
    expect(find.text('Anna'), findsOneWidget);
  });

  testWidgets('the captured owner draws alone, in words the codes can say', (
    tester,
  ) async {
    // The shape of the real capture after the parser dropped its 22 nameless
    // placeholders: an audio code that means nothing certain ("xn", never
    // printed raw) and a subtitle code that can be said ("it").
    await _pump(
      tester,
      screen: const PlexUsersScreen(),
      overrides: [
        plexAccountsProvider.overrideWith(
          (ref) async => const [
            PlexAccount(
              id: '1',
              name: 'Owner',
              defaultAudioLanguage: 'xn',
              defaultSubtitleLanguage: 'it',
            ),
          ],
        ),
      ],
    );

    expect(find.text('1 account'), findsOneWidget);
    expect(find.text('Owner'), findsOneWidget);
    expect(find.text('Subtitles in Italian'), findsOneWidget);
    expect(find.textContaining('xn'), findsNothing);
    expect(find.text('Unnamed account'), findsNothing);
    // An empty thumb draws the person glyph.
    expect(find.byIcon(Symbols.person_rounded), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Owner')).label,
      'Owner, Account, Subtitles in Italian',
    );
  });

  testWidgets('no users is the empty state, not a failure', (tester) async {
    await _pump(
      tester,
      screen: const PlexUsersScreen(),
      overrides: [plexAccountsProvider.overrideWith((ref) async => const [])],
    );

    expect(find.text('No accounts'), findsOneWidget);
    expect(find.byType(AppErrorState), findsNothing);
  });

  testWidgets('a 403 on /accounts is the calm administrator note, not a '
      'fault', (tester) async {
    await _pump(
      tester,
      screen: const PlexUsersScreen(),
      overrides: [
        plexAccountsProvider.overrideWith(
          (ref) => Future.error(
            const PlexException(
              'Plex refused',
              reason: ServiceFailureReason.unauthorized,
            ),
          ),
        ),
      ],
    );

    expect(find.text('Needs a Plex administrator'), findsOneWidget);
    expect(find.textContaining('list users'), findsOneWidget);
    expect(find.byType(AppErrorState), findsNothing);
  });

  testWidgets('tasks say their schedule in the spec\'s days, and an off task '
      'says off', (tester) async {
    await _pump(
      tester,
      screen: const PlexTasksScreen(),
      overrides: [
        plexButlerTasksProvider.overrideWith(
          (ref) async => const [
            PlexButlerTask(
              name: 'BackupDatabase',
              title: 'Backup database',
              description: 'Backs up the main Plex database once a week.',
              enabled: true,
              intervalDays: 7,
              scheduleRandomized: true,
            ),
            PlexButlerTask(
              name: 'GenerateChapterThumbs',
              title: 'Generate chapter thumbnails',
              description: 'Creates the chapter previews a player shows.',
              enabled: false,
              intervalDays: 3,
              scheduleRandomized: false,
            ),
          ],
        ),
      ],
    );

    expect(find.text('2 tasks\u00A0· 1 off'), findsOneWidget);
    expect(find.text('Every 7 days'), findsOneWidget);
    expect(
      find.text(
        'Backs up the main Plex database once a week.'
        '\u00A0· At a random time',
      ),
      findsOneWidget,
    );
    expect(find.text('Off'), findsOneWidget);
    // The name is the write's key, never printed; no Run now without the
    // sibling's own.
    expect(find.text('BackupDatabase'), findsNothing);
    expect(find.text('Run now'), findsNothing);
  });

  testWidgets('one task is counted as one task, and an unsaid schedule '
      'reads unknown rather than off', (tester) async {
    await _pump(
      tester,
      screen: const PlexTasksScreen(),
      overrides: [
        plexButlerTasksProvider.overrideWith(
          (ref) async => const [
            PlexButlerTask(
              name: 'RefreshLibraries',
              title: 'Refresh libraries',
              description: '',
              enabled: null,
              intervalDays: 1,
              scheduleRandomized: false,
            ),
          ],
        ),
      ],
    );

    expect(find.text('1 task'), findsOneWidget);
    expect(find.text('Every day'), findsNothing);
    expect(find.text('Off'), findsNothing);
  });

  testWidgets('Activity\'s History pill draws what was watched, a day at a '
      'time', (tester) async {
    final at = DateTime.now();
    await _pump(
      tester,
      screen: const PlexActivityScreen(),
      overrides: [
        plexSessionsProvider.overrideWith((ref) async => const []),
        streamWatchingProvider.overrideWith((ref, key) async => const []),
        plexPlaybackHistoryProvider.overrideWith(
          (ref) async => PlexHistoryPage(
            totalCount: 2,
            entries: [
              PlexHistoryEntry(
                title: 'Sintel',
                type: 'movie',
                grandparentTitle: null,
                viewedAt: at,
                accountId: 1,
              ),
              PlexHistoryEntry(
                title: 'The Second Cycle',
                type: 'episode',
                grandparentTitle: 'Cosmos Laundromat',
                viewedAt: at.subtract(const Duration(days: 1)),
                accountId: 2,
              ),
            ],
          ),
        ),
      ],
    );

    expect(find.text('Now playing'), findsOneWidget);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    expect(find.text('Sintel'), findsOneWidget);
    expect(find.text('The Second Cycle'), findsOneWidget);
    expect(find.text('Cosmos Laundromat'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Now playing'), findsNothing);
  });

  testWidgets('pulling History holds the spinner until the refetch lands', (
    tester,
  ) async {
    final gate = Completer<PlexHistoryPage>();
    var reads = 0;
    await _pump(
      tester,
      screen: const PlexActivityScreen(),
      overrides: [
        plexSessionsProvider.overrideWith((ref) async => const []),
        streamWatchingProvider.overrideWith((ref, key) async => const []),
        plexPlaybackHistoryProvider.overrideWith((ref) {
          reads++;
          if (reads == 1) {
            return Future.value(
              PlexHistoryPage(
                totalCount: 1,
                entries: [
                  PlexHistoryEntry(
                    title: 'Sintel',
                    type: 'movie',
                    grandparentTitle: null,
                    viewedAt: DateTime.now(),
                    accountId: 1,
                  ),
                ],
              ),
            );
          }
          return gate.future;
        }),
      ],
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    final shown = tester
        .widget<RefreshIndicator>(
          find.ancestor(
            of: find.text('Sintel'),
            matching: find.byType(RefreshIndicator),
          ),
        )
        .onRefresh();
    var settled = false;
    unawaited(shown.then((_) => settled = true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(reads, greaterThanOrEqualTo(2));
    expect(settled, isFalse);

    gate.complete(const PlexHistoryPage(entries: [], totalCount: 0));
    await tester.pumpAndSettle();
    expect(settled, isTrue);
  });

  testWidgets('a provider failure exposes retryable error state', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const PlexDevicesScreen(),
      overrides: [
        plexDevicesProvider.overrideWith(
          (ref) => Future.error(Exception('devices unavailable')),
        ),
      ],
    );

    expect(find.byType(AppErrorState), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('long playlist data survives accessibility text size', (
    tester,
  ) async {
    await _pump(
      tester,
      screen: const PlexPlaylistsScreen(),
      textScaleFactor: 3,
      theme: AppTheme.lightTheme(),
      overrides: [
        plexPlaylistsProvider.overrideWith(
          (ref) async => const [
            PlexPlaylist(
              ratingKey: 'long',
              title: 'A Very Long Smart Playlist Name For The Whole Household',
              playlistType: 'an unusually verbose mixed media type',
              smart: true,
              itemCount: 123456,
              durationMs: 987654321,
              addedAt: null,
              updatedAt: null,
            ),
          ],
        ),
      ],
    );

    expect(tester.takeException(), isNull);
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required Widget screen,
  SettingsModel? settings,
  List<Override> overrides = const [],
  double textScaleFactor = 1,
  ThemeData? theme,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith((ref) => settings ?? _configured),
        ...overrides,
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.darkTheme(),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScaleFactor)),
          child: child!,
        ),
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
}
