/// What the app does for a release that lacks what today's has: read off the
/// real Radarr 4.7.5 and Sonarr 3.0.10 of the testlab's `old` house
/// (`test/e2e/testlab_old_versions_e2e_test.dart`), and held here without it.
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/movies/domain/models/radarr_movie.dart';
import 'package:cupola/features/movies/domain/radarr_status.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/series/domain/models/sonarr_series.dart';

import '../test_helpers/fake_api_client.dart';

DioException _refused(int status, [Object? body]) {
  final request = RequestOptions(path: '/api');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: request, statusCode: status, data: body),
  );
}

/// A Radarr before 5: no wanted lists, and [library] with all they say in it.
class _RadarrFour extends FakeApiClient {
  _RadarrFour(this.library, {this.status = 404});

  final Object? library;
  final int status;

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    if (path.contains('/wanted/')) throw _refused(status);
    if (library == null) throw _refused(404);
    return Response(
      requestOptions: RequestOptions(path: path),
      data: library,
    );
  }
}

/// A Sonarr 3, which files a series under a language profile too.
class _SonarrThree extends FakeApiClient {
  _SonarrThree({this.profiles = const [], this.refusal});

  final List<Object?> profiles;

  /// What it refuses with, when it is not the language profile.
  final Object? refusal;
  final posted = <Map<String, dynamic>>[];

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    expect(path, '/api/v3/languageprofile');
    return Response(
      requestOptions: RequestOptions(path: path),
      data: profiles,
    );
  }

  @override
  Future<Response<dynamic>> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) async {
    final body = data as Map<String, dynamic>;
    posted.add(body);
    if (refusal != null) throw _refused(400, refusal);
    if (body['languageProfileId'] == null) {
      throw _refused(400, [
        {
          'propertyName': 'LanguageProfileId',
          'errorMessage': 'Language profile does not exist',
        },
      ]);
    }
    return Response(
      requestOptions: RequestOptions(path: path),
      data: {'id': 7, 'title': body['title']},
    );
  }
}

const _series = SonarrSeries(
  id: 0,
  title: 'Severance',
  sortTitle: 'severance',
  titleSlug: 'severance',
  status: 'continuing',
  monitored: false,
  year: 2022,
  images: [],
  tvdbId: 371980,
  runtime: 50,
  genres: [],
  seasons: [],
);

void main() {
  group('Radarr before 5, whose wanted lists are not there', () {
    final library = [
      {'id': 1, 'monitored': true, 'year': 1999, 'hasFile': false},
      // Announced and not out: Radarr 5 lists it, and so does the figure.
      {
        'id': 2,
        'monitored': true,
        'year': 2027,
        'isAvailable': false,
        'hasFile': false,
      },
      // Of no known year, and not looked for: neither is missing.
      {'id': 3, 'monitored': true, 'year': 0, 'hasFile': false},
      {'id': 4, 'monitored': false, 'year': 1999, 'hasFile': false},
      {
        'id': 5,
        'monitored': true,
        'isAvailable': true,
        'hasFile': true,
        'movieFile': {'qualityCutoffNotMet': true},
      },
      {
        'id': 6,
        'monitored': true,
        'isAvailable': true,
        'hasFile': true,
        'movieFile': {'qualityCutoffNotMet': false},
      },
    ];
    List<Object?> ids(List<dynamic> records) => [
      for (final record in records) (record as Map)['id'],
    ];

    test('are read from its library, page by page or whole', () async {
      final radarr = RadarrService(_RadarrFour(library));
      expect(ids(await radarr.getAllMissing()), [1, 2]);
      expect(
        radarrMissingCount([
          for (final movie in library) RadarrMovie.fromJson(movie),
        ]),
        2,
        reason: 'the figure and the list are one count',
      );
      expect(ids(await radarr.getAllCutoff()), [5]);
      expect((await radarr.getCutoffPage(pageSize: 1)).total, 1);
      final second = await radarr.getMissingPage(page: 2, pageSize: 1);
      expect(second.total, 2);
      expect(ids(second.records), [2]);
    });

    test('a wrong address stays a wrong address', () async {
      await expectLater(
        RadarrService(_RadarrFour(null)).getMissingPage(),
        throwsA(isA<DioException>()),
      );
    });

    test('a refusal is not an old release', () async {
      await expectLater(
        RadarrService(_RadarrFour(library, status: 401)).getAllMissing(),
        throwsA(isA<DioException>()),
      );
    });
  });

  test(
    'Sonarr 3 reads a history event by its number, never by its name',
    () async {
      final client = FakeApiClient()..getResponseData = const <Object?>[];
      final sonarr = SonarrService(client);
      for (final (name, number) in [
        ('downloadFolderImported', 3),
        ('downloadFailed', 4),
      ]) {
        await sonarr.getHistorySince(
          DateTime(2026),
          queryParameters: {'eventType': name, 'includeSeries': true},
        );
        expect(client.lastGetQueryParameters?['eventType'], number);
        expect(client.lastGetQueryParameters?['includeSeries'], isTrue);
      }
    },
  );

  group('Sonarr 3, which wants a language profile', () {
    Future<SonarrSeries> add(_SonarrThree client) => SonarrService(
      client,
    ).addSeries(_series, qualityProfileId: 1, rootFolderPath: '/data/tv');

    test('is asked again with its first one', () async {
      final client = _SonarrThree(
        profiles: [
          {'id': 3, 'name': 'English'},
          {'id': 4, 'name': 'Any'},
        ],
      );
      expect((await add(client)).id, 7);
      expect(
        [for (final body in client.posted) body['languageProfileId']],
        [null, 3],
      );
    });

    test('with none to give, its refusal stands', () async {
      final client = _SonarrThree();
      await expectLater(add(client), throwsA(isA<DioException>()));
      expect(client.posted, hasLength(1));
    });

    test('any other refusal is not asked twice', () async {
      final client = _SonarrThree(
        profiles: [
          {'id': 3, 'name': 'English'},
        ],
        refusal: [
          {'propertyName': 'TvdbId', 'errorMessage': 'Already added'},
        ],
      );
      await expectLater(add(client), throwsA(isA<DioException>()));
      expect(client.posted, hasLength(1));
    });
  });
}
