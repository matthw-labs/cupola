@Tags(['catalog'])
library;

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/presentation/manual_import_locate_screen.dart';
import 'package:cupola/features/import/presentation/manual_import_review_rows.dart';
import 'package:cupola/features/import/presentation/manual_import_review_screen.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/fake_api_client.dart';
import 'catalog.dart';
import '../test_helpers/tooltip_finders.dart';

/// Radarr's root folder, and the top of its server: what Locate lists before
/// anything is chosen.
List<dynamic> _rootFolders() => [
  {'id': 1, 'path': '/media/movies', 'accessible': true, 'freeSpace': 23e9},
];

Map<String, dynamic> _top() => {
  'parent': null,
  'directories': [
    for (final name in const ['config', 'downloads', 'media', 'tmp'])
      {'type': 'folder', 'name': name, 'path': '/$name/'},
  ],
  'files': <dynamic>[],
};

/// A folder of a feature and its sample, both matched to the movie.
List<dynamic> _featureAndSample() => [
  {
    'path':
        '/downloads/Past.Lives.2023.1080p.BluRay/Past.Lives.2023.1080p.BluRay.mkv',
    'name': 'Past.Lives.2023.1080p.BluRay',
    'size': 9800000000,
    'movie': {'id': 42, 'title': 'Past Lives', 'year': 2023},
    'quality': {
      'quality': {'id': 7, 'name': 'Bluray-1080p'},
    },
    'languages': [
      {'id': 1, 'name': 'English'},
    ],
  },
  {
    'path':
        '/downloads/Past.Lives.2023.1080p.BluRay/'
        'Past.Lives.2023.1080p.BluRay.sample.mkv',
    'name': 'Past.Lives.2023.1080p.BluRay.sample',
    'size': 42000000,
    'movie': {'id': 42, 'title': 'Past Lives', 'year': 2023},
    'quality': {
      'quality': {'id': 7, 'name': 'Bluray-1080p'},
    },
    'languages': [
      {'id': 1, 'name': 'English'},
    ],
    'rejections': [
      {'reason': 'Sample', 'type': 'permanent'},
    ],
  },
];

/// Answers by the endpoint asked, so every render of a scene (each theme,
/// each platform) reads the same server.
class _Radarr extends FakeApiClient {
  _Radarr({required this.folder, this.scan = const []});

  final Map<String, dynamic> folder;
  final List<dynamic> scan;

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    final data = path.endsWith('/rootfolder')
        ? _rootFolders()
        : path.endsWith('/filesystem')
        ? folder
        : path.endsWith('/manualimport')
        ? scan
        : const <dynamic>[];
    return Response(
      data: data,
      requestOptions: RequestOptions(path: path),
    );
  }
}

List<Override> _radarr(_Radarr client) => [
  manualImportServiceProvider(ServiceKey.radarr).overrideWith(
    (ref) => ManualImportService(client: client, service: ServiceKey.radarr),
  ),
];

const _empty = <String, dynamic>{
  'parent': null,
  'directories': <dynamic>[],
  'files': <dynamic>[],
};

/// Lidarr's folder of one album in the library: three tracks are already
/// its library files, the fourth is a new track no file holds yet.
const _fromZero = '/mnt/Music/Library/Linkin Park/From Zero';

Map<String, dynamic> _track(int number, String title, int trackFileId) => {
  'id': 100 + number,
  'title': title,
  'trackNumber': number,
  'trackFileId': trackFileId,
};

Map<String, dynamic> _albumFile(
  String name,
  List<Map<String, dynamic>> tracks,
) => {
  'path': '$_fromZero/$name.flac',
  'name': name,
  'size': 32000000,
  'artist': {
    'id': 7,
    'artistName': 'Linkin Park',
    'path': '/mnt/Music/Library/Linkin Park',
  },
  'album': {'id': 9, 'title': 'From Zero'},
  'tracks': tracks,
  'quality': {
    'quality': {'id': 6, 'name': 'FLAC'},
  },
};

List<dynamic> _fromZeroScan() => [
  _albumFile('01 Foo', [_track(1, 'Foo', 5)]),
  _albumFile('02 Bar', [_track(2, 'Bar', 6)]),
  _albumFile('03 Baz', [_track(3, 'Baz', 7)]),
  _albumFile('04 Bonus', [_track(4, 'Bonus', 0)]),
];

/// Answers the Lidarr wizard's reads: the folder, its scan, and the library
/// files the scan's tracks point at.
class _Lidarr extends FakeApiClient {
  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    final data = path.endsWith('/filesystem')
        ? _empty
        : path.endsWith('/manualimport')
        ? _fromZeroScan()
        : path.endsWith('/trackfile')
        ? [
            {'id': 5, 'path': '$_fromZero/01 Foo.flac'},
            {'id': 6, 'path': '$_fromZero/02 Bar.flac'},
            {'id': 7, 'path': '$_fromZero/03 Baz.flac'},
          ]
        : const <dynamic>[];
    return Response(
      data: data,
      requestOptions: RequestOptions(path: path),
    );
  }
}

CatalogScene _locate(String caption, {double textScale = 1}) => CatalogScene(
  caption,
  (_) => const ManualImportLocateScreen(service: ServiceKey.radarr),
  width: 390,
  height: 844,
  textScale: textScale,
  overrides: _radarr(_Radarr(folder: _top())),
);

void main() {
  catalogCard(
    'ManualImport',
    scenes: [
      _locate(
        'ManualImportLocateScreen() · as it opens, with no path: the server\'s '
        'top folder to browse, and the primary',
      ),
      _locate(
        'ManualImportLocateScreen() · as it opens, at 200%',
        textScale: 2,
      ),
      CatalogScene(
        'ManualImportReviewScreen() · a feature and its sample, as the scan '
        'leaves them',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.radarr,
          initialPath: '/downloads/Past.Lives.2023.1080p.BluRay',
        ),
        width: 390,
        height: 844,
        overrides: _radarr(_Radarr(folder: _empty, scan: _featureAndSample())),
      ),
      CatalogScene(
        'ManualImportReviewScreen() · the feature unticked, then Select all '
        'ready files',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.radarr,
          initialPath: '/downloads/Past.Lives.2023.1080p.BluRay',
        ),
        width: 390,
        height: 844,
        overrides: _radarr(_Radarr(folder: _empty, scan: _featureAndSample())),
        act: (tester, scene) async {
          // The feature's own row, not the title's header: unticked, so the
          // selection is empty but for what Select all will add.
          final feature = find.descendant(
            of: scene,
            matching: find.byWidgetPredicate(
              (widget) => widget is MatchedFileRow && !widget.item.isSample,
            ),
          );
          await tester.tap(
            find.descendant(of: feature, matching: find.byType(Checkbox)),
          );
          await tester.pump();
          await tester.tap(
            find.descendant(
              of: scene,
              matching: find.byUiTooltip('Select all ready files'),
            ),
          );
          await tester.pump();
        },
      ),
      CatalogScene(
        'ManualImportReviewScreen() · Lidarr, a library folder: three tracks '
        'already in the library read Imported, the new one reads Ready',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.lidarr,
          initialPath: _fromZero,
        ),
        width: 390,
        height: 844,
        overrides: [
          manualImportServiceProvider(ServiceKey.lidarr).overrideWith(
            (ref) => ManualImportService(
              client: _Lidarr(),
              service: ServiceKey.lidarr,
            ),
          ),
        ],
      ),
    ],
  );
}
