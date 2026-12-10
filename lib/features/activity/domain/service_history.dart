import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart'
    show intOrNull, stringOrNull;
import 'package:cupola/features/activity/domain/activity_record_words.dart';
import 'package:cupola/features/activity/domain/global_activity_status.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/services/domain/arr_import.dart';

/// Two records within this span of each other fold, when they share a unit and
/// have no download id (spec: History, rule B).
const Duration _foldWindow = Duration(minutes: 2);

/// One row of a service's History: one record, or the records of one download
/// and one event, folded. Built by [foldServiceHistory]; every getter is read
/// from [records], so the row cannot disagree with what it folds.
class ServiceHistoryItem {
  const ServiceHistoryItem({
    required this.type,
    required this.records,
    required this.release,
  });

  final ServiceType type;

  /// Never empty, in the server's order (newest first).
  final List<Map<String, dynamic>> records;

  /// The machine name of the release (line 2 of the row), or null.
  final String? release;

  Map<String, dynamic> get _first => records.first;

  bool get _folded => records.length > 1;

  String get eventType => stringOrNull(_first['eventType']) ?? 'unknown';

  String get title => _titleOf(_first);

  String? get detail => switch (type) {
    ServiceType.series => _folded ? _seasonLabel() : arrEpisodeCode(_first),
    ServiceType.music =>
      arrAlbumTitle(_first) != null ? arrArtistName(_first) : null,
    // A book's own page does not exist in this app: the author's does, so the
    // line under the book names whose it is.
    ServiceType.books => arrAuthorName(_first),
    ServiceType.movies || ServiceType.discover => null,
  };

  String get heading => joinDisplayParts([title, detail]);

  /// The newest parsable date among [records].
  DateTime? get at {
    DateTime? newest;
    for (final record in records) {
      final date = parseAddedTimestamp(stringOrNull(record['date']));
      if (date != null && (newest == null || date.isAfter(newest))) {
        newest = date;
      }
    }
    return newest;
  }

  /// `Imported 18:52`, or the event alone when no record has a date.
  String get eventLine {
    final label = historyEventLabel(eventType);
    final when = at;
    return when == null ? label : '$label ${formatClockTime(when)}';
  }

  StatusTone get tone => historyEventTone(eventType);

  String? get reason =>
      tone == StatusTone.warning ? historyFailureReason(_first) : null;

  String? get countLabel {
    if (!_folded) return null;
    final count = records.length;
    return switch (type) {
      ServiceType.music => '$count tracks',
      ServiceType.series => '$count episodes',
      // Readarr writes one history record per book, so a folded group is that
      // many books, not that many files of one.
      ServiceType.books => '$count books',
      ServiceType.movies => '$count files',
      ServiceType.discover => '$count records',
    };
  }

  String? get sizeLabel {
    num total = 0;
    for (final record in records) {
      final size = _sizeOf(record);
      if (size == null) return null;
      total += size;
    }
    final formatted = formatActivitySize(total);
    return formatted == '—' ? null : formatted;
  }

  String? get quality {
    final first = extractQualityName(_first);
    if (first == null) return null;
    for (final record in records.skip(1)) {
      if (extractQualityName(record) != first) return null;
    }
    return first;
  }

  String? get indexer =>
      eventType == 'grabbed' ? stringOrNull(_dataOf(_first)['indexer']) : null;

  String get metaLine =>
      joinDisplayParts([countLabel, sizeLabel, quality, indexer]);

  String get spokenLabel => detail == null ? title : '$title, $detail';

  String get spokenValue => joinDisplayParts([
    eventLine,
    countLabel,
    sizeLabel,
    quality,
    reason,
  ], separator: ', ');

  /// The media the record is about: movie, series, artist or author. Null when
  /// absent.
  int? get mediaId {
    final id =
        intOrNull(_first['movieId']) ??
        intOrNull(_first['seriesId']) ??
        intOrNull(_first['artistId']) ??
        // Readarr files a record against the book and the author. The app has
        // a page for the author only, and that is the one a row opens.
        intOrNull(_first['authorId']) ??
        intOrNull(asActivityMap(_first['author'])?['id']);
    return id != null && id > 0 ? id : null;
  }

  /// `Season 4` when every record is of one season; null otherwise.
  String? _seasonLabel() {
    final seasons = {for (final record in records) _seasonOf(record)};
    if (seasons.length != 1) return null;
    final season = seasons.single;
    return season == null ? null : 'Season $season';
  }
}

