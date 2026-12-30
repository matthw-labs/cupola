@Tags(['e2e'])
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/features/discover/data/seerr_auth_service.dart';
import 'package:cupola/features/discover/data/seerr_service.dart';
import 'package:cupola/features/discover/data/seerr_session.dart';
import 'package:cupola/features/discover/domain/seerr_server_facts.dart';
import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/jellyfin/data/jellyfin_client.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/movies/domain/radarr_status.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_client.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/settings/data/service_verification.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/data/unraid_client.dart';

import '../test_helpers/testlab_host.dart';

/// The app against releases one to three years old: the `old` house of the
/// testlab (`test/e2e/testlab/old_versions.py`), which this runs in by
/// `testlab.py --house old e2e`.
///
/// Every read a screen makes is made here with the method that throws, so an
/// answer the app cannot read is a failure and never an empty list. The writes
/// are the ones a version changed the words of, each undone by the test that
/// made it.
void main() {
  final lab = _credentials();

  test('every one of them passes the connection test', () async {
    for (final (service, port, key, user, password) in [
      (ServiceKey.radarr, 7878, 'RADARR_API_KEY', '', ''),
      (ServiceKey.sonarr, 8989, 'SONARR_API_KEY', '', ''),
      (ServiceKey.seerr, 5055, 'SEERR_API_KEY', '', ''),
      (ServiceKey.jellyfin, 8096, 'JELLYFIN_TOKEN', '', ''),
      (ServiceKey.unraid, 80, 'UNRAID_API_KEY', '', ''),
      (
        ServiceKey.qbittorrent,
        8080,
        '',
        lab['QBITTORRENT_USERNAME']!,
        lab['QBITTORRENT_PASSWORD']!,
      ),
    ]) {
      final diagnosis = await diagnoseCredentials(
        service,
        url: 'http://$labHost:$port',
        apiKey: key.isEmpty ? '' : lab[key]!,
        username: user,
        password: password,
      );
      expect(
        diagnosis.isConnected,
        isTrue,
        reason: '${service.title}: ${diagnosis.messageFor(service)}',
      );
    }
  });

  group('Radarr 4', () {
    late ApiClient client;
    late RadarrService radarr;

    setUp(() {
      client = ApiClient(
        baseUrl: 'http://$labHost:7878',
        apiKey: lab['RADARR_API_KEY']!,
      );
      addTearDown(client.close);
      radarr = RadarrService(client);
    });

    test('its library, and a movie on its own', () async {
      final movies = await radarr.getMoviesOrThrow();
      expect(movies, hasLength(5));
      expect(movies.where((movie) => movie.hasFile), hasLength(2));
      final held = movies.firstWhere((movie) => movie.hasFile);
      expect(held.sizeOnDisk, greaterThan(0));
      expect((await radarr.getMovieOrThrow(held.id))?.title, held.title);
      expect(await radarr.getMovieHistory(held.id), isA<List>());
      expect(await radarr.getCollections(), isA<List>());
    });

    test('what the Overview, the calendar and Wanted read', () async {
      expect((await radarr.getQueuePage()).records, isA<List>());
      expect((await radarr.getHistoryPage()).total, isNotNull);
      expect((await radarr.getMissingPage()).total, 3);
      expect((await radarr.getCutoffPage()).total, isNotNull);
      expect((await radarr.getBlocklistPage()).total, isNotNull);
      expect(
        await radarr.getCalendar(start: DateTime(1999), end: DateTime(2000)),
        isA<List>(),
      );
      expect(
        await radarr.getHistorySince(
          DateTime(2020),
          queryParameters: {'eventType': 'downloadFolderImported'},
        ),
        isA<List>(),
      );
      final folders = await radarr.fetchRootFolders();
      expect(folders.single['path'], startsWith('/media/movies'));
      final failing = (await radarr.getHealth()).where((c) => c.needsYou);
      expect(failing.map((check) => check.source), contains('IndexerRssCheck'));
    });

    test(
      'a movie nobody can watch yet is in Wanted and in the figure',
      () async {
        Future<(int?, int)> counts() async => (
          (await radarr.getMissingPage()).total,
          radarrMissingCount(await radarr.getMoviesOrThrow()),
        );
        expect(await counts(), (3, 3));
        // Avatar 5, dated 2031.
        final found = await radarr.lookupMovieByTmdbId(393209);
        final profile = (await radarr.getQualityProfilesOrThrow()).first;
        final added = await radarr.addMovie(
          found,
          qualityProfileId: profile['id'] as int,
          rootFolderPath: '/media/movies',
          searchForMovie: false,
        );
        addTearDown(() => radarr.deleteMovie(added.id));
        await _refreshed(client, 'RefreshMovie');
        final path = '/api/v3/movie/${added.id}';
        final row = (await client.get(path)).data as Map<String, dynamic>;
        await client.put(
          path,
          data: {...row, 'minimumAvailability': 'released'},
        );
        final held = (await radarr.getMovieOrThrow(added.id))!;
        expect(
          held.isExpectedOnDisk,
          isFalse,
          reason: 'the case this is about',
        );
        expect(await counts(), (4, 4));
      },
    );

    test('an import that ended is not the one whose answer got lost', () async {
      const path = '/media/nowhere/Lost.2001.mkv';
      final movie = (await radarr.getMoviesOrThrow()).first;
      final item = ManualImportItem.fromJson({
        'path': path,
        'name': 'Lost.2001',
        'movie': {'id': movie.id, 'title': movie.title},
        'quality': {
          'quality': {'id': 7, 'name': 'Bluray-1080p'},
          'revision': {'version': 1, 'real': 0},
        },
        'languages': [
          {'id': 1, 'name': 'English'},
        ],
      });
      final service = ManualImportService(
        client: client,
        service: ServiceKey.radarr,
      );
      final sent = await service.startManualImport([
        item,
      ], importMode: ManualImportMode.copy);
      await _until(() async => !(await service.getCommand(sent.id)).isActive);
      expect((await service.findManualImport({path}))?.id, sent.id);

      final mute = _Mute(
        baseUrl: 'http://$labHost:7878',
        apiKey: lab['RADARR_API_KEY']!,
      );
      addTearDown(mute.close);
      final container = ProviderContainer(
        overrides: [
          manualImportServiceProvider(ServiceKey.radarr).overrideWith(
            (ref) =>
                ManualImportService(client: mute, service: ServiceKey.radarr),
          ),
        ],
      );
      addTearDown(container.dispose);
      final flow = container.read(manualImportFlowProvider.notifier);
      flow.state = container
          .read(manualImportFlowProvider)
          .copyWith(
            service: ServiceKey.radarr,
            items: [item],
            selectedPaths: {path},
          );
      expect(await flow.confirmImport(), isNull);
      expect(mute.swallowed, 1);
      expect(container.read(manualImportFlowProvider).error, isNotNull);
    });

    test('adds a movie, changes it and takes it away', () async {
      final found = await radarr.lookupMovieByTmdbId(13);
      expect(await radarr.lookupMovies('Forrest Gump'), isNotEmpty);
      final profile = (await radarr.getQualityProfilesOrThrow()).first;
      final added = await radarr.addMovie(
        found,
        qualityProfileId: profile['id'] as int,
        rootFolderPath: '/media/movies',
        searchForMovie: false,
      );
      addTearDown(() => radarr.deleteMovie(added.id));
      await _refreshed(client, 'RefreshMovie');
      await radarr.updateMovieMonitored(added.id, false);
      expect((await radarr.getMovieOrThrow(added.id))!.monitored, isFalse);
    });
  });

  group('Sonarr 3', () {
    late ApiClient client;
    late SonarrService sonarr;

    setUp(() {
      client = ApiClient(
        baseUrl: 'http://$labHost:8989',
        apiKey: lab['SONARR_API_KEY']!,
      );
      addTearDown(client.close);
      sonarr = SonarrService(client);
    });

    test('its library, a series and its episodes', () async {
      final series = (await sonarr.getSeriesOrThrow()).single;
      expect(series.title, 'Breaking Bad');
      expect((await sonarr.getSeriesByIdOrThrow(series.id))?.id, series.id);
      expect(await sonarr.getEpisodes(series.id), hasLength(greaterThan(60)));
      expect(await sonarr.getEpisodeFiles(series.id), isEmpty);
      expect(await sonarr.getSeriesHistory(series.id), isA<List>());
    });

    test('what the Overview, the calendar and Wanted read', () async {
      expect((await sonarr.getQueuePage()).records, isA<List>());
      expect((await sonarr.getHistoryPage()).total, isNotNull);
      expect((await sonarr.getMissingPage()).total, greaterThan(60));
      expect((await sonarr.getCutoffPage()).total, isNotNull);
      expect((await sonarr.getBlocklistPage()).total, isNotNull);
      expect(
        await sonarr.getCalendar(start: DateTime(2008), end: DateTime(2009)),
        isNotEmpty,
      );
      expect(await sonarr.fetchRootFolders(), hasLength(1));
      // What Home's Arrived and Finished today ask.
      for (final event in ['downloadFolderImported', 'downloadFailed']) {
        expect(
          await sonarr.getHistorySince(
            DateTime(2020),
            queryParameters: {'eventType': event, 'includeSeries': true},
          ),
          isA<List>(),
        );
      }
      expect(await sonarr.getHealth(), isNotEmpty);
    });

    test('adds a series and takes it away', () async {
      final found = (await sonarr.lookupSeries('Chernobyl')).first;
      final profile = (await sonarr.getQualityProfilesOrThrow()).first;
      final added = await sonarr.addSeries(
        found,
        qualityProfileId: profile['id'] as int,
        rootFolderPath: '/media/series',
        searchForMissingEpisodes: false,
      );
      addTearDown(() => sonarr.deleteSeries(added.id));
      await _refreshed(client, 'RefreshSeries');
      await sonarr.updateSeriesMonitored(added.id, false);
      expect((await sonarr.getSeriesByIdOrThrow(added.id))!.monitored, isFalse);
    });
  });

  group('qBittorrent 4', () {
    late QbittorrentService qbittorrent;

    setUp(() {
      final client = QbittorrentClient(
        url: 'http://$labHost:8080',
        username: lab['QBITTORRENT_USERNAME'],
        password: lab['QBITTORRENT_PASSWORD'],
      );
      addTearDown(client.close);
      qbittorrent = QbittorrentService(client);
    });

    Future<Map<String, Torrent>> torrents() async => {
      for (final torrent in (await qbittorrent.mainData()).torrents)
        torrent.name.replaceAll('.bin', ''): torrent,
    };

    test('its words for a stopped torrent are read as stopped', () async {
      final seen = await torrents();
      expect(seen['Finished and paused']!.state, 'pausedUP');
      expect(seen['Paused before it began']!.state, 'pausedDL');
      for (final name in ['Finished and paused', 'Paused before it began']) {
        expect(
          TorrentState.fromString(seen[name]!.state),
          TorrentState.paused,
          reason: name,
        );
      }
      expect(
        TorrentState.fromString(seen['Seeding']!.state),
        TorrentState.seeding,
      );
    });

    test(
      'stops and starts a torrent, which it calls pause and resume',
      () async {
        final hash = (await torrents())['Seeding']!.hash;
        addTearDown(() => qbittorrent.resumeTorrents([hash]));
        await qbittorrent.pauseTorrents([hash]);
        await _until(
          () async => (await torrents())['Seeding']!.state == 'pausedUP',
        );
        await qbittorrent.resumeTorrents([hash]);
        await _until(
          () async => (await torrents())['Seeding']!.state != 'pausedUP',
        );
      },
    );

    test('what a torrent\'s own page and the settings read', () async {
      final hash = (await torrents())['Seeding']!.hash;
      expect(await qbittorrent.getTorrentFiles(hash), hasLength(1));
      expect(await qbittorrent.getTorrentTrackers(hash), isA<List>());
      expect(await qbittorrent.getTorrentProperties(hash), isNotNull);
      expect(await qbittorrent.getPreferences(), isNotNull);
      expect(await qbittorrent.getRssFeeds(), isA<List>());
      expect(await qbittorrent.getRssRules(), isA<List>());
    });
  });

  test('Jellyfin 10.10: the reads of its room', () async {
    final client = JellyfinClient(
      baseUrl: 'http://$labHost:8096',
      apiKey: lab['JELLYFIN_TOKEN']!,
      userId: lab['JELLYFIN_USER_ID']!,
      deviceName: 'Cupola TestLab E2E',
      deviceId: 'cupola-testlab-e2e',
    );
    addTearDown(client.close);
    expect(await client.checkCredentialAndVersion(), startsWith('10.10.'));
    final library = (await client.getLibrariesOrThrow()).single;
    expect(library.name, 'Movies');
    expect(await client.getLibraryItemCount(library.id), 2);
    final recent = await client.getRecentlyAdded(count: 6);
    expect(recent, hasLength(2));
    expect((await client.getItem(recent.first.id))?.title, recent.first.title);
    expect(await client.search('Matrix'), isNotEmpty);
    expect(await client.getContinueWatching(count: 6), isA<List>());
    expect(await client.getNextUp(count: 6), isA<List>());
    expect(await client.getSessionsOrThrow(), isA<List>());
    expect(await client.getViewers(), isNotEmpty);
    expect(await client.getDevices(), isA<List>());
    expect(await client.getScheduledTasks(), isNotEmpty);
    expect((await client.getActivityLogPage()).entries, isNotEmpty);
    expect(await client.getServerFacts(), isNotNull);
  });

  group('Overseerr', () {
    ServiceInstance connection({String key = ''}) => ServiceInstance(
      id: ServiceInstance.primaryIdFor(ServiceKey.seerr),
      service: ServiceKey.seerr,
      url: 'http://$labHost:5055',
      credential: key,
    );

    test('with its key: the requests, and who may ask', () async {
      final client = seerrClientFor(connection(key: lab['SEERR_API_KEY']!));
      addTearDown(client.close);
      final seerr = SeerrService(client);
      final waiting = (await seerr.getRequests()).single;
      expect(waiting.media?.tmdbId, 238);
      expect(await seerr.getRadarrServers(), hasLength(1));
      expect(await seerr.getSonarrServers(), hasLength(1));
    });

    test('Anna signs in with her email, and may only ask', () async {
      final auth = SeerrAuthService.forConnection(connection());
      addTearDown(auth.close);
      final facts = await auth.readServer();
      expect(facts.family, SeerrFamily.overseerr);
      expect(facts.version, startsWith('1.35.'));
      // No media server but Plex, so no Jellyfin door to offer her.
      expect(facts.signIn.offered, const [
        SeerrSignInMethod.plex,
        SeerrSignInMethod.local,
      ]);
      final account = await auth.signInWithEmail(
        facts,
        email: lab['SEERR_REQUESTER_EMAIL']!,
        password: lab['SEERR_REQUESTER_PASSWORD']!,
      );
      expect(account.isSignedIn, isTrue);
      expect(account.permissions, 32);
    });
  });

  test('an Unraid API before 4.15: what it has is read, and only what it has '
      'not is missing', () async {
    final client = UnraidClient(
      url: 'http://$labHost',
      apiKey: lab['UNRAID_API_KEY']!,
    );
    addTearDown(client.close);
    final array = await client.getArray();
    expect(array.disks, isNotEmpty);
    expect(array.parityCheck, isNull);
    expect(await client.getInfo(), isNotNull);
    expect(await client.getDockerContainers(), isNotEmpty);
    expect(await client.getShares(), isNotEmpty);
    expect(await client.getVms(), isNotEmpty);
    expect(await client.getNotifications(), isNotNull);
    await expectLater(
      client.getMetrics(),
      throwsA(
        isA<UnraidException>().having(
          (error) => error.unknownField,
          'said as a field it does not have',
          isTrue,
        ),
      ),
    );
  });
}

