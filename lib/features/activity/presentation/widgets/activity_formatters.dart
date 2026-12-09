import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart'
    show intOrNull, stringOrNull;
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/core/utils/release_utils.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/features/activity/domain/global_activity_status.dart';
import 'package:cupola/features/activity/domain/activity_record_words.dart';
import 'package:cupola/features/activity/domain/service_type.dart';

export 'package:cupola/core/utils/dynamic_map_utils.dart'
    show intOrNull, stringOrNull;
// The record words moved to the domain layer (service History and Wanted read
// them too); re-exported so the Activity call sites keep one import.
export 'package:cupola/features/activity/domain/activity_record_words.dart'
    show
        asActivityMap,
        extractQualityName,
        formatActivitySize,
        formatCutoffSize,
        joinActivityParts,
        wantedTitle;
// The status resolvers moved to the domain layer; re-exported so the existing
// presentation call sites keep one import.
export 'package:cupola/features/activity/domain/global_activity_status.dart'
    show
        GlobalActivityKind,
        historyEventDisplay,
        historyFailureReason,
        historyFilePath,
        resolveActivityStatus,
        resolveBlocklistStatus,
        resolveHistoryStatus,
        resolveQueueDisplayStatus,
        resolveRequestStatus,
        resolveWantedStatus;

String formatActivityBytes(dynamic bytes) {
  if (bytes == null) return '—';
  if (bytes is num) return formatReleaseSize(bytes.toInt());
  final parsed = int.tryParse(bytes.toString());
  return parsed == null ? bytes.toString() : formatReleaseSize(parsed);
}

String formatActivityDuration(String? value) {
  if (value == null || value.trim().isEmpty) return '—';

  final parts = value.split(':');
  if (parts.length != 3) return value;

  // `[d.]hh:mm:ss[.fffffff]`: Sonarr and Radarr put the days in front of the hours
  // behind a dot once a wait passes a day (`1.02:03:04`).
  final head = parts[0].split('.');
  final days = head.length == 2 ? int.tryParse(head.first) ?? 0 : 0;
  final hours = int.tryParse(head.last) ?? 0;
  final minutes = int.tryParse(parts[1]) ?? 0;
  final seconds = int.tryParse(parts[2].split('.').first) ?? 0;

  return formatTimeSpan(
    Duration(days: days, hours: hours, minutes: minutes, seconds: seconds),
  );
}

/// [formatRelativeDateTime] for an ISO string out of an \*arr payload: `—` when
/// there is none, and the string itself when it cannot be parsed.
String formatRelativeActivityDate(String? isoDate, {DateTime? now}) {
  if (isoDate == null || isoDate.trim().isEmpty) return '—';

  try {
    return formatRelativeDateTime(DateTime.parse(isoDate), now: now);
  } catch (_) {
    return isoDate;
  }
}

/// [formatDayWords] for an ISO string out of a payload, the voice of a row about
/// a request or a person: `—` when there is none, and the string itself when it
/// cannot be parsed.
String formatDayWordsOf(String? isoDate, {DateTime? now}) {
  if (isoDate == null || isoDate.trim().isEmpty) return '—';

  try {
    return formatDayWords(DateTime.parse(isoDate), now: now ?? DateTime.now());
  } catch (_) {
    return isoDate;
  }
}

String formatActivityDateTime(String? isoDate) {
  if (isoDate == null || isoDate.trim().isEmpty) return '—';
  final parsed = DateTime.tryParse(isoDate);
  return parsed == null ? isoDate : formatDateTimeStamp(parsed);
}

/// `2026-09-30`: the day an *instant* fell on, on this device's calendar. For a
/// record that happened at a moment (a History event's `date`), so it names the
/// same day as its clock time ([formatActivityDateTime]), its relative age and
/// the day heading it sits under. `—` when there is none, the string itself
/// when it cannot be read.
///
/// A date that has no time of day (a release date) is not an instant and
/// takes no shift: that is [formatStatedDate].
String formatDateOnly(String? isoDate) {
  if (isoDate == null || isoDate.trim().isEmpty) return '—';
  final parsed = DateTime.tryParse(isoDate);
  return parsed == null ? isoDate : formatIsoDay(parsed.toLocal());
}

/// `2024-05-01`: a date with no time of day, as it states itself. For a release
/// date, which a service sends as `2024-05-01` or as midnight UTC meaning "this
/// day": the day is the one written, in every zone, and no clock is printed
/// because the field has none. `—` when there is none.
String formatStatedDate(String? isoDate) {
  if (isoDate == null || isoDate.trim().isEmpty) return '—';
  return formatIsoDate(isoDate);
}

/// The display label for an \*arr history `eventType`.
///
/// Delegates to the domain resolver so the label and the severity colour can
/// never drift apart: they used to live in two separate switches, one here and
/// one in the tile, and the tile's disagreed.
String humanizeEventType(String value) => historyEventDisplay(value).$1;

/// The Activity tab spells the warning out in text, since its rows carry no
/// coloured badge of their own.
String queueDisplayLabel(
  MediaStatusInfo status, {
  bool includeWarningSuffix = true,
}) {
  if (includeWarningSuffix && status.hasWarning) {
    return '${status.label} (Warning)';
  }
  return status.label;
}

