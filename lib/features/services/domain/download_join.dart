/// Which arr item a download belongs to: the one join between an \*arr's
/// queue and the download clients moving its bytes.
///
/// Home and Activity both read it. Activity had none: a torrent qBittorrent
/// called stalled read "Downloading" there because its arr still said so,
/// while Home had already made it a decision. One function, so the two
/// surfaces cannot disagree about which download is which.
library;

/// The key a download goes by on both sides, case-folded.
///
/// An \*arr queue record names the client's own id for the transfer it tracks
/// in `downloadId`: the torrent hash (upper case; qBittorrent,
/// Transmission and Deluge report it in lower), the SABnzbd `nzo_id`, the
/// NZBGet job's `drone` parameter (its NZBID only when it has none). So the two
/// rows for one grab are the same key in two spellings.
String downloadJoinKey(String? id) => id?.trim().toLowerCase() ?? '';

/// One arr row and the client row moving the same bytes, when one is.
typedef JoinedDownload<A, C> = ({A arr, C? client});

/// The arr rows, each with its client row, in the arr's order, and the client
/// rows no arr claims: a torrent added by hand.
class DownloadJoin<A, C> {
  const DownloadJoin({required this.joined, required this.unclaimed});

  final List<JoinedDownload<A, C>> joined;

  /// In the clients' order.
  final List<C> unclaimed;
}

/// Matches every arr row to the client row with the same download id.
///
/// Several arr rows may meet one client row: Sonarr files a season pack as
/// one record per episode, all carrying the torrent's id, and each of them
/// is that torrent. The first client row with an id wins when two clients
/// report the same one. A row with no id joins nothing: nothing says which
/// download it is.
///
/// Pure and generic, so Home's rows and Activity's records go through the same
/// rule and it is testable without a container.
DownloadJoin<A, C> joinDownloads<A, C>({
  required Iterable<A> arr,
  required Iterable<C> clients,
  required String? Function(A row) arrDownloadId,
  required String? Function(C row) clientDownloadId,
}) {
  final clientRows = clients.toList(growable: false);
  final byId = <String, int>{};
  for (var index = 0; index < clientRows.length; index++) {
    final id = downloadJoinKey(clientDownloadId(clientRows[index]));
    if (id.isNotEmpty) byId.putIfAbsent(id, () => index);
  }

  final claimed = <int>{};
  final joined = <JoinedDownload<A, C>>[];
  for (final row in arr) {
    final id = downloadJoinKey(arrDownloadId(row));
    final index = id.isEmpty ? null : byId[id];
    if (index != null) claimed.add(index);
    joined.add((arr: row, client: index == null ? null : clientRows[index]));
  }

  return DownloadJoin(
    joined: joined,
    unclaimed: [
      for (var index = 0; index < clientRows.length; index++)
        if (!claimed.contains(index)) clientRows[index],
    ],
  );
}
