/// The downloads an arr finished and would not import: why, how the Review
/// sorts their files, and the words before and after the import.
library;

import 'dart:convert';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/media/domain/quality_words.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One download the arr finished and would not import, as its queue reads it.
class BlockedDownload {
  const BlockedDownload({
    required this.downloadId,
    required this.title,
    this.mediaId,
    this.message,
  });

  /// The download client's id for it, which the arr reads its files by.
  final String downloadId;

  final String title;

  /// The library item the arr grabbed it for: the series, movie or artist.
  final int? mediaId;

  /// What the arr says about it, word for word.
  final String? message;
}

/// A Review of the downloads one arr's connection finished and would not
/// import, as it was read.
class BlockedImportReview {
  const BlockedImportReview({
    this.downloads = const [],
    this.needYouPaths = const [],
    this.needYouKinds = const {},
    this.leftOut = 0,
    this.wentIn = 0,
    this.unread = 0,
    this.replacing = const {},
    this.readTotal,
    this.readDone = 0,
  });

  /// The blocked downloads, in the queue's order.
  final List<BlockedDownload> downloads;

  /// The files that needed the user when they were read, in their order. A
  /// file keeps its place among them once the user has placed it.
  final List<String> needYouPaths;

  /// By path, what each of them needed when read: a file the user placed
  /// keeps the question it was asked.
  final Map<String, NeedYouKind> needYouKinds;

  /// Samples and files of a kind the arr does not import: they stay where
  /// they are.
  final int leftOut;

  /// Of [leftOut], the files the arr already took: `Nothing left to import`
  /// says something went in only when one did.
  final int wentIn;

  /// Downloads whose files the arr would not list.
  final int unread;

  /// By path, the quality of the library file each file replaces
  /// (`HDTV-720p`).
  final Map<String, String> replacing;

  /// The downloads the read was asked for, once the queue has said how many
  /// there are; null while it is still asking.
  final int? readTotal;

  /// Of [readTotal], the downloads whose files have been read or failed to
  /// be read.
  final int readDone;
}

/// Why the arr stopped, read from its own message.
enum BlockedImportCause {
  /// The arr knows the title from its grab, but the names do not say it
  /// (`…matched to series by ID. Automatic import is not possible.`).
  namesDontMatch,

  /// The file is no better than the one the library has.
  notAnUpgrade,

  /// The file is another episode than the one the arr grabbed
  /// (`Episode 1x03 was not found in the grabbed release`, Sonarr 4).
  otherEpisode,

  /// The names do not say what the files are.
  unrecognised,

  /// The download holds fewer files than the arr expected.
  incomplete,

  /// A message the app has no words for: it is shown as the arr wrote it.
  unknown,
}

final _causes = <(RegExp, BlockedImportCause)>[
  (
    RegExp(
      r'matched to (series|movie|artist|author) by id|title mismatch|'
      r'was unexpected considering',
      caseSensitive: false,
    ),
    BlockedImportCause.namesDontMatch,
  ),
  (
    RegExp(r'not (a|an) (custom format )?upgrade', caseSensitive: false),
    BlockedImportCause.notAnUpgrade,
  ),
  (
    RegExp(r'was not found in the grabbed release', caseSensitive: false),
    BlockedImportCause.otherEpisode,
  ),
  (
    RegExp(
      r'unable to (parse|identify|determine)|unknown (series|movie|artist)|'
      r'invalid season or episode|contains all episodes in seasons',
      caseSensitive: false,
    ),
    BlockedImportCause.unrecognised,
  ),
  (
    RegExp(
      r'not imported or missing|no files found are eligible|'
      r'missing from the release',
      caseSensitive: false,
    ),
    BlockedImportCause.incomplete,
  ),
];

/// The first cause the app recognises among [messages], in their order.
/// `incomplete` only when nothing else is recognised: Sonarr writes `One or
/// more episodes expected in this release were not imported` over any
/// release some of whose files stayed out, so it is the sum of the files'
/// causes, not one of its own.
BlockedImportCause blockedImportCauseOf(Iterable<String?> messages) {
  var incomplete = false;
  for (final message in messages) {
    if (message == null) continue;
    for (final (pattern, cause) in _causes) {
      if (!pattern.hasMatch(message)) continue;
      if (cause != BlockedImportCause.incomplete) return cause;
      incomplete = true;
    }
  }
  return incomplete
      ? BlockedImportCause.incomplete
      : BlockedImportCause.unknown;
}

