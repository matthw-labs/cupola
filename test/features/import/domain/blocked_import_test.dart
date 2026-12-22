import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/import/domain/blocked_import.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/blocked_import_world.dart';

ManualImportItem _clear(int season, int episode) =>
    ManualImportItem.fromJson(cosmosClearFile(season, episode));

ManualImportItem _tape(int n) => ManualImportItem.fromJson(cosmosTapeFile(n));

/// A file at [path] that the arr refused for each of [reasons].
ManualImportItem _refused(String path, [List<String> reasons = const []]) =>
    ManualImportItem.fromJson({
      'path': path,
      'rejections': [
        for (final reason in reasons) {'reason': reason, 'type': 'permanent'},
      ],
    });

void main() {
  group('Sonarr 4 and the samples', () {
    test('a file that is another episode than the grab has its own words', () {
      // Sonarr 4's words when the file is another episode than the one it
      // grabbed. The series name matches, so "the names don't match" would
      // be untrue: the episode is what differs.
      final cause = blockedImportCauseOf([
        'Episode 1x03 was not found in the grabbed release: '
            'Breaking.Bad.S01E01.1080p.WEB-DL.DDP5.1.H.264-CUPOLA',
      ]);
      expect(cause, BlockedImportCause.otherEpisode);
      expect(
        blockedImportExplanation(ServiceKey.sonarr, cause, one: true),
        'The file is another episode than the one Sonarr grabbed, so Sonarr '
        "won't import it on its own.",
      );
      expect(
        blockedImportPlainWords(ServiceKey.sonarr, cause, total: 1, unnamed: 0),
        'Adding it imports it as the episode its name says.',
      );
    });

    test('a download of only samples never claims something went in', () {
      final sample = ManualImportItem.fromJson({
        'path': '/downloads/Elephants.Dream.2006.sample.mkv',
        'movie': {'id': 7, 'title': 'Elephants Dream'},
        'rejections': [
          {'reason': 'Sample', 'type': 'permanent'},
        ],
      });
      final split = splitBlockedImport(ServiceKey.radarr, [sample]);
      expect(split.leftOut, 1);
      expect(split.wentIn, 0);
      expect(
        blockedImportSpentWords(ServiceKey.radarr, one: true, wentIn: false),
        "There's nothing Radarr can import in this download: it holds only "
        'samples or files of other kinds.',
      );
      expect(
        blockedImportSpentWords(ServiceKey.sonarr, one: true, wentIn: true),
        "Sonarr took what this download had and waits for files that aren't "
        'in it. Removing it keeps what went in.',
      );
    });
  });

  group('blockedImportCauseOf', () {
    test("reads the arr's own messages", () {
      expect(
        blockedImportCauseOf([cosmosMessage]),
        BlockedImportCause.namesDontMatch,
      );
      expect(
        blockedImportCauseOf([
          'Found matching movie via grab history, but release was matched to '
              'movie by ID. Manual Import required.',
        ]),
        BlockedImportCause.namesDontMatch,
      );
      expect(
        blockedImportCauseOf(['Not an upgrade for existing episode file(s)']),
        BlockedImportCause.notAnUpgrade,
      );
      expect(
        blockedImportCauseOf(['Unable to parse file']),
        BlockedImportCause.unrecognised,
      );
      // Sonarr 4, live: a season pack whose files' names say no episode.
      expect(
        blockedImportCauseOf([
          'Single episode file contains all episodes in seasons. Review file '
              'name or manually import',
        ]),
        BlockedImportCause.unrecognised,
      );
      expect(
        blockedImportCauseOf(['Unknown Series']),
        BlockedImportCause.unrecognised,
      );
      expect(
        blockedImportCauseOf([
          'One or more episodes expected in this release were not imported '
              'or missing',
        ]),
        BlockedImportCause.incomplete,
      );
      expect(
        blockedImportCauseOf(['Something new', null]),
        BlockedImportCause.unknown,
      );
      expect(blockedImportCauseOf(const []), BlockedImportCause.unknown);
    });

    test('the first message it knows decides', () {
      expect(
        blockedImportCauseOf(['Something new', 'Unable to parse file']),
        BlockedImportCause.unrecognised,
      );
    });
  });

  test("a release's sum of its files is the cause only when nothing else "
      'is', () {
    // Sonarr 4, live: a season pack whose files name no episode, beside a
    // release whose name names no series.
    final pack = ManualImportItem.fromJson({
      'path':
          '/downloads/tv-sonarr/Cupertino.S01.720p.WEB-LAB/cpt.part.one.mkv',
      'relativePath': 'cpt.part.one.mkv',
      'rejections': [
        {
          'type': 'permanent',
          'reason':
              'Single episode file contains all episodes in seasons. Review '
              'file name or manually import',
        },
      ],
    });
    const summary =
        'One or more episodes expected in this release were not imported or '
        'missing from the release';
    const packDownload = BlockedDownload(
      downloadId: 'EE94CCA3',
      title: 'Cupertino.S01.720p.WEB-LAB',
      message: summary,
    );
    const mismatch = BlockedDownload(
      downloadId: 'C70AE8B3',
      title: 'Cupertino.720p.WEB-LAB',
      message:
          'Series title mismatch; automatic import is not possible. Check '
          'the download troubleshooting entry on the wiki for common causes.',
    );

    final messages = blockedImportMessages([packDownload], [pack]);
    expect(messages, [summary, startsWith('Single episode file')]);
    expect(blockedImportCauseOf(messages), BlockedImportCause.unrecognised);
    expect(
      blockedImportCauseOf(blockedImportMessages([packDownload, mismatch], [])),
      BlockedImportCause.namesDontMatch,
    );
    // Nothing else said: the sum is all there is.
    expect(blockedImportCauseOf([summary]), BlockedImportCause.incomplete);
  });

  test("a season pack's unnamed file asks for its episode, never `Add it "
      "anyway` as all of the season's; an unknown release asks for its "
      'series', () {
    // Sonarr 4, live.
    final pack = ManualImportItem.fromJson({
      'path':
          '/downloads/tv-sonarr/Cupertino.S01.720p.WEB-LAB/cpt.part.one.mkv',
      'relativePath': 'cpt.part.one.mkv',
      'series': {'id': 9, 'title': 'Cupertino'},
      'seasonNumber': 1,
      'episodes': [
        for (var n = 1; n <= 8; n++)
          {'id': 600 + n, 'seasonNumber': 1, 'episodeNumber': n},
      ],
      'rejections': [
        {
          'type': 'permanent',
          'reason':
              'Single episode file contains all episodes in seasons. Review '
              'file name or manually import',
        },
      ],
    });
    final unknown = ManualImportItem.fromJson({
      'path': '/downloads/tv-sonarr/Cupertino.720p.WEB-LAB/Cupertino.720p.mkv',
      'relativePath': 'Cupertino.720p.mkv',
      'rejections': [
        {'type': 'permanent', 'reason': 'Unknown Series'},
      ],
    });

    expect(needYouKindOf(ServiceKey.sonarr, pack), NeedYouKind.episode);
    expect(needYouKindOf(ServiceKey.sonarr, unknown), NeedYouKind.identity);
    // The season stays: the row asks for the episode from there.
    expect(pack.episodes, isEmpty);
    expect(pack.seasonNumber, 1);
  });

  test('a file the arr already took from this download stays out, though '
      'Sonarr lists it again while the rest of the pack waits', () {
    // Sonarr 4, live, after E1 and E2 went in from a season pack.
    final taken = ManualImportItem.fromJson({
      'path':
          '/downloads/tv-sonarr/Cupertino.S01.720p.WEB-LAB/cpt.part.one.mkv',
      'relativePath': 'cpt.part.one.mkv',
      'series': {'id': 9, 'title': 'Cupertino'},
      'seasonNumber': 1,
      'rejections': [
        {
          'type': 'permanent',
          'reason': 'Episode file already imported at 10/11/2026 09:11:21',
        },
        {
          'type': 'permanent',
          'reason':
              'Single episode file contains all episodes in seasons. Review '
              'file name or manually import',
        },
      ],
    });

    final split = splitBlockedImport(ServiceKey.sonarr, [taken]);

    expect(split.needYou, isEmpty);
    expect(split.clear, isEmpty);
    expect(split.leftOut, 1);
    expect(split.wentIn, 1);
  });

  test('eighteen downloads stopped for one reason say it once', () {
    expect(
      distinctMessages([cosmosMessage, ' $cosmosMessage', null, '', 'Other']),
      [cosmosMessage, 'Other'],
    );
  });

  group('the words of the eighteen Cosmos downloads', () {
    test('the title counts files', () {
      expect(blockedImportTitle(18), 'Review 18 imports');
      expect(blockedImportTitle(1), 'Review the import');
    });

    test('the sentence under it', () {
      expect(
        blockedImportExplanation(
          ServiceKey.sonarr,
          BlockedImportCause.namesDontMatch,
          one: false,
        ),
        "The file names don't match the series name, so Sonarr won't guess.",
      );
      expect(
        blockedImportExplanation(
          ServiceKey.radarr,
          BlockedImportCause.namesDontMatch,
          one: true,
        ),
        "The file name doesn't match the movie's name, so Radarr won't guess.",
      );
      expect(
        blockedImportExplanation(
          ServiceKey.sonarr,
          BlockedImportCause.unknown,
          one: false,
        ),
        "Sonarr finished them and won't import them on its own.",
      );
    });

    test('in plain words', () {
      expect(
        blockedImportPlainWords(
          ServiceKey.sonarr,
          BlockedImportCause.namesDontMatch,
          title: 'Cosmos Laundromat',
          total: 18,
          unnamed: 6,
        ),
        'Sonarr grabbed these for Cosmos Laundromat, but their names '
        "don't say so. 12 name their episode clearly; 6 don't.",
      );
      expect(
        blockedImportPlainWords(
          ServiceKey.sonarr,
          BlockedImportCause.namesDontMatch,
          total: 3,
          unnamed: 0,
        ),
        'All 3 name their episode clearly.',
      );
      expect(
        blockedImportPlainWords(
          ServiceKey.sonarr,
          BlockedImportCause.unrecognised,
          total: 2,
          unnamed: 2,
        ),
        "Sonarr reads a file's name to know what it is. None of the 2 names "
        'its episode.',
      );
      // No words for a message the app does not know: the arr's own stand.
      expect(
        blockedImportPlainWords(
          ServiceKey.sonarr,
          BlockedImportCause.unknown,
          total: 2,
          unnamed: 0,
        ),
        isNull,
      );
    });
  });

  group('splitBlockedImport', () {
    test('a file is clear only when the arr would take it as it is', () {
      final refused = ManualImportItem.fromJson({
        ...cosmosClearFile(1, 3),
        'path': '/downloads/refused.mkv',
        'rejections': [
          {
            'reason': 'Not an upgrade for existing episode file(s)',
            'type': 'permanent',
          },
        ],
      });
      final sample = ManualImportItem.fromJson({
        ...cosmosClearFile(1, 4),
        'path': '/downloads/sample.mkv',
        'rejections': [
          {'reason': 'Sample', 'type': 'permanent'},
        ],
      });
      final nfo = ManualImportItem.fromJson({
        ...cosmosClearFile(1, 5),
        'path': '/downloads/info.nfo',
      });
      final split = splitBlockedImport(ServiceKey.sonarr, [
        _clear(1, 1),
        _tape(1),
        refused,
        sample,
        nfo,
      ]);
      expect([for (final file in split.clear) file.path], [_clear(1, 1).path]);
      // Matched whole and refused anyway: importing it replaces a file in
      // the library, so it is the user's to decide.
      expect(
        [for (final file in split.needYou) file.path],
        ['/downloads/refused.mkv', _tape(1).path],
      );
      expect(split.leftOut, 2);
    });

    test('what each file that needs the user asks for', () {
      expect(needYouKindOf(ServiceKey.sonarr, _tape(1)), NeedYouKind.episode);
      final unknown = ManualImportItem.fromJson({
        ...cosmosTapeFile(2),
        'series': null,
      });
      expect(needYouKindOf(ServiceKey.sonarr, unknown), NeedYouKind.identity);
      expect(
        needYouKindOf(ServiceKey.sonarr, _clear(1, 1)),
        NeedYouKind.refused,
      );
    });

    test('the sentence under `6 need you`', () {
      expect(
        needYouExplanation(ServiceKey.sonarr, [
          NeedYouKind.episode,
          NeedYouKind.episode,
        ], one: false),
        "Sonarr can't tell which episode these are. Pick the season and "
        'episode for each.',
      );
      expect(
        needYouExplanation(ServiceKey.sonarr, [
          NeedYouKind.episode,
          NeedYouKind.refused,
        ], one: false),
        'Each needs a choice before it can go in.',
      );
    });
  });

  group('the picker', () {
    test('starts on the episode the name carries', () {
      expect(episodeNumberInName('Laundromat.Tapes.E03.720p.WEB.mkv'), 3);
      expect(episodeNumberInName('Show - Ep12 - Title.mkv'), 12);
      expect(episodeNumberInName('Show.Episode.7.mkv'), 7);
      expect(episodeNumberInName('Show.S01E04.mkv'), isNull);
      expect(episodeNumberInName('Something.WEB.mkv'), isNull);
    });

    test('offers the seasons the series has, the specials last', () {
      expect(seasonsOfSeries(cosmosSeries), [1, 2, 3, 0]);
      expect(seasonChipLabel(0), 'Specials');
      expect(seasonChipLabel(2), 'S2');
      expect(seasonsOfSeries(null), isEmpty);
    });
  });

  group('clearQualityLine', () {
    final files = [for (final (s, e) in cosmosClearEpisodes) _clear(s, e)];

    test("J's line: the quality, the language, what each replaces", () {
      expect(
        clearQualityLine(
          files,
          replacing: {for (final file in files) file.path: 'HDTV-720p'},
        ),
        '1080p WEB\u00A0· English\u00A0· each replaces a 720p file',
      );
    });

    test('says only what the files share', () {
      expect(clearQualityLine([files.first, _tape(1)]), 'English');
      expect(
        clearQualityLine(
          files.take(3).toList(),
          replacing: {files.first.path: 'HDTV-720p'},
        ),
        '1080p WEB\u00A0· English\u00A0· 1 replaces a file you have',
      );
    });
  });

  group('after the import', () {
    final files = [for (final (s, e) in cosmosClearEpisodes) _clear(s, e)];
    final replacing = {for (final file in files) file.path: 'HDTV-720p'};

    test('the headline counts what went in', () {
      expect(importHeadline(ServiceKey.sonarr, files), '12 episodes imported');
      expect(
        importHeadline(ServiceKey.sonarr, files, done: false),
        'Importing 12 episodes',
      );
      final movie = ManualImportItem.fromJson({
        'path': '/downloads/bbb.mkv',
        'movie': {'id': 3, 'title': 'Big Buck Bunny'},
      });
      expect(
        importHeadline(ServiceKey.radarr, [movie]),
        'Big Buck Bunny imported',
      );
    });

    test('the sentence names the runs and the step', () {
      expect(
        importedSentence(ServiceKey.sonarr, files, replacing),
        'Cosmos Laundromat S1\u00A0E1–E10 and S2\u00A0E1–E2 are now 1080p.',
      );
      expect(
        importedSentence(ServiceKey.sonarr, [files.first], const {}),
        'Cosmos Laundromat S1\u00A0E1 is in your library.',
      );
      expect(importedStep(files, replacing), (from: '720p', to: '1080p WEB'));
      expect(importedStep(files, const {}), isNull);
    });

    test('a whole season is named by its code', () {
      final whole = [
        for (final (s, e) in cosmosClearEpisodes)
          ManualImportItem.fromJson({
            ...cosmosClearFile(s, e),
            'series': {
              ...cosmosSeries,
              'seasons': [
                {
                  'seasonNumber': 1,
                  'statistics': {'totalEpisodeCount': 10},
                },
                {
                  'seasonNumber': 2,
                  'statistics': {'totalEpisodeCount': 10},
                },
              ],
            },
          }),
      ];
      expect(
        importedSentence(ServiceKey.sonarr, whole, {
          for (final file in whole) file.path: 'HDTV-720p',
        }),
        'Cosmos Laundromat S1 and S2\u00A0E1–E2 are now 1080p.',
      );
    });

    test('a gap starts a new run', () {
      expect(
        episodeRunsLine({
          1: [1, 2, 3, 5],
          3: [7],
        }),
        'S1\u00A0E1–E3, E5 and S3\u00A0E7',
      );
    });

    // A sentence that leads a page shortens a pack (`episodePackLine`); the
    // import's own receipt says exactly what went in.
    test('many seasons keep every run', () {
      expect(
        episodeRunsLine(
          {
            1: [1, 2],
            2: [1, 2, 3],
            3: [1],
            5: [2, 3],
          },
          sizes: {2: 3},
        ),
        'S1\u00A0E1–E2, S2, S3\u00A0E1 and S5\u00A0E2–E3',
      );
    });
  });

  group('compareImportPaths', () {
    int order(String a, String b) => compareImportPaths(a, b);

    test('a numbered name sorts by its number, not its first digit', () {
      expect(order('/album/2. b.flac', '/album/10. a.flac'), isNegative);
    });

    test('a folder sorts by its number, CD2 before CD10', () {
      expect(order('/m/CD2/01.flac', '/m/CD10/01.flac'), isNegative);
    });

    test('the folder decides before the name does', () {
      expect(order('/m/CD2/zz.flac', '/m/CD10/aa.flac'), isNegative);
    });

    test('case does not change the order', () {
      expect(order('/album/a.flac', '/album/B.flac'), isNegative);
      expect(order('/album/B.flac', '/album/a.flac'), isPositive);
    });

    test('a backslash path orders like the same path with slashes', () {
      final backslashed = [r'\m\10. a.flac', r'\m\2. b.flac'];
      final slashed = ['/m/10. a.flac', '/m/2. b.flac'];
      backslashed.sort(compareImportPaths);
      slashed.sort(compareImportPaths);
      expect([
        for (final path in backslashed) path.replaceAll(r'\', '/'),
      ], slashed);
    });

    test('a shuffled set of tracks comes out in track order', () {
      final tracks = [
        for (var n = 1; n <= 17; n++)
          '/album/${n.toString().padLeft(2, '0')}. x.flac',
      ];
      final shuffled = [...tracks]..shuffle(Random(7));
      shuffled.sort(compareImportPaths);
      expect(shuffled, tracks);
    });
  });

  group('importFolderName and importFolderRuns', () {
    test('the folder a file sits in, with either separator', () {
      expect(
        importFolderName(
          "/music/Meteora/CD3 Live In Texas/01. Don't Stay.flac",
        ),
        'CD3 Live In Texas',
      );
      expect(
        importFolderName(
          r"C:\music\Meteora\CD3 Live In Texas\01. Don't Stay.flac",
        ),
        'CD3 Live In Texas',
      );
      expect(importFolderName("01. Don't Stay.flac"), '');
    });

    test('files of two folders make two runs', () {
      final runs = importFolderRuns([
        _refused('/music/A/1.flac'),
        _refused('/music/A/2.flac'),
        _refused('/music/B/1.flac'),
      ]);
      expect([for (final run in runs) run.folder], ['A', 'B']);
      expect([for (final run in runs) run.files.length], [2, 1]);
    });

    test('files of one folder make one run', () {
      final runs = importFolderRuns([
        _refused('/music/A/1.flac'),
        _refused('/music/A/2.flac'),
        _refused('/music/A/3.flac'),
      ]);
      expect(runs.length, 1);
      expect(runs.single.files.length, 3);
    });
  });

  group('layoutNeedYou', () {
    test('refused files with the same reason form one group', () {
      final a = _refused('/d/a.mkv', ['Not an upgrade']);
      final b = _refused('/d/b.mkv', ['Not an upgrade']);
      final other = _refused('/d/other.mkv', ['Unknown format']);
      final episode = _tape(1);
      final c = _refused('/d/c.mkv', ['Not an upgrade']);

      final layout = layoutNeedYou(
        [a, b, other, episode, c],
        [
          NeedYouKind.refused,
          NeedYouKind.refused,
          NeedYouKind.refused,
          NeedYouKind.episode,
          NeedYouKind.refused,
        ],
      );

      expect(layout.groups.length, 1);
      expect(layout.groups.single.files, [a, b, c]);
      expect(layout.groups.single.reasons.length, 1);
      expect(layout.rows, [other, episode]);
    });

    test('refused files whose reasons differ are not grouped', () {
      final a = _refused('/d/a.mkv', ['Not an upgrade']);
      final b = _refused('/d/b.mkv', ['Unknown format']);
      final layout = layoutNeedYou(
        [a, b],
        [NeedYouKind.refused, NeedYouKind.refused],
      );
      expect(layout.groups, isEmpty);
      expect(layout.rows, [a, b]);
    });

    test('refused files with no reasons at all form one group', () {
      final a = _refused('/d/a.mkv');
      final b = _refused('/d/b.mkv');
      final layout = layoutNeedYou(
        [a, b],
        [NeedYouKind.refused, NeedYouKind.refused],
      );
      expect(layout.groups.length, 1);
      expect(layout.groups.single.files, [a, b]);
      expect(layout.groups.single.reasons, isEmpty);
      expect(layout.rows, isEmpty);
    });

    test('mismatched lists throw', () {
      expect(
        () => layoutNeedYou([_refused('/d/a.mkv')], const []),
        throwsAssertionError,
      );
    });
  });

  group('splitBlockedImport order', () {
    test('both lists come out in natural path order from shuffled input', () {
      final split = splitBlockedImport(ServiceKey.sonarr, [
        _clear(2, 1),
        _tape(10),
        _clear(1, 10),
        _tape(2),
        _clear(1, 2),
        _tape(1),
      ]);
      expect(
        [for (final file in split.clear) file.path],
        [_clear(1, 2).path, _clear(1, 10).path, _clear(2, 1).path],
      );
      expect(
        [for (final file in split.needYou) file.path],
        [_tape(1).path, _tape(2).path, _tape(10).path],
      );
    });
  });

  group('the refused group words', () {
    test('the heading counts its files', () {
      expect(refusedGroupTitle(2), '2 files');
    });

    test('the button adds all, or leaves all out once they are in', () {
      expect(refusedGroupAllLabel(allAdded: false), 'Add all');
      expect(refusedGroupAllLabel(allAdded: true), 'Leave all out');
      expect(refusedGroupAllSpoken(3, allAdded: false), 'Add all 3 files');
      expect(refusedGroupAllSpoken(3, allAdded: true), 'Leave all 3 files out');
    });

    test('the refused sentence no longer says each goes in one by one', () {
      expect(
        needYouExplanation(ServiceKey.sonarr, [
          NeedYouKind.refused,
          NeedYouKind.refused,
        ], one: false),
        'Sonarr refused these. They go in only if you add them.',
      );
      expect(
        needYouExplanation(ServiceKey.sonarr, [NeedYouKind.refused], one: true),
        'Sonarr refused it. It goes in only if you add it.',
      );
    });
  });

  group('the bar line', () {
    test('clear and picked both read, with the picked share of clear', () {
      expect(
        blockedImportBarLine(
          clear: 12,
          pickedClear: 12,
          picked: 13,
          needYou: 40,
        ),
        '12 clear\u00A0· 13 picked by you',
      );
    });

    test('no clear files never reads 0 clear', () {
      expect(
        blockedImportBarLine(clear: 0, pickedClear: 0, picked: 89, needYou: 89),
        '89 picked by you',
      );
    });

    test('nothing picked says how many wait for later', () {
      expect(
        blockedImportBarLine(clear: 12, pickedClear: 0, picked: 0, needYou: 6),
        '6 left for later',
      );
    });

    test('nothing needs the user, so no line', () {
      expect(
        blockedImportBarLine(clear: 12, pickedClear: 12, picked: 0, needYou: 0),
        isNull,
      );
    });
  });

  group("the Review's reading words", () {
    test('the sentence names how many downloads are read', () {
      expect(blockedReadingSentence(null), 'Reading the downloads…');
      expect(blockedReadingSentence(1), 'Reading the files of 1 download…');
      expect(blockedReadingSentence(5), 'Reading the files of 5 downloads…');
    });

    test('the progress is a count of two or more downloads only', () {
      expect(blockedReadingProgress(0, 1), isNull);
      expect(blockedReadingProgress(1, 1), isNull);
      expect(blockedReadingProgress(3, 5), '3 of 5 read');
    });

    test('the meta line joins the count and the clock with a dot', () {
      String? meta(int? total, int done, int seconds) =>
          blockedReadingMeta(total: total, done: done, seconds: seconds);

      expect(meta(5, 0, 0), '0 of 5 read');
      expect(meta(5, 3, 2), '3 of 5 read');
      expect(meta(5, 3, 3), '3 of 5 read${dotSeparator}0:03');
      expect(meta(5, 3, 12), '3 of 5 read${dotSeparator}0:12');
      expect(meta(1, 0, 2), isNull);
      expect(meta(1, 0, 12), '0:12');
      expect(meta(null, 0, 2), isNull);
      expect(meta(null, 0, 12), '0:12');
    });

    test('what a screen reader hears grows with the clock', () {
      String spoken(int? total, int done, int seconds) => blockedReadingSpoken(
        total: total,
        done: done,
        seconds: seconds,
        service: ServiceKey.sonarr,
      );

      expect(spoken(5, 0, 0), 'Reading the files of 5 downloads. 0 of 5 read.');
      expect(
        spoken(5, 3, 3),
        'Reading the files of 5 downloads. 3 of 5 read. 3 seconds elapsed.',
      );
      expect(
        spoken(5, 3, 10),
        'Reading the files of 5 downloads. 3 of 5 read. 10 seconds elapsed. '
        '${blockedReadingNote(ServiceKey.sonarr)}',
      );
      expect(spoken(null, 0, 2), 'Reading the downloads.');
      expect(
        spoken(1, 0, 4),
        'Reading the files of 1 download. 4 seconds elapsed.',
      );
    });
  });
}
