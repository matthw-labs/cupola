/// What the four \*arr Overviews (Radarr, Sonarr, Lidarr, Readarr) read the
/// same way, said once: the shape of a Needs you or Wanted row, of a History today
/// row, and the readings of an \*arr record they are made from.
///
/// Per service stay the enum of faults (its members differ), what a record's
/// subject is (`arrPrimaryMediaTitle`, `sonarrRecordSubject`, `readarrRecordTitle`
/// read different fields), and `*QueueFaults`, which are not one function:
/// Sonarr folds by download and names a pack, Lidarr by album.
library;

import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart' show formatRelativeDateTime;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/release_utils.dart';
import 'package:cupola/features/activity/domain/global_activity_status.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

/// Parses an \*arr ISO timestamp into local time, or null when it is absent or
/// unreadable.
///
/// Local, always: every window on an Overview is a run of local calendar days,
/// and an \*arr answers in UTC. For a real instant only (`added`, a history
/// `date`): a release date is a day, and reads through `arrCalendarDate`.
DateTime? parseLocalInstant(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  final parsed = DateTime.tryParse(value);
  return parsed?.toLocal();
}

/// The name of a history record's quality (`Bluray-1080p`, or `epub` for a
/// book: Readarr's quality names are formats), or null when it carries none.
String? historyQualityName(dynamic value) {
  final quality = mapOrNull(value);
  if (quality == null) return stringOrNull(value);
  return stringOrNull(mapOrNull(quality['quality'])?['name']) ??
      stringOrNull(quality['name']);
}

/// The size a history record states, in bytes, or null when it states none or
/// a size that is not one.
int? historyRecordBytes(Map<String, dynamic> record) {
  final bytes =
      intOrNull(record['size']) ??
      intOrNull(mapOrNull(record['data'])?['size']);
  if (bytes == null || bytes <= 0) return null;
  return bytes;
}

/// [historyRecordBytes] as words (`8.4 GB`), or null.
String? historyRecordSize(Map<String, dynamic> record) {
  final bytes = historyRecordBytes(record);
  return bytes == null ? null : formatReleaseSize(bytes);
}

/// Whether [record], a raw `/queue` record, says its transfer is not moving.
///
/// The substring `stall` in the error, the status or a status message: the
/// \*arr's own words for it vary by client. Not `ArrQueueEntry`'s test, which
/// looks for `stalled` or `no connections` in the error and the messages only:
/// that one decides a queue row's colour, this one a Needs you fault, and
/// the two do not agree on `status`.
bool isStalledRecord(Map<String, dynamic> record) {
  final haystack = [
    stringOrNull(record['errorMessage']),
    stringOrNull(record['status']),
    ...extractArrStatusMessages(record['statusMessages']),
  ].whereType<String>().join(' ').toLowerCase();
  return haystack.contains('stall');
}

/// Whether [record], a raw `/queue` record, is a download the \*arr could not
/// import.
///
/// The canonical "Unable to Import Automatically" arrives as a pending import
/// carrying a status message, which is how the service says a human has to
/// look at it: see `arrQueueSeverity`. One it can tie to no single title of the
/// library is complete at its client and never became a pending import: it
/// carries the message, and the state of a download under way.
bool isImportFaultRecord(Map<String, dynamic> record) {
  final state = stringOrNull(record['trackedDownloadState'])?.toLowerCase();
  if (state == 'failed' ||
      state == 'failedpending' ||
      state == 'importfailed' ||
      state == 'importblocked') {
    return true;
  }
  final complete =
      state == 'downloading' &&
      stringOrNull(record['status'])?.toLowerCase() == 'completed';
  return (state == 'importpending' || complete) &&
      arrQueueSeverity(record) != ArrQueueSeverity.ok;
}

/// What a kind of fault says about itself: its tone and its mark.
///
/// Each \*arr has its own enum of them, because their members differ
/// (Sonarr's missing episodes, Readarr's missing books), and each member
/// carries its tone: two of the faults are amber and the backlog is neutral,
/// and collapsing them into one "attention" colour is how a library with a
/// normal wishlist ends up wearing the same amber as a broken import.
abstract interface class ArrAttentionKind {
  StatusTone get tone;
  IconData get icon;
}

/// One row of Needs you or Wanted: what happened, to what, and when.
///
/// Every row leads somewhere: a download's own page for one stuck or failed
/// download, the Queue tab for the several a folded row stands for, the
/// Wanted tab for the backlog. What the \*arr can do about a download it
/// cannot import (a retry, a manual import) is not a call this client makes,
/// so no row carries a verb: the page it opens does.
@immutable
class ArrAttentionItem<K extends ArrAttentionKind> {
  const ArrAttentionItem({
    required this.kind,
    required this.headline,
    required this.detail,
    this.door,
    this.subject,
    this.count = 1,
    String? spokenHeadline,
  }) : _spokenHeadline = spokenHeadline;

  final K kind;

  /// The fault and its subject: `Import failed · Nickel Boys`.
  final String headline;

  /// The evidence: the service's own message, the client, the timestamp.
  /// Empty when the record carried none.
  final String detail;

  /// Where the row leads, or null where the app has no place that shows it.
  final AttentionDoor? door;

  /// What the fault is about, bare (`Nickel Boys`), for a folded row to name.
  final String? subject;

