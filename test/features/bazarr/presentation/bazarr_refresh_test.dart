/// Bazarr's list screens keep their rows when a read fails, page on after a
/// failed page, look again when the library is empty, and drop the old
/// connection's rows when the lens moves to another one.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/features/bazarr/data/bazarr_service.dart';
import 'package:cupola/features/bazarr/domain/models/bazarr_models.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_history_screen.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_library_screen.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_provider.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_wanted_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/fake_bazarr_service.dart';
import '../../../test_helpers/fake_secure_settings_store.dart';

const _home = ServiceInstance(
  id: 'bazarr',
  service: ServiceKey.bazarr,
  url: 'http://bazarr.lan',
  credential: 'key-home',
);

const _kids = ServiceInstance(
  id: 'bazarr-kids',
  service: ServiceKey.bazarr,
  url: 'http://bazarr-kids.lan',
  credential: 'key-kids',
);

/// A Bazarr that names its connection in every title, holds [total] rows,
/// fails every read while [down], and fails [moreFailures] reads past the
/// first page.
class _Bazarr extends FakeBazarrService {
  _Bazarr(
    this.name, {
    this.total = 3,
    this.down = false,
    this.moreFailures = 0,
  });

  final String name;
  final int total;
  bool down;
  int moreFailures;
  int reads = 0;

  /// Held first reads, so a test can move the lens while an answer is in
  /// flight and land the old connection's answer late.
  Completer<void>? seriesGate;
  Completer<void>? wantedGate;
  Completer<void>? historyGate;

  BazarrPagedResult<T> _page<T>(
    int start,
    int length,
    T Function(int index) row,
  ) {
    reads++;
    if (down) throw Exception('the server did not answer');
    if (start > 0 && moreFailures > 0) {
      moreFailures--;
      throw Exception('the next page did not answer');
    }
    final end = math.min(start + length, total);
    return BazarrPagedResult(
      data: [for (var i = start; i < end; i++) row(i)],
      total: total,
      start: start,
    );
  }

  @override
  Future<BazarrPagedResult<BazarrSeries>> getSeries({
    int start = 0,
    int length = 50,
  }) async {
    if (start == 0 && seriesGate != null) await seriesGate!.future;
    return _page(
      start,
      length,
      (i) => BazarrSeries(
        sonarrSeriesId: i + 1,
        title: '$name show $i',
        monitored: true,
      ),
    );
  }

  @override
  Future<BazarrPagedResult<BazarrWantedItem>> getWantedEpisodes({
    int start = 0,
    int length = 50,
  }) async {
    if (start == 0 && wantedGate != null) await wantedGate!.future;
    return _page(
      start,
      length,
      (i) => BazarrWantedItem(
        seriesTitle: '$name wanted $i',
        sonarrSeriesId: i + 1,
        missingLanguages: const [BazarrSubtitleLanguage(code2: 'en')],
      ),
    );
  }

  @override
  Future<BazarrPagedResult<BazarrHistoryItem>> getEpisodeHistoryItems({
    int start = 0,
    int length = 50,
  }) async {
    if (start == 0 && historyGate != null) await historyGate!.future;
    return _page(
      start,
      length,
      (i) => BazarrHistoryItem(
        kind: BazarrHistoryKind.episode,
        title: '$name history $i',
        timestamp: '2026-10-19T10:00:00Z',
        parsedTimestamp: '2026-10-19T10:00:00Z',
      ),
    );
  }

  @override
  Future<BazarrPagedResult<BazarrHistoryItem>> getMovieHistoryItems({
    int start = 0,
    int length = 50,
  }) async => const BazarrPagedResult(data: [], total: 0);
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget screen, {
  required Map<String, _Bazarr> servers,
  List<ServiceInstance> instances = const [_home],
  bool settle = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await tester.runAsync(SharedPreferences.getInstance);
  final container = ProviderContainer(
    overrides: [
      currentSettingsProvider.overrideWith(
        (ref) => SettingsModel(instances: instances),
      ),
      initialActiveInstancesProvider.overrideWithValue(const {}),
      sharedPreferencesProvider.overrideWithValue(prefs!),
      secureSettingsStoreProvider.overrideWithValue(FakeSecureSettingsStore()),
      // Rebuilt when the lens moves, as the real service is.
      bazarrServiceProvider.overrideWith(
        (ref) =>
            servers[ref.watch(activeInstanceProvider(ServiceKey.bazarr))!.id]!,
      ),
    ],
  );
  addTearDown(container.dispose);
  tester.view.physicalSize = const Size(500, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: screen),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }
  return container;
}