String _titleOf(Map<String, dynamic> record) =>
    arrPrimaryMediaTitle(record, includeMovieYear: true) ??
    arrReleaseTitle(record) ??
    'Unknown release';

Map<String, dynamic> _dataOf(Map<String, dynamic> record) =>
    asActivityMap(record['data']) ?? const {};

num? _sizeOf(Map<String, dynamic> record) {
  final raw = _dataOf(record)['size'] ?? record['size'];
  return switch (raw) {
    final num number => number,
    final String text => num.tryParse(text.trim()),
    _ => null,
  };
}

int? _seasonOf(Map<String, dynamic> record) {
  final episode = asActivityMap(record['episode']);
  return intOrNull(episode?['seasonNumber'] ?? record['seasonNumber']);
}

/// The unit a record folds within (rule B): a movie, a season of a series, an
/// album. Null when the record names none, which never folds by rule B.
String? _unitKey(Map<String, dynamic> record, ServiceType type) {
  switch (type) {
    case ServiceType.movies:
      final id = intOrNull(record['movieId']);
      return id == null ? null : 'movie/$id';
    case ServiceType.series:
      final series = intOrNull(record['seriesId']);
      final season = _seasonOf(record);
      return series == null || season == null
          ? null
          : 'series/$series/season/$season';
    case ServiceType.music:
      final album =
          intOrNull(record['albumId']) ??
          intOrNull(asActivityMap(record['album'])?['id']);
      return album == null ? null : 'album/$album';
    case ServiceType.books:
      final book =
          intOrNull(record['bookId']) ??
          intOrNull(asActivityMap(record['book'])?['id']);
      return book == null ? null : 'book/$book';
    case ServiceType.discover:
      return null;
  }
}

String? _downloadIdOf(Map<String, dynamic> record) {
  final id = stringOrNull(record['downloadId']);
  return id == null || id.isEmpty ? null : id;
}

/// The mutable working form of one item while the walk is in progress.
class _Group {
  _Group(this.records, this.downloadId, this.unit);

  final List<Map<String, dynamic>> records;
  final String? downloadId;
  final String? unit;

  /// The item built from [records] as they stood at the last build, or null
  /// when they have grown (or their release arrived) since.
  ServiceHistoryItem? item;
}

/// Folds the server's history (newest first, never re-sorted) into one item per
/// row. Maps that are not records are skipped.
///
/// Rule A: records with the same non-empty `downloadId`, `eventType` and local
/// day fold, wherever the first of them sits. A record whose `date` does not
/// parse never folds.
///
/// Rule B: a record with no `downloadId` joins the item right before it when
/// that item has no `downloadId`, the same `eventType` and unit, and the two
/// dates are within [_foldWindow] of each other. A record with a `downloadId`
/// between two others breaks the run.
List<ServiceHistoryItem> foldServiceHistory(
  List<dynamic> records,
  ServiceType type,
) => (ServiceHistoryFolder(type)..add(records)).items;

/// [foldServiceHistory] fed a page at a time, for a paged history walk.
///
/// A walk hands the records in hand over on every page (a fresh list each
/// time), and folding the whole of it again on every page is quadratic over
/// the walk. This folder consumes only the records since the last [add],
/// and keeps each group's item until its records grow or its release arrives.
class ServiceHistoryFolder {
  ServiceHistoryFolder(this.type);

  final ServiceType type;

  final _groups = <_Group>[];
  final _byDownload = <String, _Group>{};
  final _groupsByDownloadId = <String, List<_Group>>{};

  /// The release of each download: the `sourceTitle` of its first `grabbed`
  /// record that has one, in the order the records arrive.
  final _grabbedRelease = <String, String>{};

