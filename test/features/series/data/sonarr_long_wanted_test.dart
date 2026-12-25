import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';

/// A Sonarr with [missing] episodes of two series that share their name.
class _Backlog extends ApiClient {
  _Backlog(this.missing) : super(baseUrl: 'http://sonarr', apiKey: 'key');

  final int missing;
  final asked = <String>[];

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    final query = queryParameters ?? const {};
    asked.add(
      path.endsWith('/series')
          ? 'series'
          : 'page ${query['page']} of ${query['pageSize']}'
                '${query['includeSeries'] == true ? ', series in each' : ''}',
    );
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: path.endsWith('/series')
          ? [
              for (final id in [1, 2]) {'id': id, 'title': 'The Paper Orchard'},
            ]
          : _page(query['page'] as int, query['pageSize'] as int, query),
    );
  }

  Map<String, dynamic> _page(int page, int size, Map<String, dynamic> query) {
    final from = (page - 1) * size;
    return {
      'page': page,
      'pageSize': size,
      'totalRecords': missing,
      'records': [
        for (var id = from; id < missing && id < from + size; id++)
          {
            'id': id,
            'seriesId': id % 2 + 1,
            if (query['includeSeries'] == true)
              'series': {'id': id % 2 + 1, 'title': 'The Paper Orchard'},
          },
      ],
    };
  }
}

void main() {
  test('a short list is one request, with its series in it', () async {
    final sonarr = _Backlog(40);
    final page = await SonarrService(sonarr).getAllMissingPage();
    expect(page.records, hasLength(40));
    expect(sonarr.asked, ['page 1 of 1000, series in each']);
  });

  test('a long one is read whole, and each series once', () async {
    final sonarr = _Backlog(13250);
    final page = await SonarrService(sonarr).getAllMissingPage();
    expect(page.cutShort, isFalse);
    expect(page.records, hasLength(13250));
    expect(
      page.records.map((row) => (row as Map)['id']).toSet(),
      hasLength(13250),
    );
    for (final row in page.recordMaps) {
      expect((row['series'] as Map)['id'], row['seriesId']);
    }
    expect(sonarr.asked.where((ask) => ask == 'series'), hasLength(1));
    expect(
      sonarr.asked.where((ask) => ask.endsWith('series in each')),
      hasLength(1),
    );
  });

  test('a reader that wants no series is given none', () async {
    final sonarr = _Backlog(2400);
    final page = await SonarrService(
      sonarr,
    ).getAllMissingPage(queryParameters: const {'includeSeries': false});
    expect(page.records, hasLength(2400));
    expect(sonarr.asked, isNot(contains('series')));
  });
}