  /// How many faults the row stands for: one, or the downloads a folded row
  /// folds. The section's own count adds these, so folding never changes how
  /// many things need attention.
  final int count;

  /// [headline] as the ear should hear it, where it differs (`at least 3`
  /// for a floor).
  final String? _spokenHeadline;

  StatusTone get tone => kind.tone;
  IconData get icon => kind.icon;

  /// The row as a sentence, with the dots the layout uses turned back into
  /// commas. `·` is decoration, and a screen reader either names it or drops
  /// it depending on the user's punctuation setting.
  String get spoken => joinSpokenParts([
    spokenFromDotted(_spokenHeadline ?? headline),
    spokenFromDotted(detail),
  ]);
}

/// One history record, resolved into the two lines the row draws.
@immutable
class OverviewHistoryEntry {
  const OverviewHistoryEntry({
    required this.subject,
    required this.event,
    required this.tone,
    required this.detail,
    required this.date,
    String? spokenSubject,
  }) : _spokenSubject = spokenSubject;

  /// What it happened to: the film, the series and its slot, the album, the
  /// book.
  final String subject;

  /// What happened to it, in the shared history vocabulary: `Imported`,
  /// `Grabbed`, `Failed`.
  final String event;

  final StatusTone tone;

  /// Quality, size and how long ago, as far as the record carried them.
  final String detail;

  /// The newest record behind the row: what it sorts and dates by.
  final DateTime date;

  /// [subject] with its dots spoken as pauses, where it differs.
  final String? _spokenSubject;

  String get spoken => joinSpokenParts([
    _spokenSubject ?? subject,
    event,
    spokenFromDotted(detail),
  ]);
}

/// Whether [date] falls on the local calendar day of [now].
///
/// "Today" is that day: a record from 23:50 yesterday is out even though it is
/// twenty minutes old, because the section is headed `today`, and a heading is
/// a promise.
bool isLocalToday(DateTime date, DateTime now) {
  final local = now.toLocal();
  return date.year == local.year &&
      date.month == local.month &&
      date.day == local.day;
}

/// The history records from today, newest first, capped at [limit].
///
/// [subjectOf] reads what a record is about: the one thing the services do not
/// share. The event and its tone come from the shared \*arr table
/// (`historyEventDisplay`), never from a local override of it: each fork spells
/// its imports its own way, and a private switch would keep one screen honest
/// while the Activity feed, reading the same records, drew a completed import
/// grey.
List<OverviewHistoryEntry> overviewHistoryToday(
  List<dynamic> records, {
  required DateTime now,
  required int limit,
  required String Function(Map<String, dynamic> record) subjectOf,
}) {
  final entries = <OverviewHistoryEntry>[];
  for (final raw in records) {
    final record = mapOrNull(raw);
    if (record == null) continue;
    final date = parseLocalInstant(stringOrNull(record['date']));
    if (date == null || !isLocalToday(date, now)) continue;

    final eventType = stringOrNull(record['eventType']) ?? 'unknown';
    final (event, tone) = historyEventDisplay(eventType);
    entries.add(
      OverviewHistoryEntry(
        subject: subjectOf(record),
        event: event,
        tone: tone,
        detail: joinDisplayParts([
          historyQualityName(record['quality']),
          historyRecordSize(record),
          formatRelativeDateTime(date, now: now),
        ]),
        date: date,
      ),
    );
  }
  entries.sort((a, b) => b.date.compareTo(a.date));
  return List.unmodifiable(entries.take(limit));
}

/// An \*arr root folder and the room left on it, as the Root folders section
/// every Overview draws it.
///
/// The four services answer the same `/rootfolder` record (`path`,
/// `freeSpace`), so the shape is one class rather than four: before this, each
/// of the two Overviews that had the section carried its own copy of the same
/// two fields and the same two sentences.
@immutable
class OverviewRootFolder {
  const OverviewRootFolder({required this.path, required this.freeBytes});

  final String path;

  /// Bytes free, or null when the record did not say.
  ///
  /// Never defaulted to zero: a root folder resource that carried no
  /// `freeSpace` (an older build, a path the server cannot stat) has told us
  /// nothing about the disk, and `0 B free` is an alarm about a disk nobody
  /// measured.
  final int? freeBytes;

  /// `840 GB free`, or the em dash when the server did not say.
  String get freeLabel =>
      freeBytes == null ? '—' : '${formatBytes(freeBytes!)} free';

  /// The em dash is a typographic shrug; read aloud it is either "em dash" or
  /// silence, and neither says why the number is absent.
  String get spoken => joinSpokenParts([
    path,
    freeBytes == null ? 'free space unknown' : freeLabel,
  ]);
}

/// Maps `/rootfolder` records, dropping any that carry no path.
///
/// A row with no path is a row that cannot name what it is reporting on, and a
/// free-space figure attached to nothing is worse than one row fewer.
List<OverviewRootFolder> overviewRootFolders(
  List<Map<String, dynamic>> records,
) {
  final folders = <OverviewRootFolder>[];
  for (final record in records) {
    final path = stringOrNull(record['path']);
    if (path == null || path.isEmpty) continue;
    folders.add(
      OverviewRootFolder(path: path, freeBytes: intOrNull(record['freeSpace'])),
    );
  }
  return List.unmodifiable(folders);
}
