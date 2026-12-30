import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/features/activity/data/queue_retry.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';

import '../../../test_helpers/fake_api_client.dart';

/// An \*arr that keeps its queue: [refuses] answers a removal from the client
/// that way, before anything is blocklisted, as the four do.
class _Arr extends FakeApiClient {
  _Arr(
    this.rows, {
    this.looksAgain = true,
    this.refuses,
    this.searchFails = false,
    this.episodes = const [],
  });

  List<Map<String, dynamic>> rows;
  final bool? looksAgain;
  final DioException? refuses;
  final bool searchFails;
  final List<Map<String, dynamic>> episodes;

  final deletes = <Map<String, dynamic>>[];
  final commands = <Object?>[];

  Response<dynamic> _ok(String path, Object? data) => Response(
    requestOptions: RequestOptions(path: path),
    data: data,
    statusCode: 200,
  );

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    if (path.endsWith('/config/downloadclient')) {
      if (looksAgain == null) throw _answered(500);
      return _ok(path, {'autoRedownloadFailed': looksAgain});
    }
    if (path.endsWith('/episode')) return _ok(path, episodes);
    return _ok(path, {'totalRecords': rows.length, 'records': rows});
  }

  @override
  Future<Response<dynamic>> delete(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
  }) async {
    deletes.add(queryParameters!);
    if (refuses != null && queryParameters['removeFromClient'] == true) {
      throw refuses!;
    }
    return _ok(path, const {});
  }

  @override
  Future<Response<dynamic>> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) async {
    commands.add(data);
    if (searchFails) throw _answered(503);
    return _ok(path, const {});
  }
}

DioException _answered(int status) {
  final request = RequestOptions(path: '/queue/50');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: request, statusCode: status),
  );
}

DioException _silent() => DioException(
  requestOptions: RequestOptions(path: '/queue/50'),
  type: DioExceptionType.receiveTimeout,
);

const _movie = {'id': 50, 'downloadId': 'ABC', 'movieId': 7};
const _drop = {'removeFromClient': true, 'blocklist': true};
const _keep = {'removeFromClient': false, 'blocklist': true};

void main() {
  test('a client that lets go: one removal, and the search is the '
      "server's", () async {
    final arr = _Arr([_movie]);

    expect(
      await tryAnotherDownload(RadarrService(arr), 50),
      QueueRetryOutcome.dropped,
    );
    expect(arr.deletes, [_drop]);
    expect(arr.commands, isEmpty);
  });

  test('a client that refuses keeps the download, and the release is '
      'blocklisted all the same', () async {
    for (final status in [500, 400]) {
      final arr = _Arr([_movie], refuses: _answered(status));

      expect(
        await tryAnotherDownload(RadarrService(arr), 50),
        QueueRetryOutcome.keptByClient,
      );
      expect(arr.deletes, [_drop, _keep]);
      expect(arr.commands, isEmpty);
    }
  });

  test('a failure that is not the client refusing is said, and nothing more '
      'is sent', () async {
    for (final failure in [
      _answered(401),
      _answered(404),
      _answered(502),
      _silent(),
    ]) {
      final arr = _Arr([_movie], refuses: failure);

      await expectLater(
        tryAnotherDownload(RadarrService(arr), 50),
        throwsA(same(failure)),
      );
      expect(arr.deletes, [_drop]);
    }
  });

  test('a client that is off refused nothing, and a download that left the '
      'queue has nothing to blocklist', () async {
    for (final rows in [
      [
        {..._movie, 'status': 'downloadClientUnavailable'},
      ],
      <Map<String, dynamic>>[],
    ]) {
      final failure = _answered(500);
      final arr = _Arr(rows, refuses: failure);

      await expectLater(
        tryAnotherDownload(RadarrService(arr), 50),
        throwsA(same(failure)),
      );
      expect(arr.deletes, [_drop]);
    }
  });

  test('a server that does not say how it is set is left to look by '
      'itself', () async {
    final arr = _Arr([_movie], looksAgain: null);

    await tryAnotherDownload(RadarrService(arr), 50);

    expect(arr.deletes, [_drop]);
    expect(arr.commands, isEmpty);
  });

  group('a server told not to look again is asked for the search', () {
    const skip = {..._drop, 'skipRedownload': true};

    Future<Object?> searched(
      ArrActivityMixin Function(_Arr arr) service,
      List<Map<String, dynamic>> rows, {
      List<Map<String, dynamic>> episodes = const [],
    }) async {
      final arr = _Arr(rows, looksAgain: false, episodes: episodes);
      await tryAnotherDownload(service(arr), 50);
      expect(arr.deletes, [skip]);
      return arr.commands.single;
    }

    test('for the movie, the albums or the books of that download', () async {
      expect(
        await searched(RadarrService.new, [
          _movie,
          {'id': 51, 'downloadId': 'other', 'movieId': 9},
        ]),
        {
          'name': 'MoviesSearch',
          'movieIds': [7],
        },
      );
      expect(
        await searched(LidarrService.new, [
          {'id': 50, 'downloadId': 'ABC', 'albumId': 4},
        ]),
        {
          'name': 'AlbumSearch',
          'albumIds': [4],
        },
      );
      expect(
        await searched(ReadarrService.new, [
          {'id': 50, 'downloadId': 'ABC', 'bookId': 3},
        ]),
        {
          'name': 'BookSearch',
          'bookIds': [3],
        },
      );
    });

    const pack = [
      {'id': 50, 'downloadId': 'ABC', 'seriesId': 1, 'episodeId': 3},
      {'id': 51, 'downloadId': 'abc', 'seriesId': 1, 'episodeId': 2},
      {'id': 52, 'downloadId': 'other', 'seriesId': 1, 'episodeId': 4},
    ];
    Map<String, dynamic> episode(int id, int season) => {
      'id': id,
      'seriesId': 1,
      'seasonNumber': season,
      'episodeNumber': id,
      'title': 'Episode $id',
    };

    test('for the episodes, when they are part of a season', () async {
      expect(
        await searched(
          SonarrService.new,
          pack,
          episodes: [episode(2, 1), episode(3, 1), episode(4, 1)],
        ),
        {
          'name': 'EpisodeSearch',
          'episodeIds': [2, 3],
        },
      );
    });

    test('for the season, when they are all of it', () async {
      expect(
        await searched(
          SonarrService.new,
          pack,
          episodes: [episode(2, 1), episode(3, 1), episode(4, 2)],
        ),
        {'name': 'SeasonSearch', 'seriesId': 1, 'seasonNumber': 1},
      );
    });

    test('also when the client kept the download', () async {
      final arr = _Arr([_movie], looksAgain: false, refuses: _answered(500));

      expect(
        await tryAnotherDownload(RadarrService(arr), 50),
        QueueRetryOutcome.keptByClient,
      );
      expect(arr.deletes, [
        skip,
        {..._keep, 'skipRedownload': true},
      ]);
      expect(arr.commands, hasLength(1));
    });

    test('and a search that does not start is not a download that '
        'stayed', () async {
      final arr = _Arr([_movie], looksAgain: false, searchFails: true);

      await expectLater(
        tryAnotherDownload(RadarrService(arr), 50),
        throwsA(
          isA<QueueRetrySearchFailed>()
              .having((e) => e.outcome, 'outcome', QueueRetryOutcome.dropped)
              .having((e) => e.failureCause, 'cause', isA<DioException>()),
        ),
      );
      expect(arr.deletes, hasLength(1));
    });
  });
}
