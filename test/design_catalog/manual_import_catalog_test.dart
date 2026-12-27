@Tags(['catalog'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/import/presentation/manual_import_locate_screen.dart';
import 'package:cupola/features/import/presentation/manual_import_review_rows.dart';
import 'package:cupola/features/import/presentation/manual_import_edition_sheet.dart';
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
  _Radarr({
    required this.folder,
    this.scan = const [],
    this.queue = const [],
    this.library = const [],
  });

  final Map<String, dynamic> folder;
  final List<dynamic> scan;

  /// The movies the connection holds: the list a flow opened from a title
  /// reads to name that title.
  final List<dynamic> library;

  /// The queue's records: their output paths are the download shortcuts.
  final List<dynamic> queue;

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
        : path.endsWith('/queue')
        ? {'records': queue}
        : path.endsWith('/movie')
        ? library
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

/// A Lidarr album ripped over two discs, none of its tracks in the library yet.
const _hybridTheory = '/mnt/Music/Downloads/Hybrid Theory';

Map<String, dynamic> _discFile(
  String name,
  int disc,
  int number,
  String title,
) => {
  'path': '$_hybridTheory/$name.flac',
  'name': name,
  'size': 32000000,
  'artist': {'id': 8, 'artistName': 'Linkin Park'},
  'album': {'id': 10, 'title': 'Hybrid Theory'},
  'tracks': [
    {
      'id': 200 + disc * 10 + number,
      'title': title,
      'trackNumber': number,
      'mediumNumber': disc,
      'trackFileId': 0,
    },
  ],
  'quality': {
    'quality': {'id': 6, 'name': 'FLAC'},
  },
};

List<dynamic> _twoDiscScan() => [
  _discFile('1-01 Papercut', 1, 1, 'Papercut'),
  _discFile('1-02 One Step Closer', 1, 2, 'One Step Closer'),
  _discFile('2-01 With You', 2, 1, 'With You'),
  _discFile('2-02 Points of Authority', 2, 2, 'Points of Authority'),
];

/// A scan that never answers: the wait stays on screen.
class _HeldScan extends FakeApiClient {
  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) {
    if (path.endsWith('/manualimport')) {
      return Completer<Response<dynamic>>().future;
    }
    return super.get(
      path,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      receiveTimeout: receiveTimeout,
    );
  }
}

/// Answers the Lidarr wizard's reads: the folder, its scan, and the library
/// files the scan's tracks point at.
class _Lidarr extends FakeApiClient {
  _Lidarr({this.scan});

  /// The scan's files; the album of the library folder when null.
  final List<dynamic>? scan;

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
        ? scan ?? _fromZeroScan()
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

/// Readarr's scan, from the captured fixtures: one matched book file and one
/// the library does not know.
List<dynamic> _readarrScan() => [
  ...jsonDecode(
        File(
          'test/fixtures/readarr/manualimport_matched.json',
        ).readAsStringSync(),
      )
      as List<dynamic>,
  ...jsonDecode(
        File(
          'test/fixtures/readarr/manualimport_unmatched.json',
        ).readAsStringSync(),
      )
      as List<dynamic>,
];

/// Answers the Readarr wizard: its folders, the scan, and its author library.
class _Readarr extends FakeApiClient {
  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
    Duration? receiveTimeout,
  }) async {
    final data = path.endsWith('/rootfolder')
        ? [
            {'id': 1, 'path': '/media/books', 'accessible': true},
          ]
        : path.endsWith('/author')
        ? [
            {'id': 7, 'authorName': 'Jane Austen'},
          ]
        : path.endsWith('/filesystem')
        ? _empty
        : path.endsWith('/manualimport')
        ? _readarrScan()
        : const <dynamic>[];
    return Response(
      data: data,
      requestOptions: RequestOptions(path: path),
    );
  }
}