  /// Folds [records] after everything fed so far, in their order.
  void add(List<dynamic> records) {
    for (final raw in records) {
      final Map<String, dynamic> record;
      if (raw is Map<String, dynamic>) {
        record = raw;
      } else if (raw is Map) {
        record = Map<String, dynamic>.from(raw);
      } else {
        continue;
      }
      _noteGrabbed(record);
      final downloadId = _downloadIdOf(record);
      final eventType = stringOrNull(record['eventType']) ?? 'unknown';
      final at = parseAddedTimestamp(stringOrNull(record['date']));

      if (downloadId != null && at != null) {
        final local = at.toLocal();
        final key =
            '$downloadId\u0000$eventType\u0000'
            '${local.year}-${local.month}-${local.day}';
        final existing = _byDownload[key];
        if (existing != null) {
          _grow(existing, record);
          continue;
        }
        final group = _newGroup([record], downloadId, null);
        _byDownload[key] = group;
        continue;
      }

      if (downloadId == null && at != null && _groups.isNotEmpty) {
        final unit = _unitKey(record, type);
        final previous = _groups.last;
        if (unit != null &&
            previous.downloadId == null &&
            previous.unit == unit &&
            (stringOrNull(previous.records.first['eventType']) ?? 'unknown') ==
                eventType) {
          final lastAt = parseAddedTimestamp(
            stringOrNull(previous.records.last['date']),
          );
          if (lastAt != null && lastAt.difference(at).abs() <= _foldWindow) {
            _grow(previous, record);
            continue;
          }
        }
        _newGroup([record], null, unit);
        continue;
      }

      _newGroup(
        [record],
        downloadId,
        downloadId == null ? _unitKey(record, type) : null,
      );
    }
  }

  /// One item per group, in arrival order. Groups nothing reached since the
  /// last read keep the item they already had.
  List<ServiceHistoryItem> get items {
    return [
      for (final group in _groups)
        group.item ??= ServiceHistoryItem(
          type: type,
          records: List.unmodifiable(group.records),
          release: _releaseOf(group, _grabbedRelease),
        ),
    ];
  }

  _Group _newGroup(
    List<Map<String, dynamic>> records,
    String? downloadId,
    String? unit,
  ) {
    final group = _Group(records, downloadId, unit);
    _groups.add(group);
    if (downloadId != null) {
      (_groupsByDownloadId[downloadId] ??= []).add(group);
    }
    return group;
  }

  void _grow(_Group group, Map<String, dynamic> record) {
    group.records.add(record);
    group.item = null;
  }

  void _noteGrabbed(Map<String, dynamic> record) {
    if (stringOrNull(record['eventType']) != 'grabbed') return;
    final downloadId = _downloadIdOf(record);
    if (downloadId == null || _grabbedRelease.containsKey(downloadId)) {
      return;
    }
    final release = stringOrNull(record['sourceTitle'])?.trim();
    if (release == null || release.isEmpty) return;
    _grabbedRelease[downloadId] = release;
    // A folded group's release comes from this map: groups of this download
    // already built (single-record ones read their own title) are dirtied.
    for (final group in _groupsByDownloadId[downloadId] ?? const <_Group>[]) {
      if (group.records.length > 1) group.item = null;
    }
  }
}

/// The machine name of a group (spec: History, line 2). One record: its own
/// `sourceTitle`, unless it is the title. Several: the release of its download
/// id from [grabbedRelease].
String? _releaseOf(_Group group, Map<String, String> grabbedRelease) {
  if (group.records.length == 1) {
    final record = group.records.first;
    final release = stringOrNull(record['sourceTitle'])?.trim();
    if (release == null || release.isEmpty) return null;
    return release == _titleOf(record) ? null : release;
  }

  final downloadId = group.downloadId;
  if (downloadId == null) return null;
  return grabbedRelease[downloadId];
}

/// One day of a service's History: its name and its items, in the order the
/// items arrive.
typedef ServiceHistoryDay = ({String label, List<ServiceHistoryItem> items});

/// Sorts [items] under day headings by the local day of each item's newest
/// record. Days come in the order the items first reach them (newest first,
/// as the server sent them). Items with no date go last, under `No date`.
List<ServiceHistoryDay> serviceHistoryDays(
  List<ServiceHistoryItem> items, {
  required DateTime now,
}) {
  final days = <DateTime, List<ServiceHistoryItem>>{};
  final order = <DateTime>[];
  final undated = <ServiceHistoryItem>[];

  for (final item in items) {
    final at = item.at;
    if (at == null) {
      undated.add(item);
      continue;
    }
    final local = at.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final bucket = days[day];
    if (bucket == null) {
      days[day] = [item];
      order.add(day);
    } else {
      bucket.add(item);
    }
  }

  return [
    for (final day in order)
      (label: activityDayLabel(day, now: now), items: days[day]!),
    if (undated.isNotEmpty) (label: 'No date', items: undated),
  ];
}