/// [messages] once each, in their order: eighteen downloads stopped for one
/// reason say it once.
List<String> distinctMessages(Iterable<String?> messages) {
  final seen = <String>{};
  return [
    for (final message in messages)
      if (message != null &&
          message.trim().isNotEmpty &&
          seen.add(message.trim()))
        message.trim(),
  ];
}

/// What the arr said, once each: of each of [downloads], then of each of
/// [files] the Review shows, whose words carry the cause when a download's
/// own line is only their sum.
List<String> blockedImportMessages(
  Iterable<BlockedDownload> downloads,
  Iterable<ManualImportItem> files,
) => distinctMessages([
  for (final download in downloads) download.message,
  for (final file in files)
    for (final rejection in file.rejections) rejection.reason,
]);

/// Under `Nothing left to import`, when nothing in the arr's downloads can go
/// in any more.
///
/// When some of it went in ([wentIn]): Sonarr keeps a season pack queued until
/// every episode it expected arrives, and the rest are not in it. When none
/// did, the downloads hold only samples or files of a kind the arr does not
/// import, and saying "took what this download had" would claim an import
/// that never happened.
String blockedImportSpentWords(
  ServiceKey service, {
  required bool one,
  required bool wentIn,
}) {
  final arr = service.title;
  if (!wentIn) {
    return one
        ? "There's nothing $arr can import in this download: it holds only "
              'samples or files of other kinds.'
        : "There's nothing $arr can import in these downloads: they hold only "
              'samples or files of other kinds.';
  }
  return one
      ? "$arr took what this download had and waits for files that aren't in "
            'it. Removing it keeps what went in.'
      : "$arr took what these downloads had and waits for files that aren't "
            'in them. Removing them keeps what went in.';
}

/// How long the Review's read has run before its clock is shown.
const Duration blockedReadingClockAfter = Duration(seconds: 3);

/// How long the read has run before the page says why it can take a while.
const Duration blockedReadingNoteAfter = Duration(seconds: 10);

/// The sentence while the Review reads each download's files.
String blockedReadingSentence(int? total) => '${_readingWords(total)}…';

String _readingWords(int? total) => switch (total) {
  null => 'Reading the downloads',
  1 => 'Reading the files of 1 download',
  _ => 'Reading the files of $total downloads',
};

/// `3 of 5 read`, or null when there is one download or fewer: a count of one
/// says nothing the sentence does not.
String? blockedReadingProgress(int done, int total) =>
    total <= 1 ? null : '$done of $total read';

/// The line under a reading sentence: the progress and the clock joined by a
/// dot. The clock joins from three seconds on. Null when neither is shown, so
/// the page draws no line.
String? readingMeta({required int seconds, String? progress}) {
  final elapsed = Duration(seconds: seconds);
  final parts = [
    ?progress,
    if (elapsed >= blockedReadingClockAfter) formatElapsed(elapsed),
  ];
  return parts.isEmpty ? null : parts.join(dotSeparator);
}

/// The line under the sentence for a blocked Review's read.
String? blockedReadingMeta({
  required int? total,
  required int done,
  required int seconds,
}) => readingMeta(
  seconds: seconds,
  progress: total == null ? null : blockedReadingProgress(done, total),
);

/// What the page says under the sentence once the read has gone on for ten
/// seconds: an arr reads every file of a big download before it answers.
String blockedReadingNote(ServiceKey service) =>
    '${service.title} checks every file before it answers. A large download '
    'can take a few minutes.';

