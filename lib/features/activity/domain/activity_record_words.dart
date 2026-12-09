/// The words and figures a record prints, shared by the Activity presentation
/// and the record lists of a service (History, Wanted). Pure: no Flutter, no
/// providers. Moved here from `activity_formatters.dart` and
/// `activity_history.dart`, which re-export them so their importers keep one
/// import.
library;

import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart'
    show intOrNull, mapOrNull, stringOrNull;
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/activity/domain/service_type.dart';

Map<String, dynamic>? asActivityMap(dynamic value) => mapOrNull(value);

String joinActivityParts(
  Iterable<String?> parts, {
  String separator = dotSeparator,
}) {
  return joinDisplayParts(parts, separator: separator);
}

/// Renders a byte count for the Activity surfaces that get one from loosely
/// typed JSON: history `data.size`, `sizeOnDisk`, an episode file's `size`.
///
/// Was a private GB-only ladder (`'${bytes / 1024^3} GB'`, two decimals, no
/// rung either side), which put two different ladders on the *same* detail
/// sheet: the queue sheet's Size field renders through [formatActivityBytes]
/// and the history sheet's through this, so 297 MB read as `0.29 GB` one tap
/// away from `297 MB`, and a 2 TiB item as `2048.00 GB`. Only the parsing is
/// local now; the ladder is the shared one.
String formatActivitySize(dynamic bytes) {
  if (bytes == null) return '—';

  final value = switch (bytes) {
    final num number => number.toDouble(),
    final String text => double.tryParse(text),
    _ => null,
  };

  if (value == null || !value.isFinite) return '—';

  return formatBytes(value.round());
}

String? extractQualityName(Map<String, dynamic> item, {String? fileKey}) {
  final source = fileKey == null ? item : asActivityMap(item[fileKey]);
  final quality = asActivityMap(source?['quality']);
  final nestedQuality = asActivityMap(quality?['quality']);
  return stringOrNull(nestedQuality?['name'] ?? quality?['name']);
}

String? formatCutoffSize(Map<String, dynamic> item, ServiceType serviceType) {
  final size = switch (serviceType) {
    ServiceType.movies =>
      item['sizeOnDisk'] ??
          asActivityMap(item['statistics'])?['sizeOnDisk'] ??
          asActivityMap(item['movieFile'])?['size'] ??
          item['size'],
    ServiceType.series =>
      item['sizeOnDisk'] ??
          asActivityMap(item['statistics'])?['sizeOnDisk'] ??
          asActivityMap(item['episodeFile'])?['size'] ??
          item['size'],
    ServiceType.music =>
      item['sizeOnDisk'] ??
          asActivityMap(item['albumFile'])?['size'] ??
          asActivityMap(item['trackFile'])?['size'] ??
          asActivityMap(item['statistics'])?['sizeOnDisk'] ??
          item['size'],
    // Readarr's book statistics carry counts, not a size on disk this client
    // reads anywhere, so a cutoff row says the format and not a weight it was
    // never told.
    ServiceType.books => null,
    ServiceType.discover => null,
  };

  final formattedSize = formatActivitySize(size);
  return formattedSize == '—' ? null : formattedSize;
}

String wantedTitle(Map<String, dynamic> item, ServiceType serviceType) {
  switch (serviceType) {
    case ServiceType.movies:
      final title = stringOrNull(item['title']) ?? 'Unknown movie';
      final year = intOrNull(item['year']);
      return year == null ? title : '$title ($year)';
    case ServiceType.music:
      return stringOrNull(item['title']) ?? 'Unknown release';
    case ServiceType.books:
      return stringOrNull(item['title']) ?? 'Unknown book';
    case ServiceType.series:
      final episodeCode = formatArrEpisodeCode(
        intOrNull(item['seasonNumber']),
        intOrNull(item['episodeNumber']),
      );
      final title = joinActivityParts([
        episodeCode,
        stringOrNull(item['title']),
      ]);
      return title.isEmpty ? 'Unknown episode' : title;
    case ServiceType.discover:
      return stringOrNull(item['title']) ?? 'Unknown';
  }
}

/// A day of History by name: `Today`, `Yesterday`, then `Tue 6 Oct`.
String activityDayLabel(DateTime day, {required DateTime now}) {
  final days = calendarDaysBetween(day, now);
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  return formatShortDate(
    DateTime(day.year, day.month, day.day).toIso8601String(),
    now: now,
  );
}
