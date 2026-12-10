import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart'
    show intOrNull, stringOrNull;
import 'package:cupola/features/activity/domain/activity_record_words.dart';
import 'package:cupola/features/activity/domain/service_type.dart';

/// One row of a service's Wanted list (Radarr, Lidarr, and Readarr's books;
/// series keeps its own hierarchy). Built by [serviceWantedSections].
class ServiceWantedItem {
  const ServiceWantedItem({
    required this.type,
    required this.record,
    required this.out,
    required this.title,
    required this.line,
    required this.date,
  });

  /// The kind the row belongs to.
  final ServiceType type;
  final Map<String, dynamic> record;

  /// Whether the title is out yet (Missing splits on this).
  final bool out;

  /// Line 1: `Title (2026)` for a movie, `Album · Artist` for an album, the
  /// book's title for a book.
  final String title;

  /// Line 2, the words of the date and the cutoff facts. Empty when there is
  /// nothing to say.
  final String line;

  /// The date line 2 names, for the order of its section.
  final DateTime? date;

  /// The title with `, ` for the dot, for a screen reader.
  String get spokenLabel => title.replaceAll(dotSeparator, ', ');

  /// The page this row opens: the movie, the album's artist, or the author of
  /// a book, which is the only page the app has for it.
  int? get mediaId {
    final id = switch (type) {
      ServiceType.movies => intOrNull(record['id']),
      ServiceType.music =>
        intOrNull(record['artistId']) ??
            intOrNull(asActivityMap(record['artist'])?['id']),
      ServiceType.books =>
        intOrNull(record['authorId']) ??
            intOrNull(asActivityMap(record['author'])?['id']),
      _ => null,
    };
    return id != null && id > 0 ? id : null;
  }
}

/// A heading and its rows. A null [title] is the unheaded slab (Cutoff unmet,
/// and every type other than movies and music).
typedef ServiceWantedSection = ({String? title, List<ServiceWantedItem> items});

/// The Wanted list of a service, in its sections.
///
/// Missing (`cutoff: false`) reads `Out now` (newest date first) then `Not out
/// yet` (soonest first); undated rows go last in each, and a section with no
/// rows is not returned. Cutoff unmet is one unheaded section in the server's
/// order. Only movies and music are split by release; books and any other type
/// come back as one unheaded section, because a book's date is not something
/// this list reads.
List<ServiceWantedSection> serviceWantedSections(
  List<dynamic> records,
  ServiceType type, {
  required bool cutoff,
  required DateTime now,
  Map<int, String> qualityProfiles = const {},
}) {
  final maps = <Map<String, dynamic>>[
    for (final record in records)
      if (record is Map<String, dynamic>)
        record
      else if (record is Map)
        Map<String, dynamic>.from(record),
  ];

  if (type == ServiceType.books) {
    final items = [
      for (final record in maps) _bookItem(record, cutoff: cutoff, now: now),
    ];
    return items.isEmpty ? const [] : [(title: null, items: items)];
  }

  if (type != ServiceType.movies && type != ServiceType.music) {
    final items = [
      for (final record in maps)
        ServiceWantedItem(
          type: type,
          record: record,
          out: false,
          title:
              arrPrimaryMediaTitle(record) ??
              stringOrNull(record['title']) ??
              'Unknown release',
          line: '',
          date: null,
        ),
    ];
    return items.isEmpty ? const [] : [(title: null, items: items)];
  }

  final items = [
    for (final record in maps)
      _itemOf(
        record,
        type,
        now: now,
        cutoff: cutoff,
        profiles: qualityProfiles,
      ),
  ];

  if (cutoff) {
    return items.isEmpty ? const [] : [(title: null, items: items)];
  }

  final out = [
    for (final item in items)
      if (item.out) item,
  ];
  final notOut = [
    for (final item in items)
      if (!item.out) item,
  ];
  return [
    if (out.isNotEmpty)
      (title: 'Out now', items: _ordered(out, newestFirst: true)),
    if (notOut.isNotEmpty)
      (title: 'Not out yet', items: _ordered(notOut, newestFirst: false)),
  ];
}

/// Dated rows first in the direction asked, undated last; equal dates keep the
/// server's order (a stable sort, which `List.sort` is not).
List<ServiceWantedItem> _ordered(
  List<ServiceWantedItem> items, {
  required bool newestFirst,
}) {
  final order = List<int>.generate(items.length, (i) => i)
    ..sort((a, b) {
      final da = items[a].date;
      final db = items[b].date;
      if (da == null || db == null) {
        if (da == null && db == null) return a.compareTo(b);
        return da == null ? 1 : -1;
      }
      final byDate = newestFirst ? db.compareTo(da) : da.compareTo(db);
      return byDate != 0 ? byDate : a.compareTo(b);
    });
  return [for (final i in order) items[i]];
}