String? wantedStatusText(Map<String, dynamic> item, ServiceType serviceType) {
  final normalizedStatus = stringOrNull(item['status'])?.toLowerCase();
  final hasFile = item['hasFile'] == true;

  switch (serviceType) {
    case ServiceType.movies:
      if (!hasFile &&
          (normalizedStatus == 'released' || normalizedStatus == 'incinemas')) {
        return 'Movie missing from disk';
      }
      if (normalizedStatus == 'announced') {
        return 'Movie not available yet';
      }
      break;
    case ServiceType.series:
      if (!hasFile) {
        return 'Episode missing from disk';
      }
      break;
    case ServiceType.music:
      final statistics = asActivityMap(item['statistics']);
      final trackFileCount = intOrNull(statistics?['trackFileCount']) ?? 0;
      if (!hasFile || trackFileCount == 0) {
        return 'Album missing from disk';
      }
      break;
    case ServiceType.books:
      // A book record carries its file counts under `statistics` and says
      // nothing with `hasFile`, so a sentence read from that field would call
      // every book missing, one on disk included.
      return null;
    case ServiceType.discover:
      return null;
  }

  return normalizedStatus == null ? null : humanizeCamelCase(normalizedStatus);
}

String formatActivityValue(dynamic value) {
  if (value == null) return '—';
  if (value is bool) return value ? 'Yes' : 'No';

  if (value is num || value is String) {
    final text = value.toString().trim();
    return text.isEmpty ? '—' : text;
  }

  if (value is List) {
    if (value.isEmpty) return '—';
    return value.map(formatActivityValue).join(', ');
  }

  if (value is Map) {
    if (value.isEmpty) return '—';

    return value.entries
        .where((entry) => entry.value != null)
        .map(
          (entry) =>
              '${humanizeCamelCase(entry.key.toString())}: ${formatActivityValue(entry.value)}',
        )
        .join(dotSeparator);
  }

  return value.toString();
}

List<String> extractStatusMessages(dynamic rawMessages) {
  return extractArrStatusMessages(rawMessages);
}

String historyTitle(Map<String, dynamic> item, ServiceType serviceType) {
  return arrPrimaryMediaTitle(item, includeMovieYear: true) ??
      stringOrNull(item['sourceTitle']) ??
      'Unknown release';
}

String? historyEpisodeCode(Map<String, dynamic> item) {
  final episode = asActivityMap(item['episode']);
  return formatArrEpisodeCode(
    intOrNull(episode?['seasonNumber'] ?? item['seasonNumber']),
    intOrNull(episode?['episodeNumber'] ?? item['episodeNumber']),
  );
}

String? historySizeLabel(Map<String, dynamic> item) {
  final size = formatActivitySize(
    asActivityMap(item['data'])?['size'] ?? item['size'],
  );
  return size == '—' ? null : size;
}

String queueTitle(Map<String, dynamic> item, ServiceType serviceType) {
  return switch (serviceType) {
    ServiceType.movies =>
      arrPrimaryMediaTitle(item, includeMovieYear: true) ??
          arrReleaseTitle(item) ??
          'Unknown release',
    ServiceType.series || ServiceType.music || ServiceType.books =>
      arrPrimaryMediaTitle(item) ?? arrReleaseTitle(item) ?? 'Unknown release',
    ServiceType.discover => arrReleaseTitle(item) ?? 'Unknown release',
  };
}

String? queueSubtitle(Map<String, dynamic> item, ServiceType serviceType) {
  return activitySecondaryLine(
    serviceType,
    item,
    title: queueTitle(item, serviceType),
    release: arrReleaseTitle(item),
  );
}

String? historySubtitle(Map<String, dynamic> item, ServiceType serviceType) {
  return activitySecondaryLine(
    serviceType,
    item,
    title: historyTitle(item, serviceType),
    release: stringOrNull(item['sourceTitle']),
  );
}

/// The one secondary line every \*arr activity row prints under its title.
///
/// Queue, history and blocklist rows all describe the same thing: "which
/// episode/artist, and which release", and used to carry a byte-identical copy
/// of this switch each, with a fourth in `activity_provider.dart`.
///
/// [release] is the release string itself, deliberately not the key it lives
/// under: the queue derives it from [arrReleaseTitle], which falls back from
/// `title` to `sourceTitle`, while the other callers read one key. Passing a key
/// name here would silently change queue rows that only carry `sourceTitle`.
///
/// Returns null when the line would be empty, so callers can skip the widget;
/// the provider, whose subtitle is non-nullable, maps that to `''`.
String? activitySecondaryLine(
  ServiceType serviceType,
  Map<String, dynamic> item, {
  required String title,
  required String? release,
}) {
  final uniqueRelease = release == title ? null : release;

  final parts = switch (serviceType) {
    ServiceType.series => [
      arrEpisodeCode(item),
      arrEpisodeTitle(item),
      uniqueRelease,
    ],
    ServiceType.movies => [uniqueRelease],
    ServiceType.music => [arrArtistName(item), uniqueRelease],
    // The author is the person behind the book, as the artist is behind an
    // album: the line names whose book this is.
    ServiceType.books => [arrAuthorName(item), uniqueRelease],
    ServiceType.discover => null,
  };
  if (parts == null) return null;

  final line = joinDisplayParts(parts);
  return line.isEmpty ? null : line;
}

String? wantedSubtitle(Map<String, dynamic> item, ServiceType serviceType) {
  switch (serviceType) {
    case ServiceType.movies:
      final date = stringOrNull(
        item['airDateUtc'] ?? item['digitalRelease'] ?? item['inCinemas'],
      );
      return date == null ? null : 'Release ${formatShortDate(date)}';
    case ServiceType.music:
      return stringOrNull(asActivityMap(item['artist'])?['artistName']);
    case ServiceType.series:
      return stringOrNull(asActivityMap(item['series'])?['title']) ??
          'Unknown series';
    case ServiceType.books:
      return stringOrNull(asActivityMap(item['author'])?['authorName']);
    case ServiceType.discover:
      return null;
  }
}