/// Scrolls to the foot of the list, where the next page is asked for.
Future<void> _scrollToFoot(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
  await tester.pumpAndSettle();
}

void main() {
  group('BazarrLibraryScreen', () {
    testWidgets('a failed pull keeps the rows and draws the line over them', (
      tester,
    ) async {
      final home = _Bazarr('home');
      await _pump(
        tester,
        const BazarrLibraryScreen.series(),
        servers: {'bazarr': home},
      );
      expect(find.text('home show 0'), findsOneWidget);

      home.down = true;
      await tester.drag(find.byType(ListView).first, const Offset(0, 300));
      await tester.pumpAndSettle();

      expect(find.text('home show 0'), findsOneWidget);
      expect(find.byType(InlineErrorRetry), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets(
      'a failed page keeps the rows, and Retry reads that page again',
      (tester) async {
        final home = _Bazarr('home', total: 60, moreFailures: 1);
        await _pump(
          tester,
          const BazarrLibraryScreen.series(),
          servers: {'bazarr': home},
        );

        await _scrollToFoot(tester);
        expect(find.text('home show 49'), findsOneWidget);
        expect(find.byType(InlineErrorRetry), findsOneWidget);
        expect(home.reads, 2);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.byType(InlineErrorRetry), findsNothing);
        expect(find.text('Pull up to load more'), findsNothing);
        expect(home.reads, 3);
      },
    );

    testWidgets(
      'a failed page does not end paging: the next scroll asks again',
      (tester) async {
        final home = _Bazarr('home', total: 60, moreFailures: 1);
        await _pump(
          tester,
          const BazarrLibraryScreen.series(),
          servers: {'bazarr': home},
        );

        await _scrollToFoot(tester);
        expect(find.byType(InlineErrorRetry), findsOneWidget);
        // The gesture's later scroll events do not ask the failing server again.
        expect(home.reads, 2);

        await tester.drag(find.byType(ListView).first, const Offset(0, 400));
        await tester.pumpAndSettle();
        await _scrollToFoot(tester);

        expect(find.byType(InlineErrorRetry), findsNothing);
        expect(home.reads, 3);
      },
    );

    testWidgets('an empty library can be pulled to look again', (tester) async {
      final home = _Bazarr('home', total: 0);
      await _pump(
        tester,
        const BazarrLibraryScreen.series(),
        servers: {'bazarr': home},
      );
      expect(find.textContaining('No items found'), findsOneWidget);
      final before = home.reads;

      await tester.drag(find.text('No items found'), const Offset(0, 300));
      await tester.pumpAndSettle();

      expect(home.reads, before + 1);
    });

    testWidgets(
      'moving the lens to a connection that fails drops the old rows',
      (tester) async {
        final container = await _pump(
          tester,
          const BazarrLibraryScreen.series(),
          servers: {
            'bazarr': _Bazarr('home'),
            'bazarr-kids': _Bazarr('kids', down: true),
          },
          instances: const [_home, _kids],
        );
        expect(find.text('home show 0'), findsOneWidget);

        await container
            .read(activeInstancesProvider.notifier)
            .select(ServiceKey.bazarr, _kids.id);
        await tester.pumpAndSettle();

        expect(find.text('home show 0'), findsNothing);
        expect(find.text('Retry'), findsOneWidget);
      },
    );

    testWidgets(
      'moving the lens reads the rows of the connection it moved to',
      (tester) async {
        final container = await _pump(
          tester,
          const BazarrLibraryScreen.series(),
          servers: {
            'bazarr': _Bazarr('home'),
            'bazarr-kids': _Bazarr('kids', total: 2),
          },
          instances: const [_home, _kids],
        );

        await container
            .read(activeInstancesProvider.notifier)
            .select(ServiceKey.bazarr, _kids.id);
        await tester.pumpAndSettle();

        expect(find.text('kids show 0'), findsOneWidget);
        expect(find.text('home show 0'), findsNothing);
      },
    );

    testWidgets('a page landing late from the old connection is dropped', (
      tester,
    ) async {
      final home = _Bazarr('home')..seriesGate = Completer<void>();
      final container = await _pump(
        tester,
        const BazarrLibraryScreen.series(),
        servers: {'bazarr': home, 'bazarr-kids': _Bazarr('kids', total: 2)},
        instances: const [_home, _kids],
        settle: false,
      );

      await container
          .read(activeInstancesProvider.notifier)
          .select(ServiceKey.bazarr, _kids.id);
      await tester.pumpAndSettle();
      expect(find.text('kids show 0'), findsOneWidget);

      home.seriesGate!.complete();
      await tester.pumpAndSettle();

      expect(find.text('kids show 0'), findsOneWidget);
      expect(find.text('home show 0'), findsNothing);
    });
  });

  group('BazarrWantedScreen', () {
    testWidgets(
      'a failed page keeps the rows, and Retry reads that page again',
      (tester) async {
        final home = _Bazarr('home', total: 30, moreFailures: 1);
        await _pump(
          tester,
          const BazarrWantedScreen(),
          servers: {'bazarr': home},
        );
        expect(find.text('home wanted 0'), findsOneWidget);

        await _scrollToFoot(tester);
        expect(find.text('home wanted 19'), findsOneWidget);
        expect(find.byType(InlineErrorRetry), findsOneWidget);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();

        expect(find.byType(InlineErrorRetry), findsNothing);
        expect(home.reads, 3);
      },
    );

    testWidgets(
      'moving the lens reads the rows of the connection it moved to',
      (tester) async {
        final container = await _pump(
          tester,
          const BazarrWantedScreen(),
          servers: {
            'bazarr': _Bazarr('home'),
            'bazarr-kids': _Bazarr('kids', total: 2),
          },
          instances: const [_home, _kids],
        );
        expect(find.text('home wanted 0'), findsOneWidget);

        await container
            .read(activeInstancesProvider.notifier)
            .select(ServiceKey.bazarr, _kids.id);
        await tester.pumpAndSettle();

        expect(find.text('kids wanted 0'), findsOneWidget);
        expect(find.text('home wanted 0'), findsNothing);
      },
    );

    testWidgets('a page landing late from the old connection is dropped', (
      tester,
    ) async {
      final home = _Bazarr('home')..wantedGate = Completer<void>();
      final container = await _pump(
        tester,
        const BazarrWantedScreen(),
        servers: {'bazarr': home, 'bazarr-kids': _Bazarr('kids', total: 2)},
        instances: const [_home, _kids],
        settle: false,
      );

      await container
          .read(activeInstancesProvider.notifier)
          .select(ServiceKey.bazarr, _kids.id);
      await tester.pumpAndSettle();
      expect(find.text('kids wanted 0'), findsOneWidget);

      home.wantedGate!.complete();
      await tester.pumpAndSettle();

      expect(find.text('kids wanted 0'), findsOneWidget);
      expect(find.text('home wanted 0'), findsNothing);
    });
  });

  group('BazarrHistoryScreen', () {
    testWidgets(
      'moving the lens reads the history of the connection it moved to',
      (tester) async {
        final container = await _pump(
          tester,
          const BazarrHistoryScreen(),
          servers: {
            'bazarr': _Bazarr('home'),
            'bazarr-kids': _Bazarr('kids', total: 2),
          },
          instances: const [_home, _kids],
        );
        expect(find.textContaining('home history 0'), findsOneWidget);

        await container
            .read(activeInstancesProvider.notifier)
            .select(ServiceKey.bazarr, _kids.id);
        await tester.pumpAndSettle();

        expect(find.textContaining('kids history 0'), findsOneWidget);
        expect(find.textContaining('home history 0'), findsNothing);
      },
    );

    testWidgets('a page landing late from the old connection is dropped', (
      tester,
    ) async {
      final home = _Bazarr('home')..historyGate = Completer<void>();
      final container = await _pump(
        tester,
        const BazarrHistoryScreen(),
        servers: {'bazarr': home, 'bazarr-kids': _Bazarr('kids', total: 2)},
        instances: const [_home, _kids],
        settle: false,
      );

      await container
          .read(activeInstancesProvider.notifier)
          .select(ServiceKey.bazarr, _kids.id);
      await tester.pumpAndSettle();
      expect(find.textContaining('kids history 0'), findsOneWidget);

      home.historyGate!.complete();
      await tester.pumpAndSettle();

      expect(find.textContaining('kids history 0'), findsOneWidget);
      expect(find.textContaining('home history 0'), findsNothing);
    });
  });
}