ServiceWantedItem _itemOf(
  Map<String, dynamic> record,
  ServiceType type, {
  required DateTime now,
  required bool cutoff,
  required Map<int, String> profiles,
}) {
  final movie = type == ServiceType.movies;
  final out = movie ? _movieOut(record) : _albumOut(record, now);
  final release = movie
      ? _movieRelease(record, now, out: out)
      : _albumRelease(record, now, out: out);

  final unmonitored = record['monitored'] == false ? 'Unmonitored' : null;
  final line = cutoff
      ? joinDisplayParts([
          _fileQuality(record, type),
          formatCutoffSize(record, type),
          _belowProfile(record, profiles),
          unmonitored,
        ])
      : joinDisplayParts([release.words, unmonitored]);

  final title = movie
      ? wantedTitle(record, type)
      : joinDisplayParts([wantedTitle(record, type), arrArtistName(record)]);

  return ServiceWantedItem(
    type: type,
    record: record,
    out: out,
    title: title,
    line: line,
    date: cutoff ? null : release.date,
  );
}

/// One wanted book, read from the record Readarr answers a book with.
///
/// A book is not a movie or an album: it has no window of release dates the
/// row could choose between, and Readarr answers `wanted/missing` with books
/// that are already out. The line under it is its author, which is also the
/// page a tap opens.
ServiceWantedItem _bookItem(
  Map<String, dynamic> record, {
  required bool cutoff,
  required DateTime now,
}) {
  final author = asActivityMap(record['author']);
  final authorName =
      stringOrNull(author?['authorName']) ?? stringOrNull(record['authorName']);
  final release = _parsed(stringOrNull(record['releaseDate']));
  return ServiceWantedItem(
    type: ServiceType.books,
    record: record,
    // Only a split would read it, and books are never split, so this is the
    // release's own truth rather than a fact the row prints.
    out: cutoff || release == null || !release.isAfter(now),
    title: stringOrNull(record['title']) ?? 'Unknown book',
    line: joinDisplayParts([
      authorName,
      if (cutoff) extractQualityName(record),
    ]),
    date: cutoff ? null : release,
  );
}

bool _movieOut(Map<String, dynamic> record) {
  final available = record['isAvailable'];
  if (available is bool) return available;
  // The same fallback `RadarrMovie.isExpectedOnDisk` reads: a movie in
  // cinemas is out, whatever `isAvailable` would have said.
  final status = stringOrNull(record['status'])?.toLowerCase();
  return status == 'released' || status == 'incinemas';
}

/// An album is out when it has no release date, or one not after [now]. A date
/// that cannot be read counts as no date.
bool _albumOut(Map<String, dynamic> record, DateTime now) {
  final date = _parsed(stringOrNull(record['releaseDate']));
  return date == null || !date.isAfter(now);
}

typedef _Release = ({String? words, DateTime? date});

const _movieDates = [
  ('digitalRelease', 'On digital'),
  ('physicalRelease', 'On disc'),
  ('inCinemas', 'In cinemas'),
];

/// Out: the latest of the three dates that is past, with its word. Not out: the
/// earliest that is still ahead, or `No date yet`. Ties keep the order above.
_Release _movieRelease(
  Map<String, dynamic> record,
  DateTime now, {
  required bool out,
}) {
  ({String word, String iso, DateTime at})? chosen;
  for (final (key, word) in _movieDates) {
    final iso = stringOrNull(record[key]);
    final at = _parsed(iso);
    if (iso == null || at == null) continue;
    final past = !at.isAfter(now);
    if (past != out) continue;
    final better =
        chosen == null ||
        (out ? at.isAfter(chosen.at) : at.isBefore(chosen.at));
    if (better) chosen = (word: word, iso: iso, at: at);
  }

  if (chosen != null) {
    return (
      words: '${chosen.word} ${formatShortDate(chosen.iso, now: now)}',
      date: chosen.at,
    );
  }
  return (words: out ? null : 'No date yet', date: null);
}

_Release _albumRelease(
  Map<String, dynamic> record,
  DateTime now, {
  required bool out,
}) {
  final iso = stringOrNull(record['releaseDate']);
  final at = _parsed(iso);
  if (iso == null || at == null) return (words: null, date: null);
  final day = formatShortDate(iso, now: now);
  return (words: out ? 'Released $day' : 'Due $day', date: at);
}

String? _fileQuality(Map<String, dynamic> record, ServiceType type) {
  final fileKey = type == ServiceType.music ? 'albumFile' : 'movieFile';
  return extractQualityName(record, fileKey: fileKey) ??
      extractQualityName(record);
}

String? _belowProfile(Map<String, dynamic> record, Map<int, String> profiles) {
  final id = intOrNull(record['qualityProfileId']);
  final name = id == null ? null : profiles[id];
  // A no-break space keeps `below` on the line of its profile's name.
  return name == null ? null : 'below\u00A0$name';
}

DateTime? _parsed(String? iso) => iso == null ? null : DateTime.tryParse(iso);

/// The line under a series of Sonarr's Wanted: `12 episodes · 2 seasons`,
/// `1 episode`, and no seasons part for one season.
String sonarrWantedSeriesLine(int episodes, int seasons) {
  final episodePart = '$episodes episode${episodes == 1 ? '' : 's'}';
  if (seasons <= 1) return episodePart;
  return '$episodePart$dotSeparator$seasons seasons';
}
