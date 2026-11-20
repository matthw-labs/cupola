import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/services/domain/download_client_faults.dart';

enum TransmissionQueueGroup {
  attention('Needs attention'),
  downloading('Downloading'),
  waiting('Waiting'),
  seeding('Seeding'),
  stopped('Stopped'),
  other('Other');

  const TransmissionQueueGroup(this.label);
  final String label;

  static TransmissionQueueGroup of(TransmissionTorrent torrent, DateTime now) {
    if (torrent.errorKind.isBlocking ||
        transmissionInFlight(torrent, now: now)?.fault != null) {
      return attention;
    }
    return switch (torrent.status) {
      TransmissionStatus.download => downloading,
      TransmissionStatus.checkWait ||
      TransmissionStatus.check ||
      TransmissionStatus.downloadWait ||
      TransmissionStatus.seedWait => waiting,
      TransmissionStatus.seed => seeding,
      TransmissionStatus.stopped => stopped,
      TransmissionStatus.unknown => other,
    };
  }
}

typedef TransmissionQueueSort = DownloadQueueSort;

extension TransmissionQueueOrdering on DownloadQueueSort {
  num? numberOf(TransmissionTorrent torrent, {required bool stale}) {
    final (field, value) = switch (this) {
      DownloadQueueSort.queue => ('queuePosition', torrent.queuePosition),
      DownloadQueueSort.progress => ('percentDone', torrent.percentDone),
      DownloadQueueSort.eta => ('eta', stale ? -1 : torrent.eta),
      DownloadQueueSort.download => (
        'rateDownload',
        stale ? -1 : torrent.rateDownload,
      ),
      DownloadQueueSort.upload => (
        'rateUpload',
        stale ? -1 : torrent.rateUpload,
      ),
      DownloadQueueSort.size => ('totalSize', torrent.totalSize),
      DownloadQueueSort.added => (
        'addedDate',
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
  /// values. Ties retain the order from the daemon's most recent sample.
  List<TransmissionTorrent> order(
    List<TransmissionTorrent> torrents, {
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
