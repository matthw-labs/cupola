/// What the Deluge Overview reads, and the pure functions that shape it.
///
/// One `web.update_ui` answer holds nearly every row this page draws: the
/// torrents, the labels, the speeds and the free space
/// ([delugeSnapshotProvider]). Beside it the Session region reads the daemon's
/// settings and what this run of it has moved.
///
/// Every windowing rule lives in a top-level pure function taking an explicit
/// `now`, so "finished today" and "how old is this" can be tested at their
/// boundaries without a clock or a container.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/sample_age.dart';
import 'package:cupola/core/utils/session_totals.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/deluge/domain/deluge_tone.dart';
import 'package:cupola/features/deluge/domain/deluge_queue_order.dart';
import 'package:cupola/features/services/presentation/services_history.dart'
    show stallClockProvider;
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

/// Rows the queue sample holds before the Queue tab is the only place the rest
/// are reported.
const int delugeTransferringLimit = 5;

/// Labels the Labels region draws. The header still counts them all.
const int delugeLabelsPreviewLimit = 6;

/// Rows the Finished today region draws.
const int delugeFinishedTodayLimit = 3;

// ─── Transferring ───────────────────────────────────────────────────────────

/// Where a torrent sorts in the queue sample; lower is earlier.
///
/// The order is a judgement about attention rather than about throughput:
/// something that cannot go on comes before something that is working, because
/// only the first needs a person. Within a rank the daemon's own queue decides,
/// which is the order the user arranged in Deluge itself.
int delugeFocusRank(DelugeTorrent torrent, DateTime now) {
  if (delugeTrouble(torrent, now) != null) return 0;
  // Bytes are meant to be coming in.
  if (torrent.isIncoming) return 1;
  // Seeding and actually pushing bytes.
  if (torrent.rateUpload > 0) return 2;
  // Everything at rest: idle seeds, stopped torrents, things queued to seed.
  return 3;
}

/// The torrents the Overview shows, in the order it shows them.
///
/// Sorted rather than filtered: a daemon with nothing downloading still has
/// something worth showing, and a list that filtered to what is incoming would
/// be empty on a seedbox doing exactly what it was asked to.
List<DelugeTorrent> delugeTransferring(
  List<DelugeTorrent> torrents, {
  required DateTime now,
  int limit = delugeTransferringLimit,
}) {
  final sorted = [...torrents];
  sorted.sort((a, b) {
    final byRank = delugeFocusRank(a, now).compareTo(delugeFocusRank(b, now));
    if (byRank != 0) return byRank;
    final byQueue = a.queuePosition.compareTo(b.queuePosition);
    // Name last, so the finished torrents, which all sit outside the queue, do
    // not swap places between two polls.
    return byQueue != 0 ? byQueue : a.name.compareTo(b.name);
  });
  return List.unmodifiable(sorted.take(limit));
}

/// The transfer line: `2 downloading · 18 seeding`, or `—` while the daemon
/// has not said. Never collapsed to "nothing is transferring": the two counts
/// are different questions, and 18 seeds with no download is not idle.
String delugeTransferringSubtitle(List<DelugeTorrent>? torrents) {
  if (torrents == null) return '—';
  final downloading = torrents
      .where((t) => t.state == DelugeState.downloading)
      .length;
  final seeding = torrents.where((t) => t.state == DelugeState.seeding).length;
  return '$downloading downloading\u00A0· $seeding seeding';
}

/// The sample of the queue the Overview draws.
final delugeTransferringProvider =
    FutureProvider.autoDispose<List<DelugeTorrent>>(
      (ref) async => delugeTransferring(
        await ref.watch(delugeTorrentsProvider.future),
        now: ref.watch(stallClockProvider)(),
      ),
      retry: noProviderRetry,
    );

// ─── Labels ─────────────────────────────────────────────────────────────────

/// One label and how many torrents wear it.
@immutable
class DelugeLabelTally {
  const DelugeLabelTally({required this.label, required this.count});

  final String label;
  final int count;

  /// The row as a sentence: a word and a bare numeral, read aloud in sequence,
  /// is a phrase and not a fact.
  String get spoken =>
      joinSpokenParts([label, count == 1 ? '1 torrent' : '$count torrents']);

