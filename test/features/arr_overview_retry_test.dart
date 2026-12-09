import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/movies/presentation/radarr_overview_provider.dart';
import 'package:cupola/features/movies/presentation/movies_screen.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/music/presentation/lidarr_overview_provider.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/readarr/presentation/readarr_overview_provider.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/series/presentation/sonarr_overview_provider.dart';
import 'package:cupola/features/services/presentation/arr_root_folders_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/fake_api_client.dart';

typedef _Read = (String, ProviderListenable<AsyncValue<Object?>>);

/// Shorter than Riverpod's first retry delay (200 ms): a provider that is
/// going to retry is still reporting *loading* at this point.
const _settle = Duration(milliseconds: 50);

/// A service that went dark: every GET fails the way a refused connection
/// does. `getCallCount` counts attempts, and a retry is an attempt.
FakeApiClient _darkArr() => FakeApiClient()
  ..getException = DioException(
    requestOptions: RequestOptions(path: '/api'),
    type: DioExceptionType.connectionError,
    message: 'Connection refused',
  );

/// Every read an Overview waits on, and so every provider derived from a
/// service: each one of them settles on its first failure.
final List<_Read> _radarrReads = [
  ('coming up', radarrComingUpProvider),
  ('recently added', radarrRecentlyAddedProvider),
  ('queue', radarrQueueRecordsProvider),
  ('cutoff unmet', radarrCutoffUnmetCountProvider),
  ('needs you', radarrNeedsAttentionProvider),
  ('history today', radarrHistoryTodayProvider),
  ('cutoff unmet ids', radarrCutoffUnmetIdsProvider),
  ('root folders', arrRootFoldersProvider(ServiceKey.radarr)),
];

final List<_Read> _sonarrReads = [
  ('airing week', sonarrAiringWeekProvider),
  ('queue', sonarrQueueRecordsProvider),
  ('backlog', sonarrBacklogProvider),
  ('needs you', sonarrNeedsAttentionProvider),
  ('history page', sonarrHistoryPageProvider),
  ('recently downloaded', sonarrRecentlyDownloadedProvider),
  ('history today', sonarrHistoryTodayProvider),
  ('root folders', arrRootFoldersProvider(ServiceKey.sonarr)),
];

final List<_Read> _lidarrReads = [
  ('recently added', lidarrRecentlyAddedProvider),
  ('queue', lidarrQueueRecordsProvider),
  ('missing', lidarrMissingPageProvider),
  ('needs you', lidarrNeedsAttentionProvider),
  ('history today', lidarrHistoryTodayProvider),
  ('root folders', arrRootFoldersProvider(ServiceKey.lidarr)),
];

final List<_Read> _readarrReads = [
  ('queue', readarrQueueRecordsProvider),
  ('below cutoff', readarrBelowCutoffProvider),
  ('needs you', readarrNeedsAttentionProvider),
  ('root folders', arrRootFoldersProvider(ServiceKey.readarr)),
  ('history today', readarrHistoryTodayProvider),
];

/// Listens to [reads] over a dark service, lets the first failure land, and
/// checks that nothing asks the service again on its own.
Future<void> _expectSettles(
  WidgetTester tester,
  List<_Read> reads,
  ProviderContainer Function(FakeApiClient api) containerOver,
) async {
  final api = _darkArr();
  final container = containerOver(api);
  for (final (_, provider) in reads) {
    container.listen(provider, (_, _) {});
  }

  // Settled means a value or an error: a read that degrades to null or an
  // empty list has settled too. Only a retry leaves it loading.
  await tester.pump(_settle);
  for (final (name, provider) in reads) {
    expect(
      container.read(provider).isLoading,
      isFalse,
      reason: '$name is still loading',
    );
  }

  final attempts = api.getCallCount;
  await tester.pump(const Duration(minutes: 1));
  expect(api.getCallCount, attempts, reason: 'something retried on its own');
}

ProviderContainer _radarrOver(FakeApiClient api) => ProviderContainer(
  overrides: [radarrServiceProvider.overrideWithValue(RadarrService(api))],
);

ProviderContainer _sonarrOver(FakeApiClient api) => ProviderContainer(
  overrides: [sonarrServiceProvider.overrideWithValue(SonarrService(api))],
);

ProviderContainer _lidarrOver(FakeApiClient api) => ProviderContainer(
  overrides: [lidarrServiceProvider.overrideWithValue(LidarrService(api))],
);

ProviderContainer _readarrOver(FakeApiClient api) => ProviderContainer(
  overrides: [readarrServiceProvider.overrideWithValue(ReadarrService(api))],
);

void main() {
  testWidgets('control: under the default policy a dark service spins', (
    tester,
  ) async {
    // Proves the harness can see a retry at all, so the tests below are not
    // passing because nothing would ever have retried.
    final api = _darkArr();
    final provider = FutureProvider<int>((ref) async {
      await ref.watch(radarrServiceProvider).getQueuePage();
      return 0;
    });
    final control = ProviderContainer(
      overrides: [radarrServiceProvider.overrideWithValue(RadarrService(api))],
    );
    addTearDown(control.dispose);
    control.listen(provider, (_, _) {});

    await tester.pump(_settle);
    expect(control.read(provider).isLoading, isTrue);

    await tester.pump(const Duration(minutes: 1));
    expect(api.getCallCount, greaterThan(1));
  });

  testWidgets('every Radarr Overview read settles on its first failure', (
    tester,
  ) async {
    await _expectSettles(tester, _radarrReads, _radarrOver);
  });

  testWidgets('every Sonarr Overview read settles on its first failure', (
    tester,
  ) async {
    await _expectSettles(tester, _sonarrReads, _sonarrOver);
  });

  testWidgets('every Lidarr Overview read settles on its first failure', (
    tester,
  ) async {
    await _expectSettles(tester, _lidarrReads, _lidarrOver);
  });

  testWidgets('every Readarr Overview read settles on its first failure', (
    tester,
  ) async {
    await _expectSettles(tester, _readarrReads, _readarrOver);
  });
}
