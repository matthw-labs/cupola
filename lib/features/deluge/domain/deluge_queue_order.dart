import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/services/domain/download_client_faults.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';

/// What is wrong with [torrent], in the words its row says it with, or null.
///
/// Deluge's own sentence for an error or a dead tracker. *Stuck* for a download
/// with nothing arriving past the threshold, which Deluge has no word for: the
/// clock that calls it a fault is the app's, so every surface asks here, and
/// none files a torrent under Needs you while its row says *Downloading*.
String? delugeTrouble(DelugeTorrent torrent, DateTime now) =>
    torrent.warning ??
    (delugeInFlight(torrent, now: now)?.fault == null
        ? null
        : StateWord.stuck.label);

/// The Queue tab's sections, in Transmission's order and words.
enum DelugeQueueGroup {
  attention('Needs you'),
  downloading('Downloading'),
  waiting('Waiting'),
  seeding('Seeding'),
  stopped('Stopped'),
  other('Other');

  const DelugeQueueGroup(this.label);
  final String label;

  static DelugeQueueGroup of(DelugeTorrent torrent, DateTime now) {
    if (delugeTrouble(torrent, now) != null) return attention;
    return switch (torrent.state) {
      DelugeState.downloading => downloading,
      DelugeState.allocating ||
      DelugeState.checking ||
      DelugeState.queued ||
      DelugeState.moving => waiting,
      DelugeState.seeding => seeding,
      DelugeState.paused => stopped,
      DelugeState.error => attention,
      DelugeState.unknown => other,
    };
  }
}

typedef DelugeQueueSort = DownloadQueueSort;

extension DelugeQueueOrdering on DownloadQueueSort {
  /// The figure [torrent] sorts by, or null when it has none: a negative one
  /// is Deluge's "not in the queue" or "no estimate", never a rank.
  num? numberOf(DelugeTorrent torrent, {required bool stale}) {
    final (field, value) = switch (this) {
      DownloadQueueSort.queue => ('queue', torrent.queuePosition),
      DownloadQueueSort.progress => ('progress', torrent.progress),
      DownloadQueueSort.eta => ('eta', stale ? -1 : torrent.eta),
      DownloadQueueSort.download => (
        'download_payload_rate',
        stale ? -1 : torrent.rateDownload,
      ),
      DownloadQueueSort.upload => (
        'upload_payload_rate',
        stale ? -1 : torrent.rateUpload,
      ),
      DownloadQueueSort.size => ('total_size', torrent.totalSize),
      DownloadQueueSort.added => (
        'time_added',
        torrent.addedDate > 0 ? torrent.addedDate : -1,
      ),
      DownloadQueueSort.name => ('', -1),
    };
    return !value.isFinite ||
            value < 0 ||
            torrent.missingSortFields.contains(field)
        ? null
        : value;
  }

  /// Null means a key is unavailable. Unknown values always follow known
  /// values. Ties retain the order of the daemon's most recent answer.
  List<DelugeTorrent> order(
    List<DelugeTorrent> torrents, {
    required bool reverse,
    required bool stale,
  }) => orderRows(
    torrents,
    (torrent) => this == DownloadQueueSort.name
        ? (torrent.name.isEmpty ? null : torrent.name)
        : numberOf(torrent, stale: stale),
    reverse: reverse,
  );
}