  @override
  bool operator ==(Object other) =>
      other is DelugeLabelTally && other.label == label && other.count == count;

  @override
  int get hashCode => Object.hash(label, count);
}

/// Every label the daemon holds, busiest first, or null when its Label plugin
/// is off.
///
/// The names are the plugin's own list and the counts come from the torrents:
/// a label nobody wears yet is still a label here, unlike Transmission's, which
/// exist only while a torrent carries them. Ties break alphabetically so the
/// order is stable between two polls.
List<DelugeLabelTally>? delugeLabelTallies(DelugeSnapshot snapshot) {
  final labels = snapshot.labels;
  if (labels == null) return null;
  final counts = {for (final label in labels) label: 0};
  for (final torrent in snapshot.torrents) {
    if (torrent.label.isEmpty) continue;
    counts[torrent.label] = (counts[torrent.label] ?? 0) + 1;
  }
  final tallies = [
    for (final MapEntry(:key, :value) in counts.entries)
      DelugeLabelTally(label: key, count: value),
  ];
  tallies.sort((a, b) {
    final byCount = b.count.compareTo(a.count);
    return byCount != 0 ? byCount : a.label.compareTo(b.label);
  });
  return List.unmodifiable(tallies);
}

/// Every label. The screen caps the rows it draws; the header counts the whole
/// list, so a seventh label is reported even when it is not drawn.
final delugeLabelsProvider =
    FutureProvider.autoDispose<List<DelugeLabelTally>?>(
      (ref) async =>
          delugeLabelTallies(await ref.watch(delugeSnapshotProvider.future)),
      retry: noProviderRetry,
    );

// ─── Session ────────────────────────────────────────────────────────────────

/// One line of the Session region: what the setting is, what it is set to, and
/// why that matters.
@immutable
class DelugeSessionFact {
  const DelugeSessionFact({
    required this.label,
    required this.value,
    required this.icon,
    this.detail = '',
    this.tone = StatusTone.neutral,
  });

  final String label;

  /// Its value, already rendered. `—` when the daemon did not answer.
  final String value;

  /// Why the value is worth a line. Empty when it is self-evident.
  final String detail;

  final IconData icon;

  /// How the value reads. Neutral for every setting at rest: a limit the user
  /// set is a choice, and painting it amber would turn it into an alarm.
  final StatusTone tone;

  /// The row's first line: `Download limit · Not limited`. Label and value
  /// together, and not in the row's trailing slot, which is shaped for a
  /// figure: these values are prose, and there they would be cut short.
  String get titleLine => '$label\u00A0· $value';

  String get spoken =>
      joinSpokenParts([label, value, spokenFromDotted(detail)]);
}

/// One of Deluge's speed limits, rendered in the unit it is typed in there.
String delugeLimitLabel(int kbPerSec) =>
    kbPerSec > 0 ? withUnit(kbPerSec, 'KB/s') : 'Not limited';

/// The Session region's rows.
///
/// The first three are the counters the other torrent clients' regions lead
/// with: what this run of the daemon has moved, and the ratio between the two.
List<DelugeSessionFact> delugeSessionFacts(
  DelugeSession session, {
  required DelugeStats stats,
  required DelugeSessionTotals totals,
}) {
  final free = stats.freeSpace;
  final port = session.activePort;
  return List.unmodifiable([
    DelugeSessionFact(
      label: 'Downloaded this session',
      value: sessionBytesLabel(totals.downloaded),
      icon: Symbols.south_rounded,
    ),
    DelugeSessionFact(
      label: 'Uploaded this session',
      value: sessionBytesLabel(totals.uploaded),
      icon: Symbols.north_rounded,
    ),
    DelugeSessionFact(
      label: 'Session ratio',
      value: sessionRatioLabel(
        downloaded: totals.downloaded,
        uploaded: totals.uploaded,
      ),
      icon: Symbols.balance_rounded,
    ),
    DelugeSessionFact(
      label: 'Download limit',
      value: delugeLimitLabel(session.downloadLimitKb),
      icon: Symbols.south_rounded,
    ),
    DelugeSessionFact(
      label: 'Upload limit',
      value: delugeLimitLabel(session.uploadLimitKb),
      icon: Symbols.north_rounded,
    ),
    DelugeSessionFact(
      label: 'Incoming connections',
      // Deluge's one word on whether its port is open: has anybody come in
      // since it started. "None yet" is not "closed", and is no fault: a daemon
      // with nothing to share is never called on.
      value: stats.hasIncomingConnections ? 'Arriving' : 'None yet',
      detail: port == null ? '' : 'port $port',
      icon: Symbols.lan_rounded,
    ),
    DelugeSessionFact(
      label: 'Free space',
      // A null is the only silence. Zero is a full disk and is printed as one.
      value: free == null ? '—' : formatBytes(free),
      // The path that was measured, on the *daemon's* filesystem: a container's
      // `/downloads` is not the user's.
      detail: session.downloadLocation.isEmpty
          ? 'download folder unknown'
          : session.downloadLocation,
      icon: Symbols.sd_storage_rounded,
      // The one fault this region can carry: a volume with nothing left is not
      // a choice, and is the reason the next grab will fail.
      tone: free == 0 ? StatusTone.warning : StatusTone.neutral,
    ),
  ]);
}

