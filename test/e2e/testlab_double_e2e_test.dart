@Tags(['e2e'])
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/api/arr_bulk.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/activity/data/queue_retry.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/activity_provider.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';
import 'package:cupola/features/media/domain/media_copies.dart';
import 'package:cupola/features/media/domain/media_key.dart';
import 'package:cupola/features/media/domain/media_reading.dart';
import 'package:cupola/features/media/domain/media_rows.dart';
import 'package:cupola/features/media/presentation/media_sources_provider.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/release_search/domain/release_search_target.dart';
import 'package:cupola/features/release_search/presentation/release_search_entry.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/search/domain/arr_add_request.dart';
import 'package:cupola/features/search/presentation/arr_add_form_provider.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/services/domain/in_flight.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/stream/domain/stream_external_match.dart';

import '../test_helpers/settings_scope.dart';
import '../test_helpers/testlab_host.dart';

/// The app with two of each: the `double` house of the testlab
/// (`test/e2e/testlab/double.py`), which this runs in by
/// `testlab.py --house double e2e`.
///
/// The two Radarr and the two Sonarr number their rows from 1, so the same
/// number is another title on the other one. What this holds is that nothing
/// read off one is drawn as the other's, and above all that nothing asked of
/// one is done by the other: every write is read back on both.
const _hd = 'radarr';
const _uhd = 'radarr-4k00001';
const _tv = 'sonarr';
const _anime = 'sonarr-anime01';

const _matrix = 603;
const _dune = 438631;
const _bebop = 76885;