/// The whole waiting row as a screen reader hears it: the sentence without
/// its ellipsis, the progress, the clock from three seconds on, and the
/// explanation from ten.
String readingSpoken({
  required String sentence,
  required int seconds,
  required String note,
  String? progress,
}) {
  final elapsed = Duration(seconds: seconds);
  final words = sentence.endsWith('…')
      ? sentence.substring(0, sentence.length - 1)
      : sentence;
  return [
    '$words.',
    if (progress != null) '$progress.',
    if (elapsed >= blockedReadingClockAfter)
      '${formatElapsedForSpeech(elapsed)} elapsed.',
    if (elapsed >= blockedReadingNoteAfter) note,
  ].join(' ');
}

/// The blocked Review's waiting row as a screen reader hears it.
String blockedReadingSpoken({
  required int? total,
  required int done,
  required int seconds,
  required ServiceKey service,
}) => readingSpoken(
  sentence: blockedReadingSentence(total),
  progress: total == null ? null : blockedReadingProgress(done, total),
  seconds: seconds,
  note: blockedReadingNote(service),
);

/// `Review 18 imports`: one import per file.
String blockedImportTitle(int files) =>
    files == 1 ? 'Review the import' : 'Review $files imports';

/// What the bar says on its left: how many files are clear and how many of
/// those the user picked, then how many the user picked from the ones that
/// need a choice. A part with no files is left out rather than read as `0`,
/// so the bar never says `0 clear` when nothing was clear to begin with.
/// Null when nothing needs the user at all.
String? blockedImportBarLine({
  required int clear,
  required int pickedClear,
  required int picked,
  required int needYou,
}) {
  if (picked > 0 && clear == 0) return '$picked picked by you';
  if (picked > 0) return '$pickedClear clear\u00A0· $picked picked by you';
  if (needYou == 0) return null;
  return '$needYou left for later';
}

/// What the arr calls the title it grabbed, in a sentence.
String _titleNoun(ServiceKey service) => switch (service) {
  ServiceKey.radarr => "movie's name",
  ServiceKey.lidarr => "artist's name",
  ServiceKey.readarr => "author's name",
  _ => 'series name',
};

/// What one file is, to the arr.
String _unit(ServiceKey service) => switch (service) {
  ServiceKey.radarr => 'movie',
  ServiceKey.lidarr => 'track',
  ServiceKey.readarr => 'book',
  _ => 'episode',
};

/// The sentence under the title: why the arr stopped, simply.
String blockedImportExplanation(
  ServiceKey service,
  BlockedImportCause cause, {
  required bool one,
}) {
  final arr = service.title;
  return switch (cause) {
    BlockedImportCause.namesDontMatch =>
      one
          ? "The file name doesn't match the ${_titleNoun(service)}, so $arr "
                "won't guess."
          : "The file names don't match the ${_titleNoun(service)}, so $arr "
                "won't guess.",
    BlockedImportCause.notAnUpgrade =>
      one
          ? "It's no better than the file $arr already has, so $arr won't "
                'replace it.'
          : "They're no better than the files $arr already has, so $arr "
                "won't replace them.",
    BlockedImportCause.otherEpisode =>
      one
          ? 'The file is another episode than the one $arr grabbed, so $arr '
                "won't import it on its own."
          : 'The files are other episodes than the ones $arr grabbed, so '
                "$arr won't import them on its own.",
    BlockedImportCause.unrecognised =>
      one
          ? "$arr can't tell what this file is from its name."
          : "$arr can't tell what these files are from their names.",
    BlockedImportCause.incomplete =>
      "Some files $arr expected aren't in the download.",
    BlockedImportCause.unknown =>
      one
          ? "$arr finished it and won't import it on its own."
          : "$arr finished them and won't import them on its own.",
  };
}

