import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/fake_api_client.dart';

const _album = '/music/Linkin Park/From Zero';

/// A Lidarr scan answer: `manualimport` returns [scan], `trackfile` answers
/// from [trackFiles] (or fails with [failTrackFiles]).
class _RoutedClient extends FakeApiClient {
  _RoutedClient({
    required this.scan,
    this.trackFiles = const [],
    this.failTrackFiles = false,
  });

  final List<dynamic> scan;
  final List<Map<String, dynamic>> trackFiles;
  final bool failTrackFiles;

  final List<String> paths = [];
  final List<Map<String, dynamic>?> trackFileQueries = [];

  /// When true, trackfile and album reads wait a little, so a test can count
  /// how many were in flight at once.
  bool slowReads = false;
  int activeTrackFiles = 0;
  int maxActiveTrackFiles = 0;
  int activeAlbums = 0;
  int maxActiveAlbums = 0;

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    paths.add(path);
    if (path.endsWith('/trackfile')) {
      trackFileQueries.add(queryParameters);
      if (slowReads) {
        activeTrackFiles++;
        if (activeTrackFiles > maxActiveTrackFiles) {
          maxActiveTrackFiles = activeTrackFiles;
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
        activeTrackFiles--;
      }
      if (failTrackFiles) {
        throw DioException(
          requestOptions: RequestOptions(path: path),
          message: 'trackfile lookup refused',
        );
      }
      final ids = (queryParameters!['trackFileIds'] as ListParam<int>).value;
      return Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        data: [
          for (final file in trackFiles)
            if (ids.contains(file['id'])) file,
        ],
      );
    }
    if (path.endsWith('/album')) {
      if (slowReads) {
        activeAlbums++;
        if (activeAlbums > maxActiveAlbums) maxActiveAlbums = activeAlbums;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        activeAlbums--;
      }
      return Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        data: [
          {
            'id': 9,
            'title': 'From Zero',
            'releases': [
              {'id': 12},
            ],
          },
        ],
      );
    }
    if (path.endsWith('/manualimport')) {
      return Response<dynamic>(
        requestOptions: RequestOptions(path: path),
        data: scan,
      );
    }
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      data: path.endsWith('/filesystem')
          ? {'parent': null, 'directories': <dynamic>[], 'files': <dynamic>[]}
          : <dynamic>[],
    );
  }

  List<String> get trackFilePaths =>
      paths.where((path) => path.endsWith('/trackfile')).toList();
}

Map<String, dynamic> _lidarrItem({
  required String path,
  required List<int> trackFileIds,
  String? artistPath = '/music/Linkin Park',
  int artistId = 7,
  bool rejected = false,
}) {
  return {
    'id': 1,
    'path': path,
    'name': path.split('/').last,
    'artist': {
      'id': artistId,
      'artistName': 'Linkin Park',
      'path': ?artistPath,
    },
    'album': {'id': 9, 'title': 'From Zero'},
    'tracks': [
      for (var i = 0; i < trackFileIds.length; i++)
        {'id': 100 + i, 'title': 'Track $i', 'trackFileId': trackFileIds[i]},
    ],
    if (rejected)
      'rejections': [
        {'reason': 'Unable to determine track', 'type': 'permanent'},
      ],
  };
}

Map<String, dynamic> _libraryFile(int id, String path) => {
  'id': id,
  'path': path,
};

Future<List<ManualImportItem>> _scan(_RoutedClient client, ServiceKey service) {
  return ManualImportService(
    client: client,
    service: service,
  ).getManualImportItems(folder: '/mnt/Music/Library/Linkin Park/From Zero');
}

