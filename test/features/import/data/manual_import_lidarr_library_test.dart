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
}) {
  return {
    'id': 1,
    'path': path,
    'name': path.split('/').last,
    'artist': {'id': 7, 'artistName': 'Linkin Park', 'path': ?artistPath},
    'album': {'id': 9, 'title': 'From Zero'},
    'tracks': [
      for (var i = 0; i < trackFileIds.length; i++)
        {'id': 100 + i, 'title': 'Track $i', 'trackFileId': trackFileIds[i]},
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
