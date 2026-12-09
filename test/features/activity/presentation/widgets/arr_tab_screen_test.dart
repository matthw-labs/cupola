import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/selection_pills.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/arr_tab_screen.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_item_tiles.dart';
import 'package:cupola/features/activity/presentation/widgets/service_history_row.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/services/domain/wanted_view.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../../test_helpers/settings_scope.dart';
import '../../../../test_helpers/tooltip_finders.dart';

void main() {
  group('the Queue and History tabs', () {
    testWidgets('Queue lists what the arr is downloading', (tester) async {
      final service = _FakeRadarrActivityService(
        queueItems: const [
          {'title': 'Queued.Movie', 'status': 'queued'},
        ],
      );

      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.queue,
        ),
      );

      expect(find.text('Queued.Movie'), findsOneWidget);
      expect(service.queueCalls, 1);
      expect(service.historyCalls, 0);
    });

    testWidgets('History lists what it grabbed, and says so', (tester) async {
      final service = _FakeRadarrActivityService(
        historyItems: const [
          {'sourceTitle': 'Grabbed.Release', 'eventType': 'grabbed'},
        ],
      );

      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.history,
        ),
      );

      expect(find.text('Grabbed.Release'), findsOneWidget);
      expect(find.text('Grabbed'), findsOneWidget);
      expect(service.historyCalls, 1);
      expect(service.queueCalls, 0);
    });
  });

  group('the Queue is read again while it is on screen', () {
    testWidgets('a re-read every fifteen seconds, and no other tab', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService(
        queueItems: const [
          {'title': 'Queued.Movie', 'status': 'downloading'},
        ],
      );
      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.queue,
        ),
      );
      expect(service.queueCalls, 1);

      await tester.pump(arrQueueInterval);
      expect(service.queueCalls, 2);
      await tester.pump(arrQueueInterval);
      expect(service.queueCalls, 3);
      // The rows stay while the read is out: the tick does not blank them.
      expect(find.text('Queued.Movie'), findsOneWidget);
    });

    testWidgets('a tick that fails keeps the rows on screen and raises no '
        'error page', (tester) async {
      final service = _FakeRadarrActivityService(
        queueItems: const [
          {'title': 'Queued.Movie', 'status': 'downloading'},
        ],
      );
      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.queue,
        ),
      );

      service.queueFailure = Exception('connection refused');
      await tester.pump(arrQueueInterval);
      await tester.pumpAndSettle();

      expect(service.queueCalls, 2);
      expect(find.text('Queued.Movie'), findsOneWidget);
      expect(find.byType(AppErrorState), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('History is read once, on open and on pull, not on a tick', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService(
        historyItems: const [
          {'sourceTitle': 'Grabbed.Release', 'eventType': 'grabbed'},
        ],
      );
      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.history,
        ),
      );

      await tester.pump(arrQueueInterval);
      expect(service.historyCalls, 1);
    });

    testWidgets('a pull whose read fails does not raise, and the page says '
        'so', (tester) async {
      final service = _FakeRadarrActivityService(
        queueItems: const [
          {'title': 'Queued.Movie', 'status': 'downloading'},
        ],
      );
      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.queue,
        ),
      );

      service.queueFailure = Exception('connection refused');
      await tester.drag(find.byType(ListView).first, const Offset(0, 300));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(AppErrorState), findsOneWidget);
    });
  });

  group('a long History', () {
    testWidgets('draws its first page while the rest is read, then all of it', (
      tester,
    ) async {
      final rest = Completer<void>();
      final service = _FakeRadarrActivityService(
        historyItems: const [
          {'sourceTitle': 'Newest.Release', 'eventType': 'grabbed'},
          {'sourceTitle': 'Oldest.Release', 'eventType': 'grabbed'},
        ],
        historyFirstPage: const [
          {'sourceTitle': 'Newest.Release', 'eventType': 'grabbed'},
        ],
        historyHeld: rest,
      );

      await tester.pumpWidget(
        _host(
          service,
          const ArrTabScreen(
            serviceType: ServiceType.movies,
            mode: ArrTabMode.history,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // The first page is a list on screen, with the loading rows under it.
      expect(find.text('Newest.Release'), findsOneWidget);
      expect(find.text('Oldest.Release'), findsNothing);
      expect(find.byType(ShimmerList), findsOneWidget);

      rest.complete();
      await tester.pumpAndSettle();

      expect(find.text('Newest.Release'), findsOneWidget);
      expect(find.text('Oldest.Release'), findsOneWidget);
      expect(find.byType(ShimmerList), findsNothing);
    });

    testWidgets('a page that fails keeps the rows and says the rest did not '
        'arrive', (tester) async {
      final rest = Completer<void>();
      final service = _FakeRadarrActivityService(
        historyFirstPage: const [
          {'sourceTitle': 'Newest.Release', 'eventType': 'grabbed'},
        ],
        historyHeld: rest,
        historyFailure: Exception('connection reset'),
      );

      await tester.pumpWidget(
        _host(
          service,
          const ArrTabScreen(
            serviceType: ServiceType.movies,
            mode: ArrTabMode.history,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Newest.Release'), findsOneWidget);
      expect(find.byType(ShimmerList), findsOneWidget);

      rest.complete();
      await tester.pumpAndSettle();

      // What was being read stays; the loading rows give way to the notice.
      expect(find.text('Newest.Release'), findsOneWidget);
      expect(find.byType(ShimmerList), findsNothing);
      expect(find.byType(InlineErrorRetry), findsOneWidget);
      expect(
        find.textContaining('the rest of the history did not arrive'),
        findsOneWidget,
      );

      // Its Retry reads the history again, from the first page.
      final calls = service.historyCalls;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(service.historyCalls, calls + 1);
    });

    testWidgets('with no first page yet it is the skeleton, as before', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService(
        historyHeld: Completer<void>(),
      );

      await tester.pumpWidget(
        _host(
          service,
          const ArrTabScreen(
            serviceType: ServiceType.movies,
            mode: ArrTabMode.history,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(ShimmerList), findsOneWidget);
    });
  });

  group('the Wanted tab', () {
    testWidgets('shows missing items and cutoff movie quality profile names', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService(
        missingItems: const [
          {'title': 'Missing Movie'},
        ],
        cutoffItems: const [
          {
            'id': 42,
            'title': 'Cutoff Movie',
            'status': 'released',
            'qualityProfileId': 7,
            'sizeOnDisk': 8003897815,
          },
        ],
        qualityProfileResponses: const [
          [
            {'id': 7, 'name': 'HD-1080p'},
          ],
        ],
      );

      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.wanted,
        ),
      );

      expect(find.text('Missing Movie'), findsOneWidget);
      expect(service.missingCalls, 1);

      await tester.tap(find.text('Cutoff unmet'));
      await tester.pumpAndSettle();

      expect(find.text('Cutoff Movie'), findsOneWidget);
      expect(find.textContaining('below\u00A0HD-1080p'), findsOneWidget);
      expect(service.cutoffCalls, 1);
      expect(service.qualityProfileCalls, 1);
    });

    testWidgets('switching segments clears cached movie quality profiles', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService(
        missingItems: const [
          {'title': 'Missing Movie'},
        ],
        cutoffItems: const [
          {
            'id': 42,
            'title': 'Cutoff Movie',
            'status': 'released',
            'qualityProfileId': 7,
            'sizeOnDisk': 8003897815,
          },
        ],
        qualityProfileResponses: const [
          [
            {'id': 7, 'name': 'HD-1080p'},
          ],
          [
            {'id': 7, 'name': 'Ultra HD'},
          ],
        ],
      );

      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.wanted,
        ),
      );

      await tester.tap(find.text('Cutoff unmet'));
      await tester.pumpAndSettle();

      expect(find.textContaining('below\u00A0HD-1080p'), findsOneWidget);
      expect(service.cutoffCalls, 1);
      expect(service.qualityProfileCalls, 1);

      await tester.tap(find.text('Missing'));
      await tester.pumpAndSettle();

      expect(find.text('Missing Movie'), findsOneWidget);
      expect(service.missingCalls, 2);

      await tester.tap(find.text('Cutoff unmet'));
      await tester.pumpAndSettle();

      expect(find.textContaining('below\u00A0Ultra HD'), findsOneWidget);
      expect(find.textContaining('below\u00A0HD-1080p'), findsNothing);
      expect(service.cutoffCalls, 2);
      expect(service.qualityProfileCalls, 2);
    });

    testWidgets('switches wanted segments for series hierarchy', (
      tester,
    ) async {
      final service = _FakeSonarrActivityService(
        missingItems: const [
          {
            'id': 1,
            'title': 'Pilot',
            'series': {'title': 'Missing Show'},
            'seasonNumber': 1,
            'episodeNumber': 1,
          },
        ],
        cutoffItems: const [
          {
            'id': 2,
            'title': 'Finale',
            'series': {'title': 'Cutoff Show'},
            'seasonNumber': 1,
            'episodeNumber': 2,
            'episodeFile': {'size': 5307309140},
          },
        ],
      );

      await _pumpWithSonarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.series,
          mode: ArrTabMode.wanted,
        ),
      );

      expect(find.text('Missing Show'), findsOneWidget);
      expect(service.missingCalls, 1);

      await tester.tap(find.text('Cutoff unmet'));
      await tester.pumpAndSettle();

      expect(find.text('Cutoff Show'), findsOneWidget);
      expect(service.cutoffCalls, 1);
    });
  });

  group('the Wanted tab opens on the view its door names', () {
    WantedSegment selectedOf(WidgetTester tester) => tester
        .widget<SelectionPills<WantedSegment>>(
          find.byType(SelectionPills<WantedSegment>),
        )
        .selected;

    testWidgets('Radarr: view=cutoff draws the cutoff list, selected', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService();
      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.wanted,
          view: WantedView.cutoff,
        ),
      );

      expect(selectedOf(tester), WantedSegment.cutoffUnmet);
      expect(service.cutoffCalls, 1);
      expect(service.missingCalls, 0);
    });

    testWidgets('Sonarr: view=cutoff draws the cutoff list, selected', (
      tester,
    ) async {
      final service = _FakeSonarrActivityService();
      await _pumpWithSonarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.series,
          mode: ArrTabMode.wanted,
          view: WantedView.cutoff,
        ),
      );

      expect(selectedOf(tester), WantedSegment.cutoffUnmet);
      expect(service.cutoffCalls, 1);
      expect(service.missingCalls, 0);
    });

    testWidgets('view=missing draws the missing list, selected', (
      tester,
    ) async {
      final service = _FakeSonarrActivityService();
      await _pumpWithSonarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.series,
          mode: ArrTabMode.wanted,
          view: WantedView.missing,
        ),
      );

      expect(selectedOf(tester), WantedSegment.missing);
      expect(service.missingCalls, 1);
      expect(service.cutoffCalls, 0);
    });

    testWidgets('the same door again after a change of list still moves it', (
      tester,
    ) async {
      // The cutoff row, then the Missing pill, then the cutoff row again: the
      // pill writes its list into the location, so the second door goes to a
      // location the tab does not hold yet and the tab follows it.
      final service = _FakeSonarrActivityService();
      final router = GoRouter(
        initialLocation: '/wanted?view=cutoff',
        routes: [
          GoRoute(
            path: '/wanted',
            builder: (context, state) => Scaffold(
              body: ArrTabScreen(
                serviceType: ServiceType.series,
                mode: ArrTabMode.wanted,
                view: WantedView.fromQuery(state.uri.queryParameters['view']),
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentSettingsProvider.overrideWith(
              (ref) => settingsWithServices([ServiceKey.sonarr]),
            ),
            sonarrServiceProvider.overrideWith((ref) => service),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(selectedOf(tester), WantedSegment.cutoffUnmet);

      await tester.tap(find.text('Missing'));
      await tester.pumpAndSettle();
      expect(selectedOf(tester), WantedSegment.missing);
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        '/wanted?view=missing',
      );
      // Moved once, read once: the rebuild the location causes reads nothing.
      expect(service.missingCalls, 1);

      router.go('/wanted?view=cutoff');
      await tester.pumpAndSettle();
      expect(selectedOf(tester), WantedSegment.cutoffUnmet);
      expect(service.cutoffCalls, 2);
    });

    testWidgets('with no view the first list, Missing, is the one drawn', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService();
      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.wanted,
        ),
      );

      expect(selectedOf(tester), WantedSegment.missing);
      expect(service.missingCalls, 1);
      expect(service.cutoffCalls, 0);
    });
  });

  group('the record lists of a service', () {
    testWidgets('History groups a download and heads its days', (tester) async {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));
      final service = _FakeLidarrActivityService(
        historyItems: [
          for (var track = 1; track <= 12; track++)
            {
              'albumId': 3,
              'artistId': 9,
              'downloadId': 'dl-album',
              'eventType': 'trackFileImported',
              'date': now
                  .subtract(Duration(minutes: track))
                  .toUtc()
                  .toIso8601String(),
              'sourceTitle': 'Track.$track',
              'album': {'id': 3, 'title': 'Night Album'},
              'artist': {'id': 9, 'artistName': 'Some Artist'},
            },
          {
            'albumId': 4,
            'artistId': 9,
            'downloadId': 'dl-old',
            'eventType': 'trackFileImported',
            'date': yesterday.toUtc().toIso8601String(),
            'sourceTitle': 'Old.Track',
            'album': {'id': 4, 'title': 'Old Album'},
            'artist': {'id': 9, 'artistName': 'Some Artist'},
          },
        ],
      );

      await _pumpWithLidarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.music,
          mode: ArrTabMode.history,
        ),
      );

      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Yesterday'), findsOneWidget);
      // Twelve track records of one download are one row, with its count.
      expect(find.byType(ServiceHistoryRow), findsNWidgets(2));
      expect(find.textContaining('12 tracks'), findsOneWidget);
    });

    testWidgets('a long History builds only the rows on screen', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService(
        historyItems: [
          for (var i = 0; i < 3000; i++)
            {'sourceTitle': 'Release.$i', 'eventType': 'grabbed'},
        ],
      );

      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.history,
        ),
      );

      expect(find.byType(ServiceHistoryRow).evaluate().length, lessThan(40));
    });

    testWidgets('Missing shows Out now above Not out yet, each with its rows', (
      tester,
    ) async {
      final service = _FakeRadarrActivityService(
        missingItems: const [
          {
            'id': 1,
            'title': 'Out Movie',
            'isAvailable': true,
            'digitalRelease': '2020-01-01T00:00:00Z',
          },
          {
            'id': 2,
            'title': 'Soon Movie',
            'isAvailable': false,
            'digitalRelease': '2999-01-01T00:00:00Z',
          },
        ],
      );

      await _pumpWithRadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.wanted,
        ),
      );

      final outHeading = tester.getTopLeft(find.text('Out now')).dy;
      final outRow = tester.getTopLeft(find.text('Out Movie')).dy;
      final notOutHeading = tester.getTopLeft(find.text('Not out yet')).dy;
      final notOutRow = tester.getTopLeft(find.text('Soon Movie')).dy;
      expect(outHeading, lessThan(outRow));
      expect(outRow, lessThan(notOutHeading));
      expect(notOutHeading, lessThan(notOutRow));
    });

    testWidgets('Lidarr cutoff unmet is one slab with no heading', (
      tester,
    ) async {
      final service = _FakeLidarrActivityService(
        cutoffItems: const [
          {
            'id': 5,
            'title': 'Short Album',
            'releaseDate': '2020-01-01T00:00:00Z',
            'artistId': 9,
            'artist': {'id': 9, 'artistName': 'Some Artist'},
          },
        ],
      );

      await _pumpWithLidarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.music,
          mode: ArrTabMode.wanted,
        ),
      );
      await tester.tap(find.text('Cutoff unmet'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Short Album'), findsOneWidget);
      expect(find.text('Out now'), findsNothing);
      expect(find.text('Not out yet'), findsNothing);
    });

    testWidgets('the queue empty state reads its words', (tester) async {
      await _pumpWithRadarrService(
        tester,
        service: _FakeRadarrActivityService(),
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.queue,
        ),
      );
      expect(find.text('Nothing in the queue'), findsOneWidget);
      expect(
        find.text('What Radarr is downloading shows up here.'),
        findsOneWidget,
      );
    });

    testWidgets('the history empty state reads its words', (tester) async {
      await _pumpWithRadarrService(
        tester,
        service: _FakeRadarrActivityService(),
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.history,
        ),
      );
      expect(find.text('No history yet'), findsOneWidget);
      expect(
        find.text('What Radarr grabs, imports and removes is kept here.'),
        findsOneWidget,
      );
    });

    testWidgets('the missing and cutoff empty states read their words', (
      tester,
    ) async {
      await _pumpWithRadarrService(
        tester,
        service: _FakeRadarrActivityService(),
        child: const ArrTabScreen(
          serviceType: ServiceType.movies,
          mode: ArrTabMode.wanted,
        ),
      );
      expect(find.text('Nothing missing'), findsOneWidget);
      expect(
        find.text('Every monitored movie that is out is in the library.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Cutoff unmet'));
      await tester.pumpAndSettle();
      expect(find.text('Everything meets its cutoff'), findsOneWidget);
      expect(
        find.text('No movie is waiting for a better copy.'),
        findsOneWidget,
      );
    });
  });

  group('Readarr, the fourth arr', () {
    testWidgets('Queue lists a book with its author, as a row that opens', (
      tester,
    ) async {
      final service = _FakeReadarrActivityService(
        queueItems: const [
          {
            'id': 7,
            'title': 'Orbital.2023.RETAIL.EPUB-XYZ',
            'status': 'downloading',
            'size': 314572800,
            'sizeleft': 157286400,
            'book': {'id': 11, 'title': 'Orbital'},
            'author': {'id': 3, 'authorName': 'Samantha Harvey'},
          },
        ],
      );

      await _pumpWithReadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.books,
          mode: ArrTabMode.queue,
        ),
      );

      expect(find.text('Orbital'), findsOneWidget);
      expect(find.textContaining('Samantha Harvey'), findsOneWidget);
      // The shared queue row, not a Readarr-only tile: it is what opens the
      // download.
      expect(find.byType(QueueItemTile), findsOneWidget);
      expect(service.queueCalls, 1);
    });

    testWidgets(
      'History folds books under their day and names whose they are',
      (tester) async {
        final now = DateTime.now();
        final service = _FakeReadarrActivityService(
          historyItems: [
            for (final (index, id) in const [(0, 11), (1, 12)])
              {
                'id': index + 1,
                'bookId': id,
                'authorId': 3,
                'downloadId': 'dl-books',
                'eventType': 'bookFileImported',
                'date': now
                    .subtract(Duration(minutes: index))
                    .toUtc()
                    .toIso8601String(),
                'sourceTitle': 'Book.$id',
                'book': {'id': id, 'title': id == 11 ? 'Orbital' : 'The Fold'},
                'author': {'id': 3, 'authorName': 'Samantha Harvey'},
              },
          ],
        );

        await _pumpWithReadarrService(
          tester,
          service: service,
          child: const ArrTabScreen(
            serviceType: ServiceType.books,
            mode: ArrTabMode.history,
          ),
        );

        expect(find.text('Today'), findsOneWidget);
        // One download, one event: one row, counted in books.
        expect(find.byType(ServiceHistoryRow), findsOneWidget);
        expect(find.textContaining('Orbital'), findsOneWidget);
        expect(find.textContaining('Samantha Harvey'), findsOneWidget);
        expect(find.textContaining('2 books'), findsOneWidget);
      },
    );

    testWidgets('Wanted offers the automatic search alone, and it asks for '
        'the book', (tester) async {
      final service = _FakeReadarrActivityService(
        missingItems: const [
          {
            'id': 11,
            'authorId': 3,
            'title': 'Orbital',
            'author': {'id': 3, 'authorName': 'Samantha Harvey'},
            'releaseDate': '2020-01-01',
          },
        ],
      );

      await _pumpWithReadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.books,
          mode: ArrTabMode.wanted,
        ),
      );

      expect(find.text('Missing'), findsOneWidget);
      expect(find.text('Cutoff unmet'), findsOneWidget);
      expect(find.text('Orbital'), findsOneWidget);
      expect(find.text('Samantha Harvey'), findsOneWidget);
      // One mechanism is a button, not a menu of one: Readarr has no
      // interactive release search to offer beside it.
      expect(find.byUiTooltip('Automatic search'), findsOneWidget);
      expect(find.byUiTooltip('Choose a release'), findsNothing);

      await tester.tap(find.byUiTooltip('Automatic search'));
      await tester.pumpAndSettle();

      expect(service.searched, [11]);
      expect(find.text('Readarr is searching for this book'), findsOneWidget);
    });

    testWidgets('the location can open Wanted on Cutoff unmet', (tester) async {
      final service = _FakeReadarrActivityService(
        cutoffItems: const [
          {
            'id': 12,
            'authorId': 3,
            'title': 'The Western Wind',
            'author': {'id': 3, 'authorName': 'Samantha Harvey'},
            'quality': {
              'quality': {'name': 'epub'},
            },
          },
        ],
      );

      await _pumpWithReadarrService(
        tester,
        service: service,
        child: const ArrTabScreen(
          serviceType: ServiceType.books,
          mode: ArrTabMode.wanted,
          view: WantedView.cutoff,
        ),
      );

      expect(service.cutoffCalls, 1);
      expect(service.missingCalls, 0);
      expect(find.text('The Western Wind'), findsOneWidget);
      expect(find.textContaining('epub'), findsOneWidget);
    });

    testWidgets('its empty states read the shared words', (tester) async {
      await _pumpWithReadarrService(
        tester,
        service: _FakeReadarrActivityService(),
        child: const ArrTabScreen(
          serviceType: ServiceType.books,
          mode: ArrTabMode.queue,
        ),
      );
      expect(find.text('Nothing in the queue'), findsOneWidget);
      expect(
        find.text('What Readarr is downloading shows up here.'),
        findsOneWidget,
      );
    });
  });
}

