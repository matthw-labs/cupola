import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';

/// The four moves qBittorrent's queue offers, one call each.
///
/// Built from the qBittorrent 5.0 WebUI API wiki, one section per value:
/// *Increase torrent priority* (`increasePrio`), *Decrease torrent priority*
/// (`decreasePrio`), *Maximal torrent priority* (`topPrio`) and *Minimal
/// torrent priority* (`bottomPrio`). Every one takes `hashes`, pipes between
/// them, as the client's other torrent writes do, and answers **409 when
/// torrent queueing is not enabled**, which [endpoint]'s callers render as one
/// calm sentence rather than a fault.
enum QbittorrentQueueMove {
  top('topPrio', 'Move to top'),
  up('increasePrio', 'Move up'),
  down('decreasePrio', 'Move down'),
  bottom('bottomPrio', 'Move to bottom');

  const QbittorrentQueueMove(this.endpoint, this.label);

  /// The last segment of `/api/v2/torrents/<endpoint>`.
  final String endpoint;

  /// The row menu's and the page's words for it.
  final String label;
}

/// Whether the server is ordering its queue, read off the list it just sent.
///
/// *Get torrent list* documents `priority` as "Torrent priority. Returns -1 if
/// queuing is disabled or torrent is in seed mode", so -1 alone proves nothing
/// (a seeding torrent keeps -1 with queueing on). A list where **no** torrent
/// reports a real position, then, is the only evidence the app has that
/// queueing is switched off, and it is what withholds the moves and the sort:
/// the endpoints would answer 409 and the controls would be promises that fail.
bool qbittorrentQueueOrderingAvailable(Iterable<Torrent> torrents) =>
    torrents.any((torrent) => torrent.hasQueuePriority);

/// The queue order sort's key for [torrent]: its `priority`, or null for -1.
///
/// Null is how the shared list already draws a missing key (after the known
/// ones, in either direction), so a seeding torrent and a torrent with no
/// position land at the end of the queue order rather than at its top.
num? qbittorrentQueueSortKey(Torrent torrent) =>
    torrent.hasQueuePriority ? torrent.priority : null;
