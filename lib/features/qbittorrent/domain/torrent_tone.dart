/// qBittorrent's states in the app's five tones, in one place.
///
/// It lives here rather than beside a surface because two surfaces need it (the
/// queue plate and the Overview's Finished today region), and a second private
/// copy is how Transmission's own two copies drifted apart: one torrent read as
/// a neutral chip in the queue and a green dot below it.
library;

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';

/// How a torrent's current state reads on the five-arm tone rule.
///
///  * **green** for seeding, the only state that means "this one is done";
///  * **amber** for stalled and error, both *faults*: something that should be
///    moving and is not. Red would claim the client did not answer, and it did:
///    it answered by telling us the torrent is stuck;
///  * **blue** for a live download, which is work in flight, for files on
///    their way to another folder, and for a torrent queued for its turn: it
///    is in line, as a queued grab is in an arr's queue, a queued job in
///    SABnzbd's and NZBGet's. It used to be neutral here and in Transmission
///    alone, so one word read in two tones;
///  * **neutral** for paused and unknown: deliberate stops, which are the
///    normal resting state of a torrent client and must not compete for
///    attention with the two states that are actually wrong.
///
/// `error` losing its red is the one that will look like a regression and is
/// not: a torrent qB reports as errored is a fault it reported, and red in this
/// app is reserved for a connection that never replied at all.
StatusTone qbittorrentStateTone(TorrentState state) => switch (state) {
  TorrentState.seeding => StatusTone.success,
  TorrentState.stalled || TorrentState.error => StatusTone.warning,
  TorrentState.downloading ||
  TorrentState.metaDownloading ||
  TorrentState.checking ||
  TorrentState.movingFiles ||
  TorrentState.queuedDl ||
  TorrentState.queuedUp => StatusTone.info,
  TorrentState.paused || TorrentState.unknown => StatusTone.neutral,
};