void main() {
  group('ManualImportService Lidarr library files', () {
    test('a scanned file whose path is its own track file is already '
        'imported', () async {
      final client = _RoutedClient(
        scan: [
          _lidarrItem(path: '$_album/01.flac', trackFileIds: [5]),
        ],
        trackFiles: [_libraryFile(5, '$_album/01.flac')],
      );

      final items = await _scan(client, ServiceKey.lidarr);

      expect(items.single.trackFileId, 5);
      expect(items.single.isAlreadyImported, isTrue);
      expect(items.single.isSelectable, isFalse);
    });

    test('a file in a download folder whose tracks point at another file is '
        'a real import (an upgrade)', () async {
      final client = _RoutedClient(
        scan: [
          _lidarrItem(
            path: '/downloads/complete/Better Rip/01.flac',
            trackFileIds: [5],
          ),
        ],
        trackFiles: [_libraryFile(5, '$_album/01.flac')],
      );

      final items = await _scan(client, ServiceKey.lidarr);

      expect(items.single.trackFileId, isNull);
      expect(items.single.isAlreadyImported, isFalse);
      expect(items.single.isReadyForImportFor(ServiceKey.lidarr), isTrue);
    });

    test('no track holding a file makes no trackfile request', () async {
      final client = _RoutedClient(
        scan: [
          _lidarrItem(path: '/downloads/a.flac', trackFileIds: [0]),
        ],
      );

      final items = await _scan(client, ServiceKey.lidarr);

      expect(client.trackFilePaths, isEmpty);
      expect(items.single.isAlreadyImported, isFalse);
    });

    test(
      'trackfile ids go out as repeated keys, in chunks of at most 100',
      () async {
        final ids = [for (var i = 1; i <= 250; i++) i];
        final client = _RoutedClient(
          scan: [_lidarrItem(path: '$_album/01.flac', trackFileIds: ids)],
        );

        await _scan(client, ServiceKey.lidarr);

        expect(client.trackFilePaths, hasLength(3));
        final sizes = [
          for (final query in client.trackFileQueries)
            (query!['trackFileIds'] as ListParam<int>).value.length,
        ];
        expect(sizes, [100, 100, 50]);
        for (final query in client.trackFileQueries) {
          expect(
            (query!['trackFileIds'] as ListParam<int>).format,
            ListFormat.multi,
          );
        }
      },
    );

    test('a failed trackfile lookup keeps the scan and falls back to the '
        'artist folder: inside and complete is imported, a sibling folder '
        'or a track without a file is not', () async {
      final client = _RoutedClient(
        scan: [
          _lidarrItem(path: '$_album/01.flac', trackFileIds: [5, 6]),
          _lidarrItem(path: '/music/Linkin Park 2/01.flac', trackFileIds: [7]),
          _lidarrItem(path: '$_album/02.flac', trackFileIds: [8, 0]),
          _lidarrItem(path: '/downloads/x.flac', trackFileIds: [9]),
        ],
        failTrackFiles: true,
      );

      final items = await _scan(client, ServiceKey.lidarr);

      expect(items, hasLength(4));
      expect(items[0].isAlreadyImported, isTrue);
      expect(items[0].trackFileId, 5);
      expect(items[1].isAlreadyImported, isFalse);
      expect(items[2].isAlreadyImported, isFalse);
      expect(items[3].isAlreadyImported, isFalse);
    });

    test('a track file the lookup leaves unresolved falls back to the '
        'artist folder for that item only', () async {
      final client = _RoutedClient(
        scan: [
          // Track 6 never answers: inside the artist folder, complete.
          _lidarrItem(path: '$_album/01.flac', trackFileIds: [5, 6]),
          // Track 9 never answers, but the file is no library folder's.
          _lidarrItem(path: '/downloads/x.flac', trackFileIds: [9]),
          // Track 8 answers with another path: every id resolved, so the
          // fallback must not claim this upgrade.
          _lidarrItem(path: '$_album/02.flac', trackFileIds: [8]),
        ],
        trackFiles: [
          _libraryFile(5, '/music/Linkin Park/From Zero/other.flac'),
          _libraryFile(8, '/music/Linkin Park/From Zero/old.flac'),
        ],
      );

      final items = await _scan(client, ServiceKey.lidarr);

      expect(items[0].trackFileId, 5);
      expect(items[0].isAlreadyImported, isTrue);
      expect(items[1].trackFileId, isNull);
      expect(items[2].trackFileId, isNull);
    });

    test('trackfile chunks run a few at a time, never all at once', () async {
      final client = _RoutedClient(
        scan: [
          _lidarrItem(
            path: '/downloads/x.flac',
            trackFileIds: [for (var i = 1; i <= 1000; i++) i],
          ),
        ],
      )..slowReads = true;

      await _scan(client, ServiceKey.lidarr);

      expect(client.trackFilePaths, hasLength(10));
      expect(client.maxActiveTrackFiles, lessThanOrEqualTo(4));
      expect(client.maxActiveTrackFiles, greaterThan(1));
    });

    test('album releases are read a few artists at a time', () async {
      final client = _RoutedClient(
        scan: [
          for (var artist = 1; artist <= 6; artist++)
            _lidarrItem(
              path: '/downloads/$artist.flac',
              trackFileIds: [0],
              artistId: artist,
              rejected: true,
            ),
        ],
      )..slowReads = true;

      final items = await _scan(client, ServiceKey.lidarr);

      expect(client.maxActiveAlbums, lessThanOrEqualTo(4));
      expect(client.maxActiveAlbums, greaterThan(1));
      for (final item in items) {
        expect(item.album?['releases'], isA<List<dynamic>>());
      }
    });

    test('Radarr and Sonarr scans never ask for trackfiles', () async {
      for (final service in [ServiceKey.radarr, ServiceKey.sonarr]) {
        final client = _RoutedClient(
          scan: [
            _lidarrItem(path: '$_album/01.flac', trackFileIds: [5]),
          ],
          trackFiles: [_libraryFile(5, '$_album/01.flac')],
        );

        await _scan(client, service);

        expect(client.trackFilePaths, isEmpty, reason: service.name);
      }
    });
  });

  group('ManualImportItem library track file', () {
    final scanned = ManualImportItem.fromJson({
      'id': 1,
      'path': '$_album/01.flac',
      'artist': {
        'id': 7,
        'artistName': 'Linkin Park',
        'path': '/music/Linkin Park',
      },
      'album': {'id': 9, 'title': 'From Zero'},
      'tracks': [
        {'id': 100, 'title': 'Track 0'},
      ],
    });

    test('an item with a library track file is already imported', () {
      expect(scanned.isAlreadyImported, isFalse);
      final marked = scanned.withLibraryTrackFile(5);
      expect(marked.trackFileId, 5);
      expect(marked.isAlreadyImported, isTrue);
    });

    test('the Lidarr command body never carries a track file id', () {
      final marked = scanned.withLibraryTrackFile(5);

      final json = marked.toCommandFileJson(ServiceKey.lidarr);

      expect(json.containsKey('trackFileId'), isFalse);
    });

    test('an imported Lidarr file stays re-importable while its identity is '
        'complete', () {
      final marked = scanned.withLibraryTrackFile(5);

      expect(marked.isReimportableFor(ServiceKey.lidarr), isTrue);
      expect(marked.isSubmittableFor(ServiceKey.lidarr), isTrue);
    });
  });

  group('Lidarr library folder in the wizard', () {
    test('a scan of a folder already in the library preselects nothing, '
        'offers nothing to import, and reads Imported', () async {
      final client = _RoutedClient(
        scan: [
          _lidarrItem(path: '$_album/01.flac', trackFileIds: [5]),
          _lidarrItem(path: '$_album/02.flac', trackFileIds: [6]),
        ],
        trackFiles: [
          _libraryFile(5, '$_album/01.flac'),
          _libraryFile(6, '$_album/02.flac'),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          manualImportServiceProvider(ServiceKey.lidarr).overrideWith(
            (ref) =>
                ManualImportService(client: client, service: ServiceKey.lidarr),
          ),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(manualImportFlowProvider.notifier);
      await notifier.start(
        ServiceKey.lidarr,
        force: true,
        initialPath: '/mnt/Music/Library/Linkin Park/From Zero',
      );
      await notifier.loadSelectedFolderItems();

      final state = container.read(manualImportFlowProvider);
      expect(state.items, hasLength(2));
      expect(state.importedItems, hasLength(2));
      expect(state.selectedPaths, isEmpty);
      expect(state.canImportSelected, isFalse);
      expect(state.selectedReimportItems, isEmpty);
    });
  });
}
