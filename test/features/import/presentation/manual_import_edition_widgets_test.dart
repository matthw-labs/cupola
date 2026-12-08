import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_edition_rows.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

Map<String, dynamic> _albumFixture() =>
    jsonDecode(
          File(
            'test/fixtures/lidarr/album_with_releases.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

/// One file of the Meteora download, as the scan holds it.
ManualImportItem _file(int id, {bool refused = true}) {
  return ManualImportItem.fromJson({
    'id': id,
    'path': '/mnt/Downloads/Meteora/$id.flac',
    'name': '$id',
    'size': 30000000,
    'artist': {'id': 7, 'artistName': 'Linkin Park'},
    'album': _albumFixture(),
    'albumReleaseId': 11,
    'tracks': refused
        ? <dynamic>[]
        : [
            {'id': 1000 + id, 'title': 'Track $id', 'trackNumber': id},
          ],
    'rejections': refused
        ? [
            {'reason': 'Unable to determine track', 'type': 'permanent'},
          ]
        : <dynamic>[],
  });
}

List<ManualImportItem> _files(int count, {int matched = 0}) => [
  for (var id = 1; id <= count; id++) _file(id, refused: id > matched),
];

ManualImportRelease _release(int id) =>
    _file(1).albumReleases.firstWhere((release) => release.id == id);

String _line(List<String> parts) => parts.join(dotSeparator);

/// The Review's edition rows for one album, with the callbacks recorded.
class _Rows {
  _Rows({required this.files, this.check, this.chosenId});

  final List<ManualImportItem> files;
  final ManualImportEditionCheck? check;
  final int? chosenId;

  ManualImportRelease? picked;
  bool cancelled = false;

  Widget build() {
    return ManualImportEditionRows(
      service: ServiceKey.lidarr,
      instanceId: null,
      albumFiles: files,
      selectedPaths: {for (final file in files) file.path},
      check: check,
      chosenId: chosenId,
      onCheck: (release) => picked = release,
      onCancelCheck: () => cancelled = true,
    );
  }
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Scaffold(body: ListView(children: [child])),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  group('the offer, under the refused files', () {
    testWidgets('names the compared release, and the file count', (
      tester,
    ) async {
      final rows = _Rows(files: _files(89));
      await _pump(tester, rows.build());

      expect(
        find.text(
          'Lidarr compared them with Meteora, 13 tracks. The download has 89 '
          'files: another edition of the album may fit.',
        ),
        findsOneWidget,
      );
      expect(find.text('Unable to determine track'), findsOneWidget);
      expect(find.text('Choose the edition'), findsOneWidget);
    });

    testWidgets('is not drawn when the files fit the compared release', (
      tester,
    ) async {
      final rows = _Rows(files: _files(13));
      await _pump(tester, rows.build());

      expect(find.text('Choose the edition'), findsNothing);
      expect(find.textContaining('compared them with'), findsNothing);
    });
  });

  group('the wait while Lidarr checks the files', () {
    testWidgets('names the count and the edition, and Cancel stops it', (
      tester,
    ) async {
      final rows = _Rows(
        files: _files(89),
        check: ManualImportEditionCheck.running(
          albumKey: 'id:9',
          release: _release(12),
          fileCount: 89,
        ),
      );
      await _pump(tester, rows.build());

      expect(
        find.text('Checking 89 files against the 20th Anniversary Edition…'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(rows.cancelled, isTrue);
    });
  });

  group('the result of a check', () {
    testWidgets('all matched: the headline, the edition line, Change', (
      tester,
    ) async {
      final rows = _Rows(files: _files(89, matched: 89), chosenId: 12);
      await _pump(tester, rows.build());

      expect(
        find.text('All 89 files match the 20th Anniversary Edition.'),
        findsOneWidget,
      );
      expect(
        find.text(
          _line(['20th Anniversary Edition', '5 CD', '89 of 89 selected']),
        ),
        findsOneWidget,
      );
      expect(find.text('Change'), findsOneWidget);
      expect(find.text('Choose another edition'), findsNothing);
    });

    testWidgets(
      'some refused: the count still refused, and the button reads again',
      (tester) async {
        final rows = _Rows(files: _files(89, matched: 86), chosenId: 12);
        await _pump(tester, rows.build());

        expect(
          find.text(
            '86 files match the 20th Anniversary Edition. Lidarr still refuses 3.',
          ),
          findsOneWidget,
        );
        expect(find.text('Unable to determine track'), findsOneWidget);
        expect(find.text('Choose another edition'), findsOneWidget);
        expect(find.text('Choose the edition'), findsNothing);
      },
    );

    testWidgets('a failure says why, and Retry checks the same edition again', (
      tester,
    ) async {
      final rows = _Rows(
        files: _files(89),
        check: ManualImportEditionCheck.failed(
          albumKey: 'id:9',
          release: _release(12),
          fileCount: 89,
          error: DioException(
            requestOptions: RequestOptions(path: '/api/v1/manualimport'),
            type: DioExceptionType.connectionError,
          ),
          message: 'Lidarr did not answer.',
        ),
      );
      await _pump(tester, rows.build());

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(rows.picked?.id, 12);
    });
  });

  group('the edition sheet', () {
    testWidgets(
      'lists the releases, marks the compared and the matching one, and checks the one picked',
      (tester) async {
        final rows = _Rows(files: _files(89));
        await _pump(tester, rows.build());

        await tester.tap(find.text('Choose the edition'));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }

        expect(find.text('Which edition is this?'), findsOneWidget);
        expect(
          find.textContaining('Meteora${dotSeparator}5 editions in Lidarr.'),
          findsOneWidget,
        );
        // The digital release carries the same disambiguation.
        expect(
          find.text('Meteora (20th Anniversary Edition)'),
          findsNWidgets(2),
        );
        expect(
          find.text(_line(['CD', '14 tracks', 'Japan', 'Warner Music Japan'])),
          findsOneWidget,
        );
        expect(find.text('Compared now'), findsOneWidget);
        expect(find.text('89 tracks, like the download'), findsOneWidget);

        // Preselected: the one with as many tracks as the download has files.
        await tester.tap(find.text('Check against this edition'));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(rows.picked?.id, 12);
      },
    );

    testWidgets(
      'a row picked instead is the one checked, and nothing is imported by choosing',
      (tester) async {
        final rows = _Rows(files: _files(89));
        await _pump(tester, rows.build());

        await tester.tap(find.text('Choose the edition'));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        await tester.tap(
          find.text(_line(['CD', '14 tracks', 'Japan', 'Warner Music Japan'])),
        );
        await tester.pump();
        // Choosing alone checks nothing: the caller is only told on the button.
        expect(rows.picked, isNull);

        await tester.tap(find.text('Check against this edition'));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(rows.picked?.id, 14);
      },
    );
  });
}
