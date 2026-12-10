/// The words of the Home's Continue watching: what somebody started and did
/// not finish, how far in, and how long is left.
library;

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/stream_external_match.dart';

/// Another connection that holds the same title in progress, as a row's
/// `also` names it.
typedef ResumeCopy = ({
  ServiceKey service,
  String instanceId,
  String? connectionName,
});

/// One title started and not finished, on the connection that holds it. The
/// row is one title on every server that holds it: [also] names the others,
/// empty when one connection holds it (`mergeResumeRows`).
typedef ResumeRow = ({
  ServiceKey service,
  String instanceId,
  String? connectionName,
  StreamItem item,
  List<ResumeCopy> also,
});

/// What a row is called: an episode's series, a movie's own title.
String resumeTitle(StreamItem item) {
  if (item.kind != StreamItemKind.episode) return item.title;
  final subtitle = item.subtitle;
  final series = subtitle == null ? '' : splitParts(subtitle).first.trim();
  return series.isEmpty || episodeCodePattern.hasMatch(series)
      ? item.title
      : series;
}

/// The line under it: `S2 E3 · The Second Cycle` for an episode, the year
/// for a movie, nothing when neither is known.
String resumeDetail(StreamItem item) {
  if (item.kind == StreamItemKind.episode) {
    final code =
        formatArrEpisodeCode(item.seasonNumber, item.episodeNumber) ??
        episodeCodePattern.stringMatch(item.subtitle ?? '');
    return [?code, item.title].join(dotSeparator);
  }
  return item.year == null ? '' : '${item.year}';
}

/// `5 min left`, from the runtime and where it stopped; null when the server
/// did not say one of the two.
String? resumeLeft(StreamItem item) {
  final runtime = item.runtimeMs;
  final offset = item.resumeOffsetMs;
  if (runtime == null || offset == null || offset >= runtime) return null;
  return '${formatTimeSpan(Duration(milliseconds: runtime - offset))} left';
}

/// Whether [a] and [b] are one title in progress, whichever servers hold them.
///
/// Ids decide wherever both sides report the same provider: one disagreement
/// is a different title, whatever else agrees, and one agreement with none
/// against it is the same. Without a shared provider, an episode is the same
/// when its season and number are equal and its series (`resumeTitle`) is
/// equal; anything else when its title is equal and both carry the same year.
/// Titles compare by their words, punctuation aside (`normaliseStreamTitle`).
/// A year missing on either side is not evidence. When in doubt the
/// answer is false: a wrong merge hides something somebody is watching, a
/// missed one shows a duplicate.
bool sameResumeTitle(StreamItem a, StreamItem b) {
  if (a.kind != b.kind) return false;
  var agreed = 0;
  for (final (left, right) in [
    (a.externalIds.tmdb, b.externalIds.tmdb),
    (a.externalIds.tvdb, b.externalIds.tvdb),
    (a.externalIds.imdb, b.externalIds.imdb),
  ]) {
    final x = _idOf(left);
    final y = _idOf(right);
    if (x == null || y == null) continue;
    if (x != y) return false;
    agreed++;
  }
  if (agreed > 0) return true;

  if (a.kind == StreamItemKind.episode) {
    final season = a.seasonNumber;
    final number = a.episodeNumber;
    if (season == null ||
        number == null ||
        season != b.seasonNumber ||
        number != b.episodeNumber) {
      return false;
    }
    return _sameTitle(resumeTitle(a), resumeTitle(b));
  }
  final year = a.year;
  return year != null && year == b.year && _sameTitle(a.title, b.title);
}

/// A provider id as compared: trimmed, lower case; empty is no id.
String? _idOf(String? id) {
  final trimmed = id?.trim().toLowerCase();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Two titles are the same when their normalised words are equal and not
/// empty. Servers differ in punctuation the title does not, a curly and a
/// straight apostrophe for one, so the comparison is by words.
bool _sameTitle(String a, String b) {
  final left = normaliseStreamTitle(a);
  return left != null && left == normaliseStreamTitle(b);
}

/// Continue watching's rows as one row per title: every server's rows
/// (connection order, each server's own order) grouped by [sameResumeTitle].
///
/// Rows of one connection never merge with each other. A group shows its most
/// recently played copy; when any copy has no date, the copy furthest in,
/// and a tie keeps the earliest in [rows]. The others are its `also`, in
/// input order. The result puts the groups whose shown copy has a date first,
/// newest first, then the undated ones, all in input order where they tie.
List<ResumeRow> mergeResumeRows(List<ResumeRow> rows) {
  final groups = <List<ResumeRow>>[];
  for (final row in rows) {
    final index = groups.indexWhere(
      (group) => group.every(
        (member) =>
            member.instanceId != row.instanceId &&
            sameResumeTitle(member.item, row.item),
      ),
    );
    if (index < 0) {
      groups.add([row]);
    } else {
      groups[index].add(row);
    }
  }

  final shown = [for (final group in groups) _showing(group)];
  final order = [for (var i = 0; i < shown.length; i++) i]
    ..sort((a, b) {
      final dated = (shown[a].item.lastPlayedAt != null ? 0 : 1).compareTo(
        shown[b].item.lastPlayedAt != null ? 0 : 1,
      );
      if (dated != 0) return dated;
      final ca = shown[a].item.lastPlayedAt;
      final cb = shown[b].item.lastPlayedAt;
      if (ca != null && cb != null && ca != cb) return cb.compareTo(ca);
      return a.compareTo(b);
    });
  return [for (final i in order) shown[i]];
}

/// The copy a group shows, with the other copies as its `also`.
ResumeRow _showing(List<ResumeRow> group) {
  final undated = group.any((row) => row.item.lastPlayedAt == null);
  var best = group.first;
  for (final row in group.skip(1)) {
    final better = undated
        ? (row.item.resumeOffsetMs ?? -1) > (best.item.resumeOffsetMs ?? -1)
        : row.item.lastPlayedAt!.isAfter(best.item.lastPlayedAt!);
    if (better) best = row;
  }
  return (
    service: best.service,
    instanceId: best.instanceId,
    connectionName: best.connectionName,
    item: best.item,
    also: [
      for (final row in group)
        if (row.instanceId != best.instanceId)
          (
            service: row.service,
            instanceId: row.instanceId,
            connectionName: row.connectionName,
          ),
    ],
  );
}