/// `In plain words`, under what the arr says: the cause for someone who
/// never read the arr's FAQ, and how many files say what they are. Null for a
/// message the app has no words for.
///
/// [title] is the one title every file was grabbed for, when they share one;
/// [unnamed] is how many of the [total] files do not say which one they are.
String? blockedImportPlainWords(
  ServiceKey service,
  BlockedImportCause cause, {
  String? title,
  required int total,
  required int unnamed,
}) {
  final arr = service.title;
  final unit = _unit(service);
  final named = total - unnamed;
  final counted = total == 1
      ? (unnamed == 0
            ? 'Its name says which $unit it is.'
            : "Its name doesn't say which $unit it is.")
      : unnamed == 0
      ? 'All $total name their $unit clearly.'
      : named == 0
      ? 'None of the $total names its $unit.'
      : '$named name their $unit clearly; $unnamed '
            "${unnamed == 1 ? "doesn't" : "don't"}.";
  return switch (cause) {
    BlockedImportCause.namesDontMatch => [
      if (title != null)
        total == 1
            ? "$arr grabbed it for $title, but its name doesn't say so."
            : "$arr grabbed these for $title, but their names don't say so.",
      counted,
    ].join(' '),
    BlockedImportCause.unrecognised => [
      "$arr reads a file's name to know what it is.",
      counted,
    ].join(' '),
    BlockedImportCause.notAnUpgrade =>
      '$arr keeps the file it has unless the new one is better. Importing '
          '${total == 1 ? 'this one' : 'these'} replaces it anyway.',
    BlockedImportCause.otherEpisode =>
      total == 1
          ? 'Adding it imports it as the episode its name says.'
          : 'Adding them imports each as the episode its name says.',
    BlockedImportCause.incomplete => 'The files that are here can still go in.',
    BlockedImportCause.unknown => null,
  };
}

/// What a file the user has to look at is missing.
enum NeedYouKind {
  /// Sonarr knows the series but not the episode: the season and episode
  /// are picked on the row.
  episode,

  /// The arr does not know what the file is: the title is chosen in the
  /// match sheet.
  identity,

  /// Everything is known, and the arr refused it anyway (not an upgrade, a
  /// file it would not take): it goes in only when the user says so.
  refused,
}

/// Which choice [item] needs.
NeedYouKind needYouKindOf(ServiceKey service, ManualImportItem item) {
  // A file the arr cannot name is never refused, whatever it mapped it to:
  // Sonarr maps a season pack's unnamed file to every episode of the season,
  // and `Add it anyway` would import it as all of them.
  if (!item.hasBlockingRequirementsFor(service) &&
      !item.hasBlockingIdentityRejection) {
    return NeedYouKind.refused;
  }
  if (service == ServiceKey.sonarr &&
      (intOrNull(item.series?['id']) ?? 0) > 0) {
    return NeedYouKind.episode;
  }
  return NeedYouKind.identity;
}

/// The files of a Review, sorted once when they are read: those that can go
/// in as they are, those that need the user, and how many stay where they are
/// (samples and files of a kind the arr does not import).
typedef BlockedImportSplit = ({
  List<ManualImportItem> clear,
  List<ManualImportItem> needYou,
  int leftOut,
  int wentIn,
});

/// Whether [char] is an ASCII digit.
bool _isDigitUnit(int char) => char >= 0x30 && char <= 0x39;

/// Compares [a] and [b] the way a folder listing reads: case-insensitively,
/// with each run of digits compared by its value, so `2` sorts before `10`.
/// Plain code units decide everything else.
int _naturalCompare(String a, String b) {
  final la = a.toLowerCase();
  final lb = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < la.length && j < lb.length) {
    final ca = la.codeUnitAt(i);
    final cb = lb.codeUnitAt(j);
    if (_isDigitUnit(ca) && _isDigitUnit(cb)) {
      var endA = i;
      while (endA < la.length && _isDigitUnit(la.codeUnitAt(endA))) {
        endA++;
      }
      var endB = j;
      while (endB < lb.length && _isDigitUnit(lb.codeUnitAt(endB))) {
        endB++;
      }
      // Leading zeros do not make a number bigger: `03` and `3` are equal.
      var startA = i;
      while (startA < endA - 1 && la.codeUnitAt(startA) == 0x30) {
        startA++;
      }
      var startB = j;
      while (startB < endB - 1 && lb.codeUnitAt(startB) == 0x30) {
        startB++;
      }
      final lengthA = endA - startA;
      final lengthB = endB - startB;
      if (lengthA != lengthB) return lengthA.compareTo(lengthB);
      final digits = la
          .substring(startA, endA)
          .compareTo(lb.substring(startB, endB));
      if (digits != 0) return digits;
      i = endA;
      j = endB;
    } else {
      if (ca != cb) return ca.compareTo(cb);
      i++;
      j++;
    }
  }
  return (la.length - i).compareTo(lb.length - j);
}