List<Override> _readarr() => [
  manualImportServiceProvider(ServiceKey.readarr).overrideWith(
    (ref) =>
        ManualImportService(client: _Readarr(), service: ServiceKey.readarr),
  ),
];

CatalogScene _locate(String caption, {double textScale = 1}) => CatalogScene(
  caption,
  (_) => const ManualImportLocateScreen(service: ServiceKey.radarr),
  width: 390,
  height: 844,
  textScale: textScale,
  overrides: _radarr(_Radarr(folder: _top())),
);

/// The wait after ten seconds: the clock, the explanation, Cancel.
Future<void> _tenSeconds(WidgetTester tester, Finder scene) async {
  for (var second = 0; second < 6; second++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

/// Meteora's album as Lidarr's album map names its releases: the fixture
/// is constructed from the source shapes (see its README), not recorded.
Map<String, dynamic> _meteoraAlbum() =>
    jsonDecode(
          File(
            'test/fixtures/lidarr/album_with_releases.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

const _meteoraFolder = '/mnt/Downloads/Linkin Park - Meteora';

/// Meteora's track titles on disc 1; the rest read `Track N`, over five discs
/// of eighteen tracks, so a multi-disc album reads `Disc N · Track M`.
const _meteoraTitles = ['Foreword', "Don't Stay", 'Somewhere I Belong'];

String _meteoraTitle(int number) => number <= _meteoraTitles.length
    ? _meteoraTitles[number - 1]
    : 'Track $number';

Map<String, dynamic> _meteoraTrack(int number) {
  final disc = (number - 1) ~/ 18 + 1;
  final position = (number - 1) % 18 + 1;
  return {
    'id': 1500 + number,
    'title': _meteoraTitle(number),
    'trackNumber': position,
    'mediumNumber': disc,
    'trackFileId': 0,
  };
}

/// The releases of Meteora, as the album map of the fixture names them.
List<ManualImportRelease> _meteoraReleases() =>
    ManualImportItem.fromJson(_meteoraFile(1, matched: false)).albumReleases;

/// One file of the Meteora download, compared with the standard release. A
/// refused file has no track of its own and Lidarr's permanent rejection.
Map<String, dynamic> _meteoraFile(int number, {required bool matched}) {
  final name = '${number.toString().padLeft(2, '0')} ${_meteoraTitle(number)}';
  return {
    'id': 500 + number,
    'path': '$_meteoraFolder/$name.flac',
    'name': name,
    'size': 31000000,
    'artist': {
      'id': 7,
      'artistName': 'Linkin Park',
      'path': '/mnt/Music/Library/Linkin Park',
    },
    'album': _meteoraAlbum(),
    'albumReleaseId': 11,
    'tracks': matched ? [_meteoraTrack(number)] : <dynamic>[],
    'quality': {
      'quality': {'id': 6, 'name': 'FLAC'},
    },
    'rejections': matched
        ? <dynamic>[]
        : [
            {'reason': 'Unable to determine track', 'type': 'permanent'},
          ],
  };
}

/// The download's 89 files, all refused against the 13-track release.
List<dynamic> _meteoraScan() => [
  for (var number = 1; number <= 89; number++)
    _meteoraFile(number, matched: false),
];

/// Lidarr's answer to the re-check: the first [matched] files match the
/// 20th Anniversary Edition, the rest stay refused.
List<dynamic> _meteoraReply({required int matched}) => [
  for (var number = 1; number <= 89; number++)
    {..._meteoraFile(number, matched: number <= matched), 'albumReleaseId': 12},
];

/// Answers the re-check at once with [reply], or never when [held], so the
/// wait stays on screen.
class _Recheck extends _Lidarr {
  _Recheck({required List<dynamic> scan, this.reply, this.held = false})
    : super(scan: scan);

  final List<dynamic>? reply;
  final bool held;

  @override
  Future<Response<dynamic>> post(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) {
    if (!path.endsWith('/manualimport')) {
      return super.post(
        path,
        data: data,
        queryParameters: queryParameters,
        receiveTimeout: receiveTimeout,
        cancelToken: cancelToken,
      );
    }
    if (held) return Completer<Response<dynamic>>().future;
    return Future.value(
      Response(
        data: reply,
        requestOptions: RequestOptions(path: path),
      ),
    );
  }
}

List<Override> _lidarr(FakeApiClient client) => [
  manualImportServiceProvider(ServiceKey.lidarr).overrideWith(
    (ref) => ManualImportService(client: client, service: ServiceKey.lidarr),
  ),
];

/// Lets the sheet open, or a check answer, and the screen settle.
Future<void> _settleEdition(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The sheet as the card draws a sheet: a modal opened by the Review would sit
/// on the root navigator, which the card does not draw, so the sheet's own
/// frame stands on the scrim instead (as the TrueNAS sheets do).
Widget _sheetFrame(Widget sheet) => Builder(
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      ColoredBox(color: Theme.of(context).colorScheme.surface),
      const ColoredBox(color: Colors.black54),
      Align(alignment: Alignment.bottomCenter, child: sheet),
    ],
  ),
);

/// Sends the ticked files, as the question after the button does: it is a route
/// of its own, outside any scene's subtree.
Future<void> _sendImport(WidgetTester tester, Finder scene) async {
  final review = find.descendant(
    of: scene,
    matching: find.byType(ManualImportReviewScreen),
  );
  await ProviderScope.containerOf(
    tester.element(review),
  ).read(manualImportFlowProvider.notifier).confirmImport();
  await tester.pump();
}

/// Checks the files against the 20th Anniversary Edition, the release the
/// sheet hands over when its one button is pressed. The sheet itself is the
/// scene that opens it: a route of its own, outside any scene's subtree.
Future<void> _checkAnniversary(WidgetTester tester, Finder scene) async {
  final review = find.descendant(
    of: scene,
    matching: find.byType(ManualImportReviewScreen),
  );
  final container = ProviderScope.containerOf(tester.element(review));
  final anniversary = ManualImportItem.fromJson(
    _meteoraFile(1, matched: false),
  ).albumReleases.firstWhere((release) => release.id == 12);
  // Not awaited: a held re-check answers never, and the scene is drawn while
  // it runs. The provider reports a failure in its own state.
  unawaited(
    container
        .read(manualImportFlowProvider.notifier)
        .checkAlbumEdition('id:9', anniversary),
  );
  await _settleEdition(tester);
}

CatalogScene _meteoraReview(
  String caption, {
  required FakeApiClient client,
  Future<void> Function(WidgetTester tester, Finder scene)? act,
}) => CatalogScene(
  caption,
  (_) => const ManualImportReviewScreen(
    service: ServiceKey.lidarr,
    initialPath: _meteoraFolder,
  ),
  width: 390,
  height: 844,
  overrides: _lidarr(client),
  act: act,
);

/// Radarr matched these files to Ant-Man and the Wasp (id 77), not to the
/// movie the flow was opened from.
List<dynamic> _otherMovieScan() => [
  {
    'path': '/downloads/Ant-Man.and.the.Wasp.2018.1080p.mkv',
    'name': 'Ant-Man.and.the.Wasp.2018.1080p',
    'size': 6400000000,
    'movie': {'id': 77, 'title': 'Ant-Man and the Wasp', 'year': 2018},
    'quality': {
      'quality': {'id': 7, 'name': 'Bluray-1080p'},
    },
    'languages': [
      {'id': 1, 'name': 'English'},
    ],
  },
];

/// One file for The Lion King (id 42) and one for Ant-Man and the Wasp.
List<dynamic> _mixedScan() => [
  {
    'path': '/downloads/The.Lion.King.1994.1080p.BluRay/The.Lion.King.mkv',
    'name': 'The.Lion.King.1994.1080p.BluRay',
    'size': 9100000000,
    'movie': {'id': 42, 'title': 'The Lion King', 'year': 1994},
    'quality': {
      'quality': {'id': 7, 'name': 'Bluray-1080p'},
    },
    'languages': [
      {'id': 1, 'name': 'English'},
    ],
  },
  ..._otherMovieScan(),
];

const _lionKing = [
  {'id': 42, 'title': 'The Lion King', 'year': 1994},
  {'id': 77, 'title': 'Ant-Man and the Wasp', 'year': 2018},
];

void main() {
  catalogCard(
    'ManualImport',
    scenes: [
      _locate(
        'ManualImportLocateScreen() · as it opens, with no path: the server\'s '
        'top folder to browse, and the primary',
      ),
      CatalogScene(
        'ManualImportLocateScreen() · a download folder and the library, and '
        'a deep path: the breadcrumb ends on the folder being looked at',
        (_) => const ManualImportLocateScreen(
          service: ServiceKey.radarr,
          initialPath: '/media/movies/Archive/2024/Imports/Past Lives',
        ),
        width: 390,
        height: 844,
        overrides: _radarr(
          _Radarr(
            folder: {
              'parent': '/media/movies/Archive/2024/Imports',
              'directories': [
                for (final name in const ['Extras', 'Subs'])
                  {
                    'type': 'folder',
                    'name': name,
                    'path':
                        '/media/movies/Archive/2024/Imports/Past Lives/$name/',
                  },
              ],
              'files': <dynamic>[],
            },
            queue: const [
              {'outputPath': '/downloads/complete/Past.Lives.2023'},
              {'outputPath': '/downloads/complete/Dune.2021'},
            ],
          ),
        ),
      ),
      CatalogScene(
        'ManualImportLocateScreen() · a folder with no subfolders and 19 files: '
        'the count says what the scan will read',
        (_) => const ManualImportLocateScreen(
          service: ServiceKey.radarr,
          initialPath: '/downloads/Past.Lives.2023.1080p.BluRay',
        ),
        width: 390,
        height: 844,
        overrides: _radarr(
          _Radarr(
            folder: {
              'parent': null,
              'directories': <dynamic>[],
              'files': [
                for (var i = 1; i <= 19; i++)
                  {
                    'type': 'file',
                    'name': 'Past.Lives.Part.$i.mkv',
                    'path':
                        '/downloads/Past.Lives.2023.1080p.BluRay/'
                        'Past.Lives.Part.$i.mkv',
                  },
              ],
            },
          ),
        ),
      ),
      _locate(
        'ManualImportLocateScreen() · as it opens, at 200%',
        textScale: 2,
      ),
      CatalogScene(
        'ManualImportReviewScreen() · opened from The Lion King, its one file '
        'matched to Ant-Man and the Wasp: unticked, under the note that Radarr '
        'matched none of them to The Lion King',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.radarr,
          targetId: 42,
          initialPath: '/downloads/Ant-Man.and.the.Wasp.2018.1080p',
        ),
        width: 390,
        height: 844,
        overrides: _radarr(
          _Radarr(folder: _empty, scan: _otherMovieScan(), library: _lionKing),
        ),
      ),
      CatalogScene(
        'ManualImportReviewScreen() · opened from The Lion King, a file for it '
        'and one for Ant-Man and the Wasp: the file for The Lion King ticked, '
        'the other unticked under the note that one file is for another title',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.radarr,
          targetId: 42,
          initialPath: '/downloads/The.Lion.King.1994.1080p.BluRay',
        ),
        width: 390,
        height: 844,
        overrides: _radarr(
          _Radarr(folder: _empty, scan: _mixedScan(), library: _lionKing),
        ),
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
        'ManualImportReviewScreen() · the feature ticked: the foot reads '
        '`1 selected`, with its size and nothing else to count',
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
        'ManualImportReviewScreen() · the import sent and never answered: '
        'nobody can say whether it started, and the line says where to look',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.radarr,
          initialPath: '/downloads/Past.Lives.2023.1080p.BluRay',
        ),
        width: 390,
        height: 844,
        overrides: _radarr(
          _Radarr(folder: _empty, scan: _featureAndSample())
            ..postException = DioException(
              requestOptions: RequestOptions(path: '/api/v3/command'),
              type: DioExceptionType.receiveTimeout,
            ),
        ),
        act: _sendImport,
      ),
      CatalogScene(
        'ManualImportReviewScreen() · Lidarr, an album over two discs: the '
        'titles are the tracks, the album leads the meta line, and the track '
        'code names the disc',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.lidarr,
          initialPath: _hybridTheory,
        ),
        width: 390,
        height: 844,
        overrides: [
          manualImportServiceProvider(ServiceKey.lidarr).overrideWith(
            (ref) => ManualImportService(
              client: _Lidarr(scan: _twoDiscScan()),
              service: ServiceKey.lidarr,
            ),
          ),
        ],
      ),
      CatalogScene(
        'ManualImportReviewScreen() · the scan after ten seconds: the sentence, '
        'the clock, the explanation, Cancel, and no foot',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.lidarr,
          initialPath: _fromZero,
        ),
        width: 390,
        height: 844,
        overrides: [
          manualImportServiceProvider(ServiceKey.lidarr).overrideWith(
            (ref) => ManualImportService(
              client: _HeldScan(),
              service: ServiceKey.lidarr,
            ),
          ),
        ],
        act: _tenSeconds,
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
      _meteoraReview(
        'ManualImportReviewScreen() · Lidarr, 89 files refused against Meteora '
        '(13 tracks): the offer sits above them, and no edition is chosen',
        client: _Recheck(scan: _meteoraScan()),
      ),
      CatalogScene(
        'ManualImportEditionSheet · Which edition is this?: five radio rows, '
        'Compared now on Meteora, the 5 CD with 89 tracks, like the download, '
        'picked, and Check against this edition',
        (_) => _sheetFrame(
          AppBottomSheet(
            title: 'Which edition is this?',
            icon: Symbols.album_rounded,
            accent: ServiceKey.lidarr.accent,
            child: ManualImportEditionSheet(
              service: ServiceKey.lidarr,
              albumTitle: 'Meteora',
              releases: _meteoraReleases(),
              comparedId: 11,
              fileCount: 89,
            ),
          ),
        ),
        width: 390,
        height: 844,
      ),
      _meteoraReview(
        'ManualImportReviewScreen() · the re-check of 89 files against the 20th '
        'Anniversary Edition, under way: the sentence, the clock, Cancel',
        client: _Recheck(scan: _meteoraScan(), held: true),
        act: _checkAnniversary,
      ),
      _meteoraReview(
        'ManualImportReviewScreen() · all 89 files match the 20th Anniversary '
        'Edition: the headline, the edition line with Change',
        client: _Recheck(
          scan: _meteoraScan(),
          reply: _meteoraReply(matched: 89),
        ),
        act: _checkAnniversary,
      ),
      _meteoraReview(
        'ManualImportReviewScreen() · 86 of 89 match the 20th Anniversary '
        'Edition and Lidarr still refuses 3: the refused ones keep their reason, '
        'and the button reads Choose another edition',
        client: _Recheck(
          scan: _meteoraScan(),
          reply: _meteoraReply(matched: 86),
        ),
        act: _checkAnniversary,
      ),
      CatalogScene(
        'ManualImportReviewScreen() · Readarr, opened from Jane Austen: the '
        'matched book ticked under her name, the unknown file waiting, and '
        'the subtitle naming the author it imports for',
        (_) => const ManualImportReviewScreen(
          service: ServiceKey.readarr,
          targetId: 7,
          initialPath: '/downloads/manual-import/readarr-probe2',
        ),
        width: 390,
        height: 844,
        overrides: _readarr(),
      ),
    ],
  );
}
