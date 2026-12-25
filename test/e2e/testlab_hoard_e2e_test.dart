@Tags(['e2e'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/status/arr_queue_snapshot.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/movies/domain/radarr_status.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_client.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/series/domain/sonarr_status.dart';
import 'package:cupola/features/services/domain/in_flight.dart';

import '../test_helpers/testlab_host.dart';

/// The app in front of a library nobody ever cleaned: the `hoard` house of the
/// testlab (`test/e2e/testlab/hoard.py`), which this runs in by
/// `testlab.py --house hoard e2e`.
///
/// What a small library cannot show: that a long list is read to its end or
/// said to be cut, that a name comes back as it was written whatever its
/// script, and that of hundreds of downloads only the ones that need a hand
/// are called a fault.
void main() {
  final lab = _credentials();
  late RadarrService radarr;
  late SonarrService sonarr;

  setUp(() {
    ApiClient client(int port, String key) {
      final client = ApiClient(
        baseUrl: 'http://$labHost:$port',
        apiKey: lab['${key}_API_KEY']!,
      );
      addTearDown(client.close);
      return client;
    }

    radarr = RadarrService(client(7878, 'RADARR'));
    sonarr = SonarrService(client(8989, 'SONARR'));
  });

  test('five thousand movies, each with the name it was given', () async {
    final movies = await _timed('the movies', radarr.getMoviesOrThrow);
    expect(movies, hasLength(5000));
    final titles = {for (final movie in movies) movie.title};
    for (final title in [
      'Donaudampfschifffahrtsgesellschaftskapitänswitwenrentenauszahlungsstelle',
      'الطريق الطويل إلى المدينة التي لم يعد يذكرها أحد',
      "בית מספר 7 (Director's Cut) והגן האבוד",
      '👩‍👩‍👧‍👦 Family Night 🎬🍿',
      '<b>Bold</b> & "Quoted" \'Movie\' \\ 100% / Half',
      'M',
      '?',
      'null',
    ]) {
      expect(titles, contains(title));
    }
    expect(titles.any((title) => title.length > 250), isTrue);
  });

  test('eight hundred series, and a season of 1,150 episodes', () async {
    final series = await _timed('the series', sonarr.getSeriesOrThrow);
    expect(series, hasLength(800));
    final endless = series.singleWhere((one) => one.title == '終わらない航海');
    final episodes = await _timed(
      'its episodes',
      () => sonarr.getEpisodes(endless.id),
    );
    expect(episodes, hasLength(1190));
    final daily = series.singleWhere((one) => one.title.startsWith('Tonight'));
    expect(await sonarr.getEpisodes(daily.id), hasLength(greaterThan(4000)));
  });

  test('Missing is the number each arr gives its own Wanted', () async {
    final movies = await radarr.getMoviesOrThrow();
    expect(
      radarrMissingCount(movies),
      (await radarr.getMissingPage(pageSize: 1)).total,
    );
    // Not the same thing as a movie with no file, in a library like this.
    expect(
      movies.where((movie) => movie.monitored && !movie.hasFile).length,
      greaterThan(radarrMissingCount(movies)),
    );
    final series = await sonarr.getSeriesOrThrow();
    expect(series.where((show) => !show.monitored), isNotEmpty);
    expect(
      sonarrMissingEpisodes(series),
      (await sonarr.getMissingPage(pageSize: 1)).total,
    );
  });

  // More than fifty pages of 250, where the app used to stop.
  test(
    'twenty thousand missing episodes, whole and with their series',
    () async {
      final page = await _timed('the missing', sonarr.getAllMissingPage);
      expect(page.total, greaterThan(12500));
      expect(page.cutShort, isFalse);
      expect(page.records, hasLength(page.total!));
      for (final row in page.recordMaps) {
        expect((row['series'] as Map)['id'], row['seriesId']);
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  // Just started, an arr knows only what it held back: it asks its client for
  // the rest in the first minute.
  Future<void> queues() async {
    for (final read in [radarr.getQueuePage, sonarr.getQueuePage]) {
      final end = DateTime.now().add(const Duration(minutes: 2));
      while ((await read()).recordMaps
              .where((row) => row['status'] == 'completed')
              .length <
          12) {
        if (DateTime.now().isAfter(end)) fail('a queue was never read');
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
  }

  test('the queues are read whole', () async {
    await queues();
    for (final (name, read, least) in [
      ('the queue of the movies', radarr.getQueuePage, 200),
      ('the queue of the series', sonarr.getQueuePage, 400),
    ]) {
      final page = await _timed(name, read);
      expect(page.cutShort, isFalse);
      expect(page.total, greaterThan(least));
      expect(page.records, hasLength(page.total!));
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  // Three of them are complete and named like two titles of the library: the
  // arr will not choose, and says so with the state of a download under way.
  test('of hundreds of downloads, the ones to import by hand', () async {
    await queues();
    for (final read in [radarr.getQueuePage, sonarr.getQueuePage]) {
      final faults = [
        for (final row in (await read()).recordMaps)
          if (arrQueueFault(row) case final fault?) (fault, row),
      ];
      final byHand = [
        for (final (fault, row) in faults)
          if (fault == InFlightFault.needsImport) row,
      ];
      expect(byHand, hasLength(12));
      expect(byHand.map((row) => row['status']).toSet(), {'completed'});
      expect(
        byHand.map((row) => row['trackedDownloadState']),
        contains('downloading'),
      );
      // The rest, if any, are torrents with nobody to ask.
      expect(
        {for (final (fault, _) in faults) fault}
          ..remove(InFlightFault.needsImport),
        anyOf(isEmpty, {InFlightFault.stalled}),
      );
    }
  });

  // Issue 15: a release the delay profile holds back was called a download
  // that needs you.
  test('a release held back on purpose waits, and is no fault', () async {
    for (final read in [radarr.getQueuePage, sonarr.getQueuePage]) {
      final held = (await read()).recordMaps
          .where((row) => row['status'] == 'delay')
          .toList();
      expect(held, hasLength(25));
      for (final row in held) {
        final entry = ArrQueueEntry.fromQueueItem(row)!;
        expect(entry.pipeline, MediaPipeline.queued);
        expect(entry.severity, ArrQueueSeverity.ok);
      }
    }
  });

  // Issue 13: the episodes Sonarr calls TBA counted as missing.
  test('an episode with no date is not a missing one', () async {
    final series = await sonarr.getSeriesOrThrow();
    var undated = 0;
    for (final one
        in series.where((one) => one.status == 'continuing').take(40)) {
      for (final episode in await sonarr.getEpisodes(one.id)) {
        if (episode.airDate != null) continue;
        undated++;
        expect(
          sonarrEpisodeAvailability(episode),
          MediaAvailability.unavailable,
        );
      }
    }
    expect(undated, greaterThan(50));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('hundreds of torrents in one read', () async {
    final client = QbittorrentClient(
      url: 'http://$labHost:8080',
      username: lab['QBITTORRENT_USERNAME'],
      password: lab['QBITTORRENT_PASSWORD'],
    );
    addTearDown(client.close);
    final data = await _timed(
      'the torrents',
      QbittorrentService(client).mainData,
    );
    expect(data.torrents, hasLength(454));
  });
}

/// What [read] answers, with how long it took: a number to compare between two
/// runs, never a limit, since the machine it runs on is anybody's.
Future<T> _timed<T>(String what, Future<T> Function() read) async {
  final clock = Stopwatch()..start();
  final answer = await read();
  // ignore: avoid_print
  print('$what: ${clock.elapsedMilliseconds} ms');
  return answer;
}

Map<String, String> _credentials() {
  final path = Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE'] ?? '';
  final file = File(path);
  if (path.isEmpty || !file.existsSync()) {
    fail('run it with test/e2e/testlab/testlab.py --house hoard e2e');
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