/// Reads as [ApiClient] does, and loses every command on its way out.
class _Mute extends ApiClient {
  _Mute({required super.baseUrl, required super.apiKey});

  int swallowed = 0;

  @override
  Future<Response<dynamic>> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) async {
    swallowed++;
    throw DioException(
      requestOptions: RequestOptions(path: path),
      type: DioExceptionType.receiveTimeout,
    );
  }
}

/// Waits for [done], which a service that acts in its own time decides.
Future<void> _until(Future<bool> Function() done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!await done()) {
    if (DateTime.now().isAfter(deadline)) fail('it never happened');
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
}

/// The house's secrets, by their name without the lab's prefix.
/// Waits until the refresh that follows an add is over.
///
/// It reads the title, asks for its metadata and writes the whole record back,
/// so a change made meanwhile is lost: the server's own doing, not the app's.
Future<void> _refreshed(ApiClient client, String command) async {
  final deadline = DateTime.now().add(const Duration(minutes: 1));
  while (DateTime.now().isBefore(deadline)) {
    final commands = (await client.get('/api/v3/command')).data as List;
    final runs = commands.cast<Map>().where((run) => run['name'] == command);
    if (runs.isNotEmpty && runs.every((run) => run['status'] == 'completed')) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  fail('$command did not end within a minute');
}

Map<String, String> _credentials() {
  final path = Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE'] ?? '';
  final file = File(path);
  if (path.isEmpty || !file.existsSync()) {
    fail('run it with test/e2e/testlab/testlab.py --house old e2e');
  }
  const prefix = 'CUPOLA_TESTLAB_';
  return {
    for (final line in file.readAsLinesSync())
      if (line.startsWith(prefix) && line.contains('='))
        line.substring(prefix.length, line.indexOf('=')): line.substring(
          line.indexOf('=') + 1,
        ),
  };
}
