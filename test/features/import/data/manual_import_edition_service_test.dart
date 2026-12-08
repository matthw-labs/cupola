import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/fake_api_client.dart';

Map<String, dynamic> _albumFixture() =>
    jsonDecode(
          File(
            'test/fixtures/lidarr/album_with_releases.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

List<dynamic> _replyFixture() =>
    jsonDecode(
          File(
            'test/fixtures/lidarr/manualimport_reprocess.json',
          ).readAsStringSync(),
        )
        as List<dynamic>;

/// Answers the scan and the album list, and records what it was asked.
class _Lidarr extends FakeApiClient {
  _Lidarr({required this.scan, required this.albums});

  final List<dynamic> scan;
  final List<dynamic> albums;
  final gets = <String>[];

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    gets.add(path);
    final data = path.endsWith('/manualimport')
        ? scan
        : path.endsWith('/album')
        ? albums
        : const <dynamic>[];
    return Response(
      data: data,
      requestOptions: RequestOptions(path: path),
    );
  }
}

Map<String, dynamic> _scanned({
  required int id,
  required String path,
  required bool refused,
}) {
  return {
    'id': id,
    'path': path,
    'name': '$id',
    'size': 1,
    'artist': {'id': 7, 'artistName': 'Linkin Park'},
    // The scan's album map, as Lidarr may send it: without its releases.
    'album': {'id': 9, 'title': 'Meteora'},
    'albumReleaseId': 11,
    'tracks': refused
        ? <dynamic>[]
        : [
            {'id': 1000 + id, 'title': 'Track', 'trackNumber': id},
          ],
    'rejections': refused
        ? [
            {'reason': 'Unable to determine track', 'type': 'permanent'},
          ]
        : <dynamic>[],
  };
}

void main() {
  group('the re-check POST', () {
    test('posts one entry per file to the manual import route', () async {
      final client = FakeApiClient()..postResponseData = _replyFixture();
      final service = ManualImportService(
        client: client,
        service: ServiceKey.lidarr,
      );
      final files = [
        ManualImportItem.fromJson(
          _scanned(
            id: 301,
            path: '/mnt/Downloads/Meteora/301.flac',
            refused: true,
          ),
        ),
        ManualImportItem.fromJson(
          _scanned(
            id: 302,
            path: '/mnt/Downloads/Meteora/302.flac',
            refused: true,
          ),
        ),
      ];
      final token = CancelToken();

      final answers = await service.recheckAlbumRelease(
        files,
        albumReleaseId: 12,
        cancelToken: token,
      );

      expect(client.lastPostPath, '/api/v1/manualimport');
      final body = client.lastPostData as List<dynamic>;
      expect(body, hasLength(2));
      final first = body.first as Map<String, dynamic>;
      expect(first['id'], 301);
      expect(first['albumReleaseId'], 12);
      expect(first['trackIds'], isEmpty);
      expect(first['disableReleaseSwitching'], isTrue);
      expect(client.lastPostCancelToken, same(token));
      expect(client.lastPostReceiveTimeout, isNotNull);

      // The reply is read as the item array it is.
      expect(answers, hasLength(4));
      expect(answers.first.tracks, isNotEmpty);
    });

    test('is Lidarr only', () {
      final service = ManualImportService(
        client: FakeApiClient(),
        service: ServiceKey.radarr,
      );
      expect(
        service.recheckAlbumRelease(const [], albumReleaseId: 1),
        throwsArgumentError,
      );
    });
  });

  group('the releases of a refused album', () {
    test(
      'are read from the album list when the scan did not carry them',
      () async {
        final client = _Lidarr(
          scan: [
            _scanned(
              id: 303,
              path: '/mnt/Downloads/Meteora/303.flac',
              refused: true,
            ),
            _scanned(
              id: 301,
              path: '/mnt/Downloads/Meteora/301.flac',
              refused: false,
            ),
          ],
          albums: [_albumFixture()],
        );
        final service = ManualImportService(
          client: client,
          service: ServiceKey.lidarr,
        );

        final items = await service.getManualImportItems(
          folder: '/mnt/Downloads/Meteora',
        );

        final refused = items.firstWhere((item) => item.id == 303);
        final matched = items.firstWhere((item) => item.id == 301);
        expect(refused.albumReleases, hasLength(5));
        // Every file of the album gets the same releases, so the edition the
        // Review names reads from any row; the list is asked once per artist.
        expect(matched.albumReleases, hasLength(5));
        expect(
          client.gets.where((path) => path.endsWith('/album')),
          hasLength(1),
        );
      },
    );

    test(
      'a scan that names no refused file asks the list for nothing',
      () async {
        final client = _Lidarr(
          scan: [
            _scanned(
              id: 301,
              path: '/mnt/Downloads/Meteora/301.flac',
              refused: false,
            ),
          ],
          albums: [_albumFixture()],
        );
        final service = ManualImportService(
          client: client,
          service: ServiceKey.lidarr,
        );

        await service.getManualImportItems(folder: '/mnt/Downloads/Meteora');

        expect(client.gets.where((path) => path.endsWith('/album')), isEmpty);
      },
    );
  });
}
