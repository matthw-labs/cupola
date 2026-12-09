import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/arr_model_helpers.dart' show arrCalendarDate;
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/activity/domain/activity_record_words.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';

/// One Readarr wanted record, as the shared Wanted row draws it, or null for a
/// record that is not a map.
///
/// Readarr answers `wanted/missing` and `wanted/cutoff` with **books**, each
/// carrying its author. [serviceWantedSections] cannot build those rows, since
/// it has no `ServiceType` arm for books, so the item is built here and drawn
/// by the same [ServiceWantedItem] the other three use: the title is the book,
/// the line under it the author, and the id [ServiceWantedItem.mediaId] reads
/// is the author's, because the author's page is the only page the app has for
/// a book.
ServiceWantedItem? readarrWantedItem(
  dynamic raw, {
  required bool cutoff,
  required DateTime now,
}) {
  final record = mapOrNull(raw);
  if (record == null) return null;
  return ServiceWantedItem(
    // No `ServiceType`: a book is not one of the four kinds this app's
    // activity surfaces know, and the null arm of `mediaId` reads its author.
    type: null,
    record: record,
    // Only the split the shared tab makes reads this, and Readarr's list has
    // no split; a cutoff book is on disk and so is out either way.
    out: cutoff || _hasReleased(record, now),
    title: stringOrNull(record['title']) ?? 'Unknown book',
    line: readarrWantedLine(record, cutoff: cutoff),
    date: cutoff ? null : _releaseDate(record),
  );
}

/// Readarr's Wanted list in the shape the shared tab takes: one unheaded
/// section, because a book is not split by a release date the way a movie's or
/// an album's row is, and the shared tab does the same for any kind it has no
/// split for.
///
/// The Wanted tab builds its rows one at a time through [readarrWantedItem]
/// instead, so a long list is never mapped whole; this is for the tests and
/// the catalog.
List<ServiceWantedSection> readarrWantedSections(
  List<dynamic> records, {
  required bool cutoff,
  required DateTime now,
}) {
  final items = [
    for (final record in records)
      ?readarrWantedItem(record, cutoff: cutoff, now: now),
  ];
  return items.isEmpty ? const [] : [(title: null, items: items)];
}

/// What a wanted row says under its book: its author, and, for a cutoff row,
/// the quality of the file it holds.
String readarrWantedLine(Map<String, dynamic> record, {required bool cutoff}) {
  final author = mapOrNull(record['author']);
  final authorName =
      stringOrNull(author?['authorName']) ?? stringOrNull(record['authorName']);
  if (!cutoff) return authorName ?? '';
  return joinDisplayParts([authorName, extractQualityName(record)]);
}

DateTime? _releaseDate(Map<String, dynamic> record) =>
    arrCalendarDate(record['releaseDate']);

bool _hasReleased(Map<String, dynamic> record, DateTime now) {
  final date = _releaseDate(record);
  return date == null || !date.isAfter(now);
}