void main() {
  final lab = _Lab();

  Future<ProviderContainer> open({
    Map<String, String> addresses = const {},
    ServiceInstance Function(ServiceInstance connection)? change,
  }) async {
    final container = ProviderContainer(
      overrides: [
        ...await settingsScopeOverrides(
          customize: (_) => lab.settings(addresses: addresses),
        ),
        // Every Cowboy Bebop episode of the first weeks, on both Sonarr.
        calendarDayProvider.overrideWithValue(DateTime(1998, 4, 1)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  // Just started, an arr knows nothing of its queue: it asks SABnzbd in the
  // first minute.
  setUpAll(() async {
    for (final (id, rows) in [(_hd, 2), (_uhd, 1), (_tv, 1), (_anime, 2)]) {
      final end = DateTime.now().add(const Duration(minutes: 2));
      while ((await lab.records(id, 'queue')).length < rows) {
        if (DateTime.now().isAfter(end)) fail("$id never read SABnzbd's queue");
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  });

  group('reading', () {
    test('the same number is another title on the other server', () async {
      final app = await open();
      for (final (one, other) in [(_hd, _uhd)]) {
        final here = await app.read(radarrServiceForProvider(one)).getMovies();
        final there = await app
            .read(radarrServiceForProvider(other))
            .getMovies();
        for (final movie in here) {
          final twin = there.where((each) => each.id == movie.id).firstOrNull;
          if (twin != null) expect(twin.tmdbId, isNot(movie.tmdbId));
        }
        expect(here.first.title, 'Fight Club');
        expect(there.first.title, 'Dune');
      }
    });

    test('each connection has its own figures', () async {
      final app = await open();
      Future<Map<String, String>> figures(ServiceKey service, String id) async {
        final read = serviceKpiForProvider((service: service, instanceId: id));
        app.listen(read, (_, _) {});
        return {
          for (final kpi in (await app.read(read.future))!)
            kpi.label: kpi.value,
        };
      }

      final hd = await figures(ServiceKey.radarr, _hd);
      final uhd = await figures(ServiceKey.radarr, _uhd);
      expect((hd['Movies'], hd['Missing']), ('6', '2'));
      expect((uhd['Movies'], uhd['Missing']), ('5', '2'));
      final tv = await figures(ServiceKey.sonarr, _tv);
      final anime = await figures(ServiceKey.sonarr, _anime);
      expect(tv['Missing episodes'], '37');
      expect(anime['Missing episodes'], '46');
    });

    // One SABnzbd for four arrs: six downloads, and each is one row, of the
    // arr that asked for it.
    test(
      'every download is one row, of the server that asked for it',
      () async {
        final app = await open();
        final queue = await app.read(servicesQueueProvider.future);
        expect(
          [
            for (final item in queue.items)
              (item.instanceId, item.title.replaceAll('\u00a0', ' ')),
          ],
          unorderedEquals([
            (_uhd, 'Dune'),
            (_hd, 'Inception'),
            (_hd, 'Pulp Fiction'),
            (_tv, 'Firefly · S1 E3'),
            (_anime, 'Samurai Champloo · S1 E2'),
            (_anime, 'Samurai Champloo · S1 E3'),
          ]),
        );
        for (final item in queue.items) {
          expect(item.service, isNot(ServiceKey.sabnzbd), reason: item.title);
          if (item.fault != InFlightFault.needsImport) {
            expect(item.clientInstanceId, 'sabnzbd', reason: item.title);
          }
        }
      },
    );

    test('what needs a hand names the server it is on', () async {
      final app = await open();
      app.listen(dashboardDecisionsProvider, (_, _) {});
      final decisions = await _until(
        () => app.read(dashboardDecisionsProvider).decisions,
        (items) =>
            items
                .where((one) => one.kind == DecisionKind.importBlocked)
                .length >=
            2,
      );
      final blocked = [
        for (final one in decisions)
          if (one.kind == DecisionKind.importBlocked) one,
      ];
      expect(
        {for (final one in blocked) one.instanceId},
        {_hd, _anime},
        reason: '${[for (final one in blocked) (one.title, one.instanceId)]}',
      );
    });

    test('a title in both is one page with a row for each', () async {
      final app = await open();
      final rows = await _rows(app, const MediaKey.movie(_matrix));
      final radarr = rows.whereType<MediaConnectionRow<MediaRadarrCopy>>();
      expect(
        {for (final row in radarr) row.connection.id: _movieOf(row)?.id},
        {_hd: 2, _uhd: 3},
      );

      final dune = await _rows(app, const MediaKey.movie(_dune));
      final copies = {
        for (final row in dune.whereType<MediaConnectionRow<MediaRadarrCopy>>())
          row.connection.id: _answerOf(row)!,
      };
      expect(copies[_hd]!.status!.availability, MediaAvailability.available);
      expect(copies[_hd]!.status!.pipeline, isNull);
      expect(copies[_uhd]!.status!.pipeline, MediaPipeline.downloading);
    });

    test('a show in both keeps the episodes of each apart', () async {
      final app = await open();
      final rows = await _rows(app, const MediaKey.tvdb(_bebop));
      final copies = {
        for (final row in rows.whereType<MediaConnectionRow<MediaSonarrCopy>>())
          row.connection.id: _answerOf(row)!,
      };
      int there(String id) =>
          copies[id]!.episodes.where((episode) => episode.hasFile).length;
      expect((copies[_tv]!.series!.id, there(_tv)), (3, 1));
      expect((copies[_anime]!.series!.id, there(_anime)), (1, 5));
    });

    test('Plex finds a title in whichever library it is', () async {
      final app = await open();
      for (final (key, what) in const [
        (MediaKey.movie(_matrix), 'in both'),
        (MediaKey.movie(550), 'in Movies'),
        (MediaKey.movie(335984), 'in Movies 4K'),
        (MediaKey.tvdb(_bebop), 'in both'),
        (MediaKey.tvdb(79089), 'in Anime'),
      ]) {
        final read = mediaStreamCopyProvider((key: key, connectionId: 'plex'));
        app.listen(read, (_, _) {});
        final copy = (await app.read(read.future)).value;
        expect(copy.outcome, StreamLookupOutcome.found, reason: '$key $what');
      }
      final read = mediaStreamCopyProvider((
        key: const MediaKey.movie(680),
        connectionId: 'plex',
      ));
      app.listen(read, (_, _) {});
      expect(
        (await app.read(read.future)).value.outcome,
        StreamLookupOutcome.notInLibrary,
      );
    });

    test('what two Plex libraries hold is one title, whole', () async {
      final app = await open();
      Future<MediaStreamCopy> copy(MediaKey key) async {
        final read = mediaStreamCopyProvider((key: key, connectionId: 'plex'));
        app.listen(read, (_, _) {});
        return (await app.read(read.future)).value;
      }

      final matrix = await copy(const MediaKey.movie(_matrix));
      expect(
        [for (final picture in matrix.pictures) picture.resolution],
        ['2160p', '1080p'],
      );
      // What Play opens, by Plex's own word.
      expect(await lab.plexLibrary(matrix.item!.id), 'Movies 4K');
      expect(await lab.plexLibrary(matrix.others.single.id), 'Movies');

      // The first episode is in both libraries, the other four in Anime.
      final bebop = await copy(const MediaKey.tvdb(_bebop));
      // TVDB has its own order, so the fifth session is not number 5.
      final numbers = [
        for (final episode in bebop.episodes!) episode.episodeNumber,
      ];
      expect(numbers, hasLength(5));
      expect(numbers.toSet(), hasLength(5), reason: 'each once');
      expect(numbers, containsAll([1, 2, 3, 4]));
      expect(bebop.others, hasLength(1));
      expect(await lab.plexLibrary(bebop.item!.id), 'Anime');
    });

    test(
      'an episode both Sonarr wait for is one line of the calendar',
      () async {
        final app = await open();
        app.listen(libraryCalendarProvider, (_, _) {});
        final calendar = await app.read(libraryCalendarProvider.future);
        final first = calendar.events.where(
          (event) => event.title == 'Cowboy Bebop' && event.episode == 1,
        );
        expect(first, hasLength(1));
        expect(first.single.sources, hasLength(2));
      },
    );

    test('a server that is off leaves the others whole', () async {
      final app = await open(addresses: {_uhd: 'http://$labHost:7999'});
      final queue = await app.read(servicesQueueProvider.future);
      expect({
        for (final item in queue.items) item.instanceId,
      }, containsAll([_hd, _tv, _anime]));
      expect(queue.items.where((item) => item.instanceId == _uhd), isEmpty);
      // Its download is still SABnzbd's, and says so.
      final dune = queue.items.singleWhere(
        (item) => item.title.startsWith('Dune'),
      );
      expect(dune.service, ServiceKey.sabnzbd);
      expect(queue.coverage.isPartial, isTrue);
      expect(queue.coverage.failed.keys.map((source) => source.instanceId), [
        _uhd,
      ]);
    });
  });

  group('writing', () {
    test('a movie set aside on one is not on the other', () async {
      final app = await open();
      // Number 4: Interstellar there, Pulp Fiction here.
      final result = await app
          .read(radarrServiceForProvider(_uhd))
          .updateMoviesInBulk([4], const ArrBulkEdit(monitored: false));
      expect(result.done, [4]);
      expect((await lab.row(_uhd, 'movie', 4))['monitored'], isFalse);
      expect((await lab.row(_hd, 'movie', 4))['monitored'], isTrue);
    });

    test('a refused release is forgotten where it was refused', () async {
      final app = await open();
      final feed = await app.read(globalBlocklistItemsProvider.future);
      final rows = [
        for (final item in feed.items) (item.instanceId, item.recordId),
      ];
      expect(rows, unorderedEquals([(_hd, 1), (_uhd, 1)]));
      await app
          .read(connectionArrServiceProvider((ServiceType.movies, _uhd)))
          .deleteBlocklistItem(1);
      expect(await lab.records(_uhd, 'blocklist'), isEmpty);
      expect(await lab.records(_hd, 'blocklist'), hasLength(1));
    });

    test('the add form is the one of the server it adds to', () async {
      final app = await open();
      const at = (instanceId: _uhd, service: ServiceKey.radarr);
      app.listen(arrAddFormProvider(at), (_, _) {});
      final form = await _until(
        () => app.read(arrAddFormProvider(at)),
        (form) => !form.isLoading && form.searchingIndexers != null,
      );
      expect(form.profiles.map((profile) => profile.name), [
        '2160p for the projector',
      ]);
      expect(form.rootFolders, ['/media/movies-4k']);
      expect(form.searchingIndexers, 1);

      final radarr = app.read(radarrServiceForProvider(_uhd));
      final arrival = (await radarr.lookupMovies('tmdb:329865')).single;
      final refused = await app
          .read(arrAddFormProvider(at).notifier)
          .submit(RadarrAddRequest(instanceId: _uhd, movie: arrival));
      expect(refused, isNull);

      final there = (await lab.list(
        _uhd,
        'movie',
      )).singleWhere((movie) => movie['tmdbId'] == 329865);
      expect(there['path'], startsWith('/media/movies-4k/'));
      expect(there['monitored'], isTrue);
      // The one of the television was never followed, and still is not.
      expect((await lab.row(_hd, 'movie', 6))['monitored'], isFalse);

      // Search when added, on: SABnzbd got it for the projector.
      final job = await lab.job('Arrival.2016.2160p');
      expect(job['cat'], 'movies-4k');
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a release found on one is taken by it', () async {
      final app = await open();
      final target = const ReleaseSearchTarget.movie(
        movieId: 4,
        label: 'Interstellar',
      ).stampedWith(_uhd);
      final found = await app.read(releaseSearchRunnerProvider)(
        target,
        CancelToken(),
      );
      final titles = [for (final each in found.whereType<Map>()) each['title']];
      expect(titles, everyElement(contains('.2160p.')));
      final release = found.whereType<Map>().singleWhere(
        (each) => each['title'] == 'Interstellar.2014.2160p.BluRay.x265-CUPOLA',
      );
      await app.read(releaseGrabberProvider)(
        target,
        release['guid'] as String,
        release['indexerId'] as int,
      );
      final job = await lab.job('Interstellar.2014.2160p');
      expect(job['cat'], 'movies-4k');
      expect([
        for (final row in await lab.records(_hd, 'history'))
          if (row['eventType'] == 'grabbed') row['sourceTitle'],
      ], isNot(contains(contains('Interstellar'))));
    }, timeout: const Timeout(Duration(minutes: 3)));

    // Called episode 2 outside and 4 inside: Sonarr leaves it to a person, and
    // offers it as the 2 it asked for.
    test('what one could not import goes in on that one', () async {
      final app = await open();
      final flow = app.read(manualImportFlowProvider.notifier);
      app.listen(manualImportFlowProvider, (_, _) {});
      await flow.startBlocked(ServiceKey.sonarr, instanceId: _anime);
      final state = app.read(manualImportFlowProvider);
      expect(state.error, isNull);
      expect(state.blocked!.downloads, hasLength(1));
      final item = state.items.single;
      expect(item.path, contains('/anime/'));
      expect(state.blocked!.needYouPaths, [item.path]);

      final here = await lab.list(_tv, 'episodefile?seriesId=3');
      flow.toggleItem(item, true);
      await flow.confirmImport();
      expect(app.read(manualImportFlowProvider).error, isNull);
      final end = DateTime.now().add(const Duration(minutes: 1));
      while ((await lab.list(_anime, 'episodefile?seriesId=2')).length < 2) {
        if (DateTime.now().isAfter(end)) fail('it never went in');
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      final second = (await lab.list(
        _anime,
        'episode?seriesId=2',
      )).singleWhere((one) => one['absoluteEpisodeNumber'] == 2);
      expect(second['hasFile'], isTrue);
      expect(await lab.list(_tv, 'episodefile?seriesId=3'), here);
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a download dropped on one leaves every other where it is', () async {
      final app = await open();
      final queue = await app.read(servicesQueueProvider.future);
      final champloo = queue.items.singleWhere(
        (item) =>
            item.instanceId == _anime &&
            item.fault != InFlightFault.needsImport,
      );
      final record = (await lab.records(_anime, 'queue')).singleWhere(
        (row) =>
            '${row['downloadId']}'.toLowerCase() ==
            champloo.downloadId!.toLowerCase(),
      );
      await app
          .read(connectionArrServiceProvider((ServiceType.series, _anime)))
          .removeFromQueue(record['id'] as int, removeFromClient: true);
      final names = {for (final job in await lab.jobs()) job['filename']};
      expect(names, isNot(contains(contains('Samurai Champloo'))));
      expect(names, contains(contains('Firefly')));
      expect(names, contains(contains('Dune')));
      expect(names, contains(contains('Inception')));
    });

    test('the lens moves the service pages, and nothing else', () async {
      final app = await open();
      expect(
        (await app.read(radarrServiceProvider).getMovies()).first.title,
        'Fight Club',
      );
      await app
          .read(activeInstancesProvider.notifier)
          .select(ServiceKey.radarr, _uhd);
      expect(
        (await app.read(radarrServiceProvider).getMovies()).first.title,
        'Dune',
      );
      expect(
        (await app.read(radarrServiceForProvider(_hd)).getMovies()).first.title,
        'Fight Club',
      );
      final jobs = await app.read(sabnzbdClientProvider).getQueue();
      expect(jobs.slots, isNotEmpty);
    });

    // Last, since it takes a download away. These servers are told not to
    // look again by themselves, so the search is the app's to ask for.
    test('another download: this one goes, is not picked again, and one is '
        'looked for there alone', () async {
      final app = await open();
      final sonarr = app.read(
        connectionArrServiceProvider((ServiceType.series, _tv)),
      );
      expect(await sonarr.looksAgainByItself(), isFalse);
      final record = (await lab.records(
        _tv,
        'queue',
      )).singleWhere((row) => '${row['title']}'.contains('Firefly'));

      expect(
        await tryAnotherDownload(sonarr, record['id'] as int),
        QueueRetryOutcome.dropped,
      );

      final names = {for (final job in await lab.jobs()) job['filename']};
      expect(names, isNot(contains(contains('Firefly'))));
      expect(
        (await lab.records(_tv, 'blocklist')).map((row) => row['sourceTitle']),
        contains(record['title']),
      );
      Future<Iterable<Object?>> searches(String id) async => [
        for (final command in await lab.list(id, 'command'))
          if (command['name'] == 'EpisodeSearch')
            (command['body'] as Map)['episodeIds'],
      ];
      expect(await searches(_tv), [
        [record['episodeId']],
      ]);
      expect(await searches(_anime), isEmpty);
    });
  });
}

T? _answerOf<T>(MediaConnectionRow<T> row) => switch (row.reading) {
  MediaReadingAnswered(:final answer) => answer.value,
  _ => null,
};

dynamic _movieOf(MediaConnectionRow<MediaRadarrCopy> row) =>
    _answerOf(row)?.movie;

/// The rows of a title's page once every connection has answered.
Future<List<MediaRow>> _rows(ProviderContainer app, MediaKey key) async {
  app.listen(mediaRowsProvider(key), (_, _) {});
  return _until(
    () => app.read(mediaRowsProvider(key)),
    (rows) =>
        rows.isNotEmpty &&
        rows.whereType<MediaConnectionRow<Object?>>().every(
          (row) => row.reading is! MediaReadingWaiting,
        ),
  );
}

Future<T> _until<T>(T Function() read, bool Function(T value) ready) async {
  final end = DateTime.now().add(const Duration(seconds: 40));
  while (true) {
    final value = read();
    if (ready(value)) return value;
    if (DateTime.now().isAfter(end)) fail('never ready: $value');
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

/// The house, asked directly: what a write did is never read through the app.
class _Lab {
  _Lab() {
    final path = Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE'] ?? '';
    final file = File(path);
    if (path.isEmpty || !file.existsSync()) {
      fail('run it with test/e2e/testlab/testlab.py --house double e2e');
    }
    const prefix = 'CUPOLA_TESTLAB_';
    for (final line in file.readAsLinesSync()) {
      if (!line.startsWith(prefix) || !line.contains('=')) continue;
      _keys[line.substring(prefix.length, line.indexOf('='))] = line.substring(
        line.indexOf('=') + 1,
      );
    }
  }

  final Map<String, String> _keys = {};

  static const _connections = [
    (_hd, ServiceKey.radarr, '', 7878, 'RADARR'),
    (_uhd, ServiceKey.radarr, '4K', 7879, 'RADARR_4K'),
    (_tv, ServiceKey.sonarr, '', 8989, 'SONARR'),
    (_anime, ServiceKey.sonarr, 'Anime', 8990, 'SONARR_ANIME'),
    ('sabnzbd', ServiceKey.sabnzbd, '', 8080, 'SABNZBD'),
    ('plex', ServiceKey.plex, '', 32400, 'PLEX'),
  ];

  SettingsModel settings({Map<String, String> addresses = const {}}) {
    var settings = const SettingsModel();
    for (final (id, service, label, port, key) in _connections) {
      settings = settings.copyWithInstance(
        ServiceInstance(
          id: id,
          service: service,
          label: label,
          url: addresses[id] ?? 'http://$labHost:$port',
          credential: _keys['${key}_API_KEY']!,
        ),
      );
    }
    return settings;
  }

  Future<dynamic> _ask(String id, String path) async {
    final (_, _, _, port, key) = _connections.firstWhere((one) => one.$1 == id);
    final client = ApiClient(
      baseUrl: 'http://$labHost:$port',
      apiKey: _keys['${key}_API_KEY']!,
    );
    try {
      return (await client.get('/api/v3/$path')).data;
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> row(String id, String what, int number) async =>
      (await _ask(id, '$what/$number')) as Map<String, dynamic>;

  Future<List<Map<String, dynamic>>> list(String id, String what) async =>
      ((await _ask(id, what)) as List).cast<Map<String, dynamic>>();

  Future<List<Map<String, dynamic>>> records(String id, String what) async =>
      (((await _ask(id, '$what?pageSize=200')) as Map)['records'] as List)
          .cast<Map<String, dynamic>>();

  /// The library Plex keeps the item [ratingKey] in.
  Future<String?> plexLibrary(String ratingKey) async {
    final response = await Dio().get<Map<String, dynamic>>(
      'http://$labHost:32400/library/metadata/$ratingKey',
      options: Options(
        headers: {
          'X-Plex-Token': _keys['PLEX_API_KEY'],
          'Accept': 'application/json',
        },
      ),
    );
    final container = response.data!['MediaContainer'] as Map;
    return container['librarySectionTitle'] as String?;
  }

  Future<List<Map<String, dynamic>>> jobs() async {
    final response = await Dio().get<Map<String, dynamic>>(
      'http://$labHost:8080/api',
      queryParameters: {
        'mode': 'queue',
        'output': 'json',
        'limit': 100,
        'apikey': _keys['SABNZBD_API_KEY'],
      },
    );
    return ((response.data!['queue'] as Map)['slots'] as List)
        .cast<Map<String, dynamic>>();
  }

  /// SABnzbd's job whose name starts with [name], once it has one.
  Future<Map<String, dynamic>> job(String name) async {
    final end = DateTime.now().add(const Duration(minutes: 1));
    while (true) {
      for (final job in await jobs()) {
        if ('${job['filename']}'.startsWith(name)) return job;
      }
      if (DateTime.now().isAfter(end)) fail('SABnzbd was never given $name');
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }
}