/// [path] with every backslash read as a slash, so a Windows arr's paths
/// compare and split like a POSIX one's.
String _slashed(String path) => path.replaceAll(r'\', '/');

/// The folder a [path] sits in, its whole parent path, with either
/// separator. Empty for a bare file name.
String _parentOf(String path) {
  final slashed = _slashed(path);
  final cut = slashed.lastIndexOf('/');
  return cut < 0 ? '' : slashed.substring(0, cut);
}

/// The order a person expects from a folder listing: the folders first, then
/// the file names, each compared naturally (`2. b` before `10. a`, `CD2`
/// before `CD10`) and without case. Two paths that read the same are ordered
/// by their plain text, so the order is total and the same on every run.
///
/// The arr answers in the order it scanned the disk, which is no order a
/// person reads, so the Review sorts by this.
int compareImportPaths(String a, String b) {
  final folders = _naturalCompare(_parentOf(a), _parentOf(b));
  if (folders != 0) return folders;
  final names = _naturalCompare(_nameOf(a), _nameOf(b));
  if (names != 0) return names;
  return a.compareTo(b);
}

/// The file name at the end of [path], with either separator.
String _nameOf(String path) {
  final slashed = _slashed(path);
  return slashed.substring(slashed.lastIndexOf('/') + 1);
}

/// The name of the folder [path] sits in (`CD3 Live In Texas`), the last
/// segment of its parent, with either separator. Empty when the file has no
/// folder, which is how a Review shows a file the arr listed at its root.
String importFolderName(String path) {
  final parent = _parentOf(path);
  return parent.substring(parent.lastIndexOf('/') + 1);
}

/// The files of one folder that the Review lists one after another, under a
/// heading that names the folder.
typedef ImportFolderRun = ({String folder, List<ManualImportItem> files});

/// Splits [files] into runs: consecutive files that share the same parent
/// folder, in their order. Folders are compared whole, so two folders with
/// the same name in different parents are two runs. The caller sorts [files]
/// first, because a run is only what the order puts side by side.
List<ImportFolderRun> importFolderRuns(List<ManualImportItem> files) {
  final runs = <ImportFolderRun>[];
  String? current;
  for (final file in files) {
    final parent = _parentOf(file.path);
    if (current == null || parent != current) {
      current = parent;
      runs.add((folder: importFolderName(file.path), files: []));
    }
    runs.last.files.add(file);
  }
  return runs;
}

/// Refused files that share their reasons, shown as one decision: the reason
/// is said once and the person decides for all of them, instead of the same
/// sentence on every row. A group only exists for two or more files and is
/// never preselected: a refused file goes in only when the person adds it.
typedef RefusedGroup = ({List<String> reasons, List<ManualImportItem> files});

/// The Review's needs-you list, split into the rows that stand alone and the
/// groups of refused files.
typedef NeedYouLayout = ({
  List<ManualImportItem> rows,
  List<RefusedGroup> groups,
});

/// The reasons a refused [item] carries, trimmed and once each, in the order
/// they appear on the file. Two files share a group only when these match.
List<String> _refusedReasons(ManualImportItem item) {
  final seen = <String>{};
  return [
    for (final rejection in item.rejections)
      if (rejection.reason.trim() case final reason
          when reason.isNotEmpty && seen.add(reason))
        reason,
  ];
}

/// Lays out the needs-you files of a Review. [kinds] is parallel to
/// [needYou]: `kinds[i]` is what `needYou[i]` needs. Refused files with the
/// same reasons form one [RefusedGroup] when there are two or more of them,
/// in the order their first file appears; every other file stays in `rows`,
/// in the order given.
NeedYouLayout layoutNeedYou(
  List<ManualImportItem> needYou,
  List<NeedYouKind> kinds,
) {
  assert(
    needYou.length == kinds.length,
    'each needs-you file has exactly one kind',
  );
  // The key is the reasons as JSON, so a reason containing a separator
  // cannot make two different lists read the same.
  String keyOf(ManualImportItem item) => jsonEncode(_refusedReasons(item));

  final counts = <String, int>{};
  for (var i = 0; i < needYou.length; i++) {
    if (kinds[i] != NeedYouKind.refused) continue;
    final key = keyOf(needYou[i]);
    counts[key] = (counts[key] ?? 0) + 1;
  }

  final rows = <ManualImportItem>[];
  final groupReasons = <String, List<String>>{};
  final groupFiles = <String, List<ManualImportItem>>{};
  for (var i = 0; i < needYou.length; i++) {
    final item = needYou[i];
    final key = kinds[i] == NeedYouKind.refused ? keyOf(item) : null;
    if (key == null || counts[key]! < 2) {
      rows.add(item);
      continue;
    }
    groupReasons.putIfAbsent(key, () => _refusedReasons(item));
    groupFiles.putIfAbsent(key, () => []).add(item);
  }
  final groups = [
    for (final key in groupFiles.keys)
      (reasons: groupReasons[key]!, files: groupFiles[key]!),
  ];
  return (rows: rows, groups: groups);
}

/// Sorts [items] for the Review. A file is clear only when the arr would
/// take it as it is: matched whole and refused for nothing. A file the arr
/// refused (not an upgrade) needs the user even when matched, since
/// importing it replaces a file in the library. Both lists come out in folder
/// and name order, numbers by value, because the arr lists them in the order
/// it scanned them.
BlockedImportSplit splitBlockedImport(
  ServiceKey service,
  Iterable<ManualImportItem> items,
) {
  final clear = <ManualImportItem>[];
  final needYou = <ManualImportItem>[];
  var leftOut = 0;
  var wentIn = 0;
  for (final item in items) {
    if (item.isAlreadyImported || item.wasImportedFromHere) {
      leftOut++;
      wentIn++;
    } else if (!manualImportIsSupportedFile(service, item) || item.isSample) {
      leftOut++;
    } else if (item.isReadyForImportFor(service) &&
        !item.rejections.any((rejection) => rejection.isPermanent)) {
      clear.add(item);
    } else {
      needYou.add(item);
    }
  }
  clear.sort((a, b) => compareImportPaths(a.path, b.path));
  needYou.sort((a, b) => compareImportPaths(a.path, b.path));
  return (clear: clear, needYou: needYou, leftOut: leftOut, wentIn: wentIn);
}

/// The explanation under `6 need you`: what each row asks for.
String needYouExplanation(
  ServiceKey service,
  Iterable<NeedYouKind> kinds, {
  required bool one,
}) {
  final arr = service.title;
  final distinct = kinds.toSet();
  if (distinct.length != 1) return 'Each needs a choice before it can go in.';
  return switch (distinct.single) {
    NeedYouKind.episode =>
      one
          ? "$arr can't tell which episode this is. Pick the season and "
                'episode.'
          : "$arr can't tell which episode these are. Pick the season and "
                'episode for each.',
    NeedYouKind.identity =>
      one
          ? "$arr can't tell what this is. Pick the ${_unitTitle(service)}."
          : "$arr can't tell what these are. Pick the ${_unitTitle(service)} "
                'for each.',
    NeedYouKind.refused =>
      one
          ? '$arr refused it. It goes in only if you add it.'
          : '$arr refused these. They go in only if you add them.',
  };
}

/// The heading of a group of refused files: `2 files`. A group holds two or
/// more, so the count never reads as one file.
String refusedGroupTitle(int files) => '$files files';

/// The button that adds every file of a refused group, or takes them all back.
String refusedGroupAllLabel({required bool allAdded}) =>
    allAdded ? 'Leave all out' : 'Add all';

/// What the group's button says aloud, naming how many files it covers.
String refusedGroupAllSpoken(int files, {required bool allAdded}) =>
    allAdded ? 'Leave all $files files out' : 'Add all $files files';

String _unitTitle(ServiceKey service) => switch (service) {
  ServiceKey.radarr => 'movie',
  ServiceKey.lidarr => 'album',
  ServiceKey.readarr => 'book',
  _ => 'series',
};

/// The episode number a file's name carries without its season
/// (`Laundromat.Tapes.E03.720p` is 3), to start the picker on.
int? episodeNumberInName(String name) {
  final match = RegExp(
    r'(?:^|[^a-z0-9])(?:e|ep|episode)[ ._-]?(\d{1,3})(?![0-9])',
    caseSensitive: false,
  ).firstMatch(name);
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// A series' seasons as its payload lists them, the specials last.
List<int> seasonsOfSeries(Map<String, dynamic>? series) {
  final seasons = <int>{
    for (final season in jsonObjects(series?['seasons'], (each) => each))
      ?intOrNull(season['seasonNumber']),
  }.toList()..sort();
  if (seasons.remove(0)) seasons.add(0);
  return seasons;
}

/// A file's name without its extension, as J draws it:
/// `Kosmische.Wasserette.S01E01.1080p.WEB`. The extension is the same on
/// every row, and on a phone it is what pushes the episode code into the
/// ellipsis.
String fileStem(ManualImportItem item) {
  final name = item.fileName;
  final dot = name.lastIndexOf('.');
  return dot > 0 && name.length - dot <= 5 ? name.substring(0, dot) : name;
}

/// `S1`, or `Specials` for season 0.
String seasonChipLabel(int season) =>
    season == 0 ? 'Specials' : formatSeasonCode(season);

/// The resolution a quality name holds (`WEBDL-720p` is `720p`).
String? resolutionOf(String? qualityName) =>
    RegExp(r'\d{3,4}p').firstMatch(qualityName ?? '')?.group(0);

/// The quality of one group of clear files, in the page's words:
/// `1080p WEB · English · each replaces a 720p file`. A part the files do not
/// share is left out. [replacing] holds, by path, the quality of the library
/// file each one replaces.
String? clearQualityLine(
  List<ManualImportItem> files, {
  Map<String, String> replacing = const {},
}) {
  if (files.isEmpty) return null;
  String? shared(String? Function(ManualImportItem file) read) {
    final first = read(files.first);
    return files.every((file) => read(file) == first) ? first : null;
  }

  final quality = shared(
    (file) => file.qualityLabel == 'Unknown' ? null : file.qualityLabel,
  );
  final language = shared(
    (file) => file.languageLabel == 'Original' ? null : file.languageLabel,
  );
  final replaced = [
    for (final file in files)
      if (replacing[file.path] case final old?) resolutionOf(old) ?? old,
  ];
  String? replaces;
  if (replaced.isNotEmpty) {
    final same = replaced.every((old) => old == replaced.first);
    if (replaced.length == files.length && same) {
      replaces = files.length == 1
          ? 'replaces a ${replaced.first} file'
          : 'each replaces a ${replaced.first} file';
    } else {
      replaces = replaced.length == 1
          ? '1 replaces a file you have'
          : '${replaced.length} replace files you have';
    }
  }
  final parts = [
    if (quality != null) qualityWords(quality),
    ?language,
    ?replaces,
  ];
  return parts.isEmpty ? null : parts.join(dotSeparator);
}

/// What a clear row says first: `S1 E1`, `Track 3`, or for a movie its
/// quality and size.
String clearRowLabel(ServiceKey service, ManualImportItem item) {
  final identity = manualImportIdentityFor(service, item);
  if (service != ServiceKey.radarr && identity.code != null) {
    return identity.code!;
  }
  final quality = item.qualityLabel == 'Unknown'
      ? null
      : qualityWords(item.qualityLabel);
  return quality ?? item.fileName;
}

/// Season → episode numbers, for the episodes [files] carry.
Map<int, List<int>> episodesBySeason(Iterable<ManualImportItem> files) {
  final seasons = <int, Set<int>>{};
  for (final file in files) {
    for (final episode in file.episodes) {
      final season = intOrNull(episode['seasonNumber']);
      final number = intOrNull(episode['episodeNumber']);
      if (season == null || number == null) continue;
      seasons.putIfAbsent(season, () => {}).add(number);
    }
  }
  final ordered = seasons.keys.toList()..sort();
  return {
    for (final season in ordered) season: seasons[season]!.toList()..sort(),
  };
}

/// Each season's number of episodes, as a series' payload states it.
Map<int, int> seasonSizesOf(Map<String, dynamic>? series) {
  final sizes = <int, int>{};
  for (final season in jsonObjects(series?['seasons'], (each) => each)) {
    final number = intOrNull(season['seasonNumber']);
    final total =
        intOrNull(mapOrNull(season['statistics'])?['totalEpisodeCount']) ?? 0;
    if (number != null && total > 0) sizes[number] = total;
  }
  return sizes;
}

/// `12 episodes imported`, `Big Buck Bunny imported`, `3 movies imported`;
/// while it runs, `Importing 12 episodes`.
String importHeadline(
  ServiceKey service,
  List<ManualImportItem> files, {
  bool done = true,
}) {
  final String what;
  switch (service) {
    case ServiceKey.sonarr:
      final count = files.fold<int>(
        0,
        (sum, file) => sum + (file.episodes.isEmpty ? 1 : file.episodes.length),
      );
      what = count == 1 ? '1 episode' : '$count episodes';
    case ServiceKey.radarr:
      what = files.length == 1
          ? manualImportGroupTitle(service, files.single)
          : '${files.length} movies';
    case ServiceKey.readarr:
      what = files.length == 1
          ? (stringOrNull(files.single.book?['title']) ??
                manualImportGroupTitle(service, files.single))
          : '${files.length} books';
    case _:
      final count = files.fold<int>(
        0,
        (sum, file) => sum + (file.tracks.isEmpty ? 1 : file.tracks.length),
      );
      what = count == 1 ? '1 track' : '$count tracks';
  }
  return done ? '$what imported' : 'Importing $what';
}

/// The step the import took, when every file replaced one at a single
/// resolution and arrived at a single quality: (`720p`, `1080p WEB`).
({String from, String to})? importedStep(
  List<ManualImportItem> files,
  Map<String, String> replacing,
) {
  if (files.isEmpty) return null;
  final old = {for (final file in files) resolutionOf(replacing[file.path])};
  final next = {
    for (final file in files)
      file.qualityLabel == 'Unknown' ? null : file.qualityLabel,
  };
  if (old.length != 1 || next.length != 1) return null;
  final from = old.single;
  final to = next.single;
  if (from == null || to == null) return null;
  return (from: from, to: qualityWords(to));
}

/// The sentence under the headline, for files of one title: `Cosmos
/// Laundromat S1 E1–E10 and S2 E1–E2 are now 1080p.`, or `… are in your
/// library.` when nothing was replaced. Null across several titles.
String? importedSentence(
  ServiceKey service,
  List<ManualImportItem> files,
  Map<String, String> replacing,
) {
  if (files.isEmpty) return null;
  final titles = {
    for (final file in files) manualImportGroupTitle(service, file),
  };
  if (titles.length != 1) return null;
  final title = titles.single;
  final step = importedStep(files, replacing);
  final now = step == null ? null : resolutionOf(step.to) ?? step.to;
  if (service == ServiceKey.sonarr) {
    final runs = episodeRunsLine(
      episodesBySeason(files),
      sizes: seasonSizesOf(files.first.series),
    );
    final subject = runs == null ? title : '$title $runs';
    final episodes = episodesBySeason(
      files,
    ).values.fold<int>(0, (sum, numbers) => sum + numbers.length);
    final verb = runs != null && episodes > 1 ? 'are' : 'is';
    return now == null
        ? '$subject $verb in your library.'
        : '$subject $verb now $now.';
  }
  if (service == ServiceKey.readarr && files.length == 1) {
    final bookTitle = stringOrNull(files.single.book?['title']) ?? title;
    return now == null
        ? '$bookTitle is in your library.'
        : '$bookTitle is now $now.';
  }
  if (service == ServiceKey.radarr && files.length == 1) {
    return now == null ? null : '$title is now $now.';
  }
  return now == null ? '$title is in your library.' : '$title is now $now.';
}