Future<void> _pumpWithRadarrService(
  WidgetTester tester, {
  required _FakeRadarrActivityService service,
  required Widget child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The tabs ask whether there is a Radarr before they read one.
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices([ServiceKey.radarr]),
        ),
        radarrServiceProvider.overrideWith((ref) => service),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpWithSonarrService(
  WidgetTester tester, {
  required _FakeSonarrActivityService service,
  required Widget child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The tab asks whether there is a Sonarr before it reads one.
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices([ServiceKey.sonarr]),
        ),
        sonarrServiceProvider.overrideWith((ref) => service),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpWithReadarrService(
  WidgetTester tester, {
  required _FakeReadarrActivityService service,
  required Widget child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        // The tab asks whether there is a Readarr before it reads one.
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices([ServiceKey.readarr]),
        ),
        readarrServiceProvider.overrideWith((ref) => service),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pumpAndSettle();
}

class _FakeReadarrActivityService extends ReadarrService {
  _FakeReadarrActivityService({
    this.queueItems = const [],
    this.historyItems = const [],
    this.missingItems = const [],
    this.cutoffItems = const [],
  }) : super(ApiClient(baseUrl: 'https://readarr.example.com', apiKey: 'key'));

  final List<dynamic> queueItems;
  final List<dynamic> historyItems;
  final List<dynamic> missingItems;
  final List<dynamic> cutoffItems;

  int queueCalls = 0;
  int historyCalls = 0;
  int missingCalls = 0;
  int cutoffCalls = 0;
  final searched = <int>[];

  @override
  Future<List<dynamic>> getQueue({
    Map<String, dynamic>? queryParameters,
  }) async {
    queueCalls++;
    return queueItems;
  }

  @override
  Future<List<dynamic>> getAllHistory({
    Map<String, dynamic>? queryParameters,
    void Function(List<dynamic> records)? onProgress,
  }) async {
    historyCalls++;
    return historyItems;
  }

  @override
  Future<List<dynamic>> getAllMissing({
    Map<String, dynamic>? queryParameters,
  }) async {
    missingCalls++;
    return missingItems;
  }

  @override
  Future<List<dynamic>> getAllCutoff({
    Map<String, dynamic>? queryParameters,
  }) async {
    cutoffCalls++;
    return cutoffItems;
  }

  @override
  Future<void> searchBooks(List<int> bookIds) async {
    searched.addAll(bookIds);
  }
}

class _FakeRadarrActivityService extends RadarrService {
  _FakeRadarrActivityService({
    this.queueItems = const [],
    this.historyItems = const [],
    this.missingItems = const [],
    this.cutoffItems = const [],
    this.qualityProfileResponses = const [],
    this.historyFirstPage,
    this.historyHeld,
    this.historyFailure,
  }) : super(ApiClient(baseUrl: 'https://radarr.example.com', apiKey: 'key'));

  /// When set, the Queue read fails with this from then on.
  Object? queueFailure;

  /// When set, History says this much, and then waits for [historyHeld].
  final List<dynamic>? historyFirstPage;
  final Completer<void>? historyHeld;

  /// When set, History fails with this once [historyHeld] is let go.
  final Object? historyFailure;

  final List<dynamic> queueItems;
  final List<dynamic> historyItems;
  final List<dynamic> missingItems;
  final List<dynamic> cutoffItems;
  final List<List<Map<String, dynamic>>> qualityProfileResponses;

  int queueCalls = 0;
  int historyCalls = 0;
  int missingCalls = 0;
  int cutoffCalls = 0;
  int qualityProfileCalls = 0;

  @override
  Future<List<dynamic>> getQueue({
    Map<String, dynamic>? queryParameters,
  }) async {
    queueCalls++;
    final failure = queueFailure;
    if (failure != null) throw failure;
    return queueItems;
  }

  @override
  Future<List<dynamic>> getAllHistory({
    Map<String, dynamic>? queryParameters,
    void Function(List<dynamic> records)? onProgress,
  }) async {
    historyCalls++;
    final first = historyFirstPage;
    if (first != null) onProgress?.call(first);
    await historyHeld?.future;
    final failure = historyFailure;
    // The first read only: a Retry gets an answer.
    if (failure != null && historyCalls == 1) throw failure;
    return historyItems;
  }

  @override
  Future<List<dynamic>> getAllMissing({
    Map<String, dynamic>? queryParameters,
  }) async {
    missingCalls++;
    return missingItems;
  }

  @override
  Future<List<dynamic>> getAllCutoff({
    Map<String, dynamic>? queryParameters,
  }) async {
    cutoffCalls++;
    return cutoffItems;
  }

  @override
  Future<List<Map<String, dynamic>>> getQualityProfiles() async {
    qualityProfileCalls++;

    if (qualityProfileResponses.isEmpty) {
      return const [];
    }

    final responseIndex = qualityProfileCalls <= qualityProfileResponses.length
        ? qualityProfileCalls - 1
        : qualityProfileResponses.length - 1;
    return qualityProfileResponses[responseIndex];
  }
}

class _FakeSonarrActivityService extends SonarrService {
  _FakeSonarrActivityService({
    this.missingItems = const [],
    this.cutoffItems = const [],
  }) : super(ApiClient(baseUrl: 'https://sonarr.example.com', apiKey: 'key'));

  final List<dynamic> missingItems;
  final List<dynamic> cutoffItems;

  int missingCalls = 0;
  int cutoffCalls = 0;

  @override
  Future<List<dynamic>> getAllMissing({
    Map<String, dynamic>? queryParameters,
  }) async {
    missingCalls++;
    return missingItems;
  }

  @override
  Future<List<dynamic>> getAllCutoff({
    Map<String, dynamic>? queryParameters,
  }) async {
    cutoffCalls++;
    return cutoffItems;
  }
}

/// The tab over a Radarr, without settling: a read held open keeps the
/// skeleton animating, and a settle would wait for it forever.
Widget _host(_FakeRadarrActivityService service, Widget child) => ProviderScope(
  overrides: [
    currentSettingsProvider.overrideWith(
      (ref) => settingsWithServices([ServiceKey.radarr]),
    ),
    radarrServiceProvider.overrideWith((ref) => service),
  ],
  child: MaterialApp(home: Scaffold(body: child)),
);

Future<void> _pumpWithLidarrService(
  WidgetTester tester, {
  required _FakeLidarrActivityService service,
  required Widget child,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => settingsWithServices([ServiceKey.lidarr]),
        ),
        lidarrServiceProvider.overrideWith((ref) => service),
      ],
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pumpAndSettle();
}

class _FakeLidarrActivityService extends LidarrService {
  _FakeLidarrActivityService({
    this.historyItems = const [],
    this.cutoffItems = const [],
  }) : super(ApiClient(baseUrl: 'https://lidarr.example.com', apiKey: 'key'));

  final List<dynamic> historyItems;
  final List<dynamic> cutoffItems;

  @override
  Future<List<dynamic>> getAllHistory({
    Map<String, dynamic>? queryParameters,
    void Function(List<dynamic> records)? onProgress,
  }) async => historyItems;

  @override
  Future<List<dynamic>> getAllCutoff({
    Map<String, dynamic>? queryParameters,
  }) async => cutoffItems;
}