/// The Session region.
final delugeSessionFactsProvider =
    FutureProvider.autoDispose<List<DelugeSessionFact>>((ref) async {
      final session = await ref.watch(delugeSessionProvider.future);
      final stats = await ref.watch(delugeStatsProvider.future);
      final totals = await ref.watch(delugeSessionTotalsProvider.future);
      return delugeSessionFacts(session, stats: stats, totals: totals);
    }, retry: noProviderRetry);

// ─── Finished today ─────────────────────────────────────────────────────────

/// One torrent that finished downloading today.
@immutable
class DelugeFinishedItem {
  const DelugeFinishedItem({
    required this.name,
    required this.detail,
    required this.ratioLabel,
    required this.tone,
    required this.doneAt,
  });

  final String name;

  /// Size, how long ago, and what it is doing now.
  final String detail;

  /// `ratio 2.60`, or `—` when there is none.
  final String ratioLabel;

  final StatusTone tone;

  final DateTime doneAt;

  String get spoken =>
      joinSpokenParts([name, spokenFromDotted(detail), ratioLabel]);
}

/// The torrents whose download completed on the local calendar day of [now],
/// newest first, capped at [limit].
///
/// **Local, and a calendar day rather than a rolling twenty-four hours**: the
/// region is headed `today`, and a torrent that finished at 23:50 last night is
/// not today's news however recent it feels. Deluge reports `completed_time` as
/// epoch **seconds**, and `0` when it never finished.
List<DelugeFinishedItem> delugeFinishedToday(
  List<DelugeTorrent> torrents, {
  required DateTime now,
  int limit = delugeFinishedTodayLimit,
}) {
  final local = now.toLocal();
  final items = <DelugeFinishedItem>[];

  for (final torrent in torrents) {
    if (torrent.doneDate <= 0) continue;
    final doneAt = DateTime.fromMillisecondsSinceEpoch(
      torrent.doneDate * 1000,
    ).toLocal();
    if (doneAt.year != local.year ||
        doneAt.month != local.month ||
        doneAt.day != local.day) {
      continue;
    }

    items.add(
      DelugeFinishedItem(
        name: torrent.name,
        detail: joinDisplayParts([
          // The size on disk, not what is left: nothing is left.
          formatSize(torrent.totalSize),
          formatSampleAge(doneAt, now: now),
          (torrent.warning ?? torrent.stateLabel).toLowerCase(),
        ]),
        ratioLabel: torrent.ratioLabel == '—'
            ? '—'
            : 'ratio ${torrent.ratioLabel}',
        tone: delugeTorrentTone(torrent),
        doneAt: doneAt,
      ),
    );
  }

  items.sort((a, b) => b.doneAt.compareTo(a.doneAt));
  return List.unmodifiable(items.take(limit));
}

/// What finished today.
final delugeFinishedTodayProvider =
    FutureProvider.autoDispose<List<DelugeFinishedItem>>(
      (ref) async => delugeFinishedToday(
        await ref.watch(delugeTorrentsProvider.future),
        now: DateTime.now(),
      ),
      retry: noProviderRetry,
    );
