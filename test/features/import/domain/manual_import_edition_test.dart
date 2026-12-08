import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The fixtures are constructed from Lidarr's source shapes, not recorded (see
/// `test/fixtures/lidarr/README.md`).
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

/// One file of the Meteora download, as the scan returns it. A refused file
/// has no track and carries Lidarr's permanent rejection.
ManualImportItem _file(
  int id, {
  Map<String, dynamic>? album,
  int? release = 11,
  bool matched = false,
  bool refused = true,
  bool sample = false,
}) {
  return ManualImportItem.fromJson({
    'id': id,
    'path': '/mnt/Downloads/Meteora/$id.flac',
    'name': '$id',
    'size': 30000000,
    'artist': {'id': 7, 'artistName': 'Linkin Park'},
    'album': album ?? _albumFixture(),
    'albumReleaseId': ?release,
    'tracks': matched
        ? [
            {'id': 1000 + id, 'title': 'Track $id', 'trackNumber': id},
          ]
        : <dynamic>[],
    'rejections': [
      if (refused) {'reason': 'Unable to determine track', 'type': 'permanent'},
      if (sample) {'reason': 'Sample', 'type': 'permanent'},
    ],
  });
}

void main() {
  group('release parsing', () {
    test('the album map carries five releases, read field by field', () {
      final releases = _file(1).albumReleases;
      expect(releases, hasLength(5));

      final standard = releases.first;
      expect(standard.id, 11);
      expect(standard.trackCount, 13);
      expect(standard.monitored, isTrue);
      expect(standard.country, ['United States']);
      expect(standard.label, ['Warner Bros.']);
      expect(standard.fullTitle, 'Meteora');

      final anniversary = releases[1];
      expect(anniversary.trackCount, 89);
      expect(anniversary.monitored, isFalse);
      expect(anniversary.displayName, '20th Anniversary Edition');
      expect(anniversary.fullTitle, 'Meteora (20th Anniversary Edition)');
    });

    test('a release row leaves out what Lidarr did not send', () {
      final releases = _file(1).albumReleases;
      expect(
        releases[0].detailLine,
        ['CD', '13 tracks', 'United States', 'Warner Bros.'].join(dotSeparator),
      );
      // The digital release names no label, so no label is printed.
      expect(
        releases[2].detailLine,
        ['Digital', '86 tracks', 'Worldwide'].join(dotSeparator),
      );
    });

    test('an album without releases parses to none', () {
      final album = Map<String, dynamic>.of(_albumFixture())
        ..remove('releases');
      expect(_file(1, album: album).albumReleases, isEmpty);
    });
  });

  group('format words', () {
    test('Lidarr formats read in the Review words', () {
      expect(editionFormatWords('2xCD, Digital Media'), '2 CD, Digital');
      expect(editionFormatWords('5xCD'), '5 CD');
      expect(editionFormatWords('CD'), 'CD');
      expect(editionFormatWords('1xCD'), 'CD');
      expect(editionFormatWords('12" Vinyl'), 'Vinyl');
      expect(editionFormatWords('Digital Media'), 'Digital');
    });

    test('a format Lidarr sent empty reads as nothing', () {
      expect(editionFormatWords(null), isNull);
      expect(editionFormatWords('  '), isNull);
    });

    test('a medium the rule does not know is printed as Lidarr wrote it', () {
      expect(editionFormatWords('Cassette'), 'Cassette');
    });
  });

  group('the offer', () {
    List<ManualImportItem> files(int count, {Map<String, dynamic>? album}) {
      return [for (var id = 1; id <= count; id++) _file(id, album: album)];
    }

    test('offered when the files outnumber the compared release tracks', () {
      final offer = manualImportEditionOffer(files(89));
      expect(offer, isNotNull);
      expect(offer!.compared.id, 11);
      expect(offer.compared.title, 'Meteora');
      expect(offer.compared.trackCount, 13);
      expect(offer.fileCount, 89);
      expect(offer.releases, hasLength(5));
    });

    test('not offered when the files fit the compared release', () {
      expect(manualImportEditionOffer(files(13)), isNull);
      expect(manualImportEditionOffer(files(12)), isNull);
    });

    test('not offered for an album with one release', () {
      final album = {
        ..._albumFixture(),
        'releases': [_releaseMaps().first],
      };
      expect(manualImportEditionOffer(files(89, album: album)), isNull);
    });

    test('not offered across two albums', () {
      final other = {..._albumFixture(), 'id': 10};
      final mixed = [...files(20), _file(99, album: other)];
      expect(manualImportEditionOffer(mixed), isNull);
    });

    test('not offered when the compared release is not listed', () {
      final stray = [for (var id = 1; id <= 89; id++) _file(id, release: 99)];
      expect(manualImportEditionOffer(stray), isNull);
    });

    test('not offered when Lidarr named no release', () {
      final none = [for (var id = 1; id <= 89; id++) _file(id, release: null)];
      expect(manualImportEditionOffer(none), isNull);
    });

    test('a refused file is one with a permanent rejection, not a sample', () {
      expect(manualImportRefusedByLidarr(_file(1)), isTrue);
      expect(
        manualImportRefusedByLidarr(_file(1, matched: true, refused: false)),
        isFalse,
      );
      expect(
        manualImportRefusedByLidarr(_file(1, sample: true, refused: false)),
        isFalse,
      );
      expect(
        manualImportRefusedByLidarr(_file(1).withLibraryTrackFile(5)),
        isFalse,
      );
    });
  });

  group('the sheet preselects one release', () {
    final releases = _file(1).albumReleases;

    test('the one with as many tracks as the download has files', () {
      expect(
        manualImportEditionPreselect(
          releases: releases,
          comparedId: 11,
          fileCount: 89,
        )?.id,
        12,
      );
      expect(
        manualImportEditionPreselect(
          releases: releases,
          comparedId: 11,
          fileCount: 14,
        )?.id,
        14,
      );
    });

    test('the compared one when no release or several match the count', () {
      expect(
        manualImportEditionPreselect(
          releases: releases,
          comparedId: 11,
          fileCount: 40,
        )?.id,
        11,
      );
      // Two releases of 13 tracks: the count does not decide between them.
      expect(
        manualImportEditionPreselect(
          releases: releases,
          comparedId: 15,
          fileCount: 13,
        )?.id,
        15,
      );
    });

    test('nothing when neither applies', () {
      expect(
        manualImportEditionPreselect(
          releases: releases,
          comparedId: null,
          fileCount: 40,
        ),
        isNull,
      );
    });
  });

  group('the re-check', () {
    test('its body carries every field of the item the scan returned', () {
      final body = _file(301).toRecheckJson(12);
      expect(body['id'], 301);
      expect(body['path'], '/mnt/Downloads/Meteora/301.flac');
      expect(body['artistId'], 7);
      expect(body['albumId'], 9);
      expect(body['albumReleaseId'], 12);
      expect(body['trackIds'], isEmpty);
      expect(body['additionalFile'], isFalse);
      expect(body['replaceExistingFiles'], isFalse);
      expect(body['disableReleaseSwitching'], isTrue);
      // A field the scan did not send is left out, not sent as null.
      expect(body.containsKey('downloadId'), isFalse);
    });

    test('the files the answer names replace the group, by id then path', () {
      final items = [_file(301), _file(302), _file(303), _file(304), _file(7)];
      final answers = [
        for (final index in [0, 1, 2])
          ManualImportItem.fromJson(
            _replyFixture()[index] as Map<String, dynamic>,
          ),
        // Answered by path alone: its id is not the scan's.
        ManualImportItem.fromJson({
          ...(_replyFixture()[3] as Map<String, dynamic>),
          'id': 9999,
          'path': '/mnt/Downloads/Meteora/304.flac',
        }),
      ];

      final replaced = manualImportReplaceRechecked(
        items: items,
        answers: answers,
        paths: {
          for (final id in [301, 302, 303, 304])
            '/mnt/Downloads/Meteora/$id.flac',
        },
        albumReleaseId: 12,
      );

      // The answer replaces the file as Lidarr returned it, id included.
      expect(replaced.map((item) => item.id), [301, 302, 303, 9999, 7]);
      final matched = replaced.first;
      expect(matched.tracks, isNotEmpty);
      expect(matched.albumReleaseId, 12);
      expect(matched.disableReleaseSwitching, isTrue);
      expect(matched.albumReleases, hasLength(5));
      expect(replaced[3].tracks, isEmpty);
      expect(replaced[3].rejections, isNotEmpty);
      // Outside the group, untouched.
      expect(replaced.last.albumReleaseId, 11);
      expect(replaced.last.disableReleaseSwitching, isFalse);
    });

    test('the album releases survive an answer that does not carry them', () {
      final answer = ManualImportItem.fromJson(
        _replyFixture()[0] as Map<String, dynamic>,
      );
      expect(answer.albumReleases, isEmpty);

      final replaced = manualImportReplaceRechecked(
        items: [_file(301)],
        answers: [answer],
        paths: {'/mnt/Downloads/Meteora/301.flac'},
        albumReleaseId: 12,
      );
      expect(replaced.single.albumReleases, hasLength(5));
    });

    test(
      'a chosen release goes into the import command; others keep theirs',
      () {
        final chosen = _file(
          301,
        ).withAlbumRelease(12).toCommandFileJson(ServiceKey.lidarr);
        expect(chosen['albumReleaseId'], 12);
        expect(chosen['disableReleaseSwitching'], isTrue);

        final other = _file(302).toCommandFileJson(ServiceKey.lidarr);
        expect(other['albumReleaseId'], 11);
        expect(other['disableReleaseSwitching'], isFalse);
      },
    );

    test('a check is running until it is answered or fails', () {
      final release = _file(1).albumReleases.first;
      final running = ManualImportEditionCheck.running(
        albumKey: 'id:9',
        release: release,
        fileCount: 89,
      );
      expect(running.isRunning, isTrue);
      final failed = ManualImportEditionCheck.failed(
        albumKey: 'id:9',
        release: release,
        fileCount: 89,
        error: StateError('no'),
        message: 'Lidarr did not answer.',
      );
      expect(failed.isRunning, isFalse);
    });
  });
}

List<Map<String, dynamic>> _releaseMaps() {
  final releases = _albumFixture()['releases'] as List<dynamic>;
  return [for (final release in releases) release as Map<String, dynamic>];
}
