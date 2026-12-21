/// Deluge's states in the app's five tones, in one place, for the queue plate,
/// the Overview and the torrent's page to read the same torrent the same way.
library;

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';

/// How a torrent's current state reads on the five-arm tone rule.
///
///  * **amber** for anything [DelugeTorrent.warning] names: an error the daemon
///    reports, or a tracker failure that leaves the torrent with nobody to ask.
///    Both are faults: the client answered, and what it answered is that this
///    torrent cannot go on. Red would claim it never replied. A *Stuck* one is
///    amber too, on the surfaces that hold a clock (`delugeTrouble`).
///  * **green** for seeding, the one state that means "this one is done".
///  * **blue** for work in flight (a download, a check, a move, space being
///    allocated) and for the queue: a torrent waiting its turn is in line, as
///    queued reads blue in every other queue the app draws.
///  * **neutral** for stopped, and for a state this app has no name for: a
///    deliberate stop must not compete with what is actually wrong, and an
///    unknown word is not evidence of anything.
StatusTone delugeTorrentTone(DelugeTorrent torrent) {
  if (torrent.warning != null) return StatusTone.warning;
  return switch (torrent.state) {
    DelugeState.error => StatusTone.warning,
    DelugeState.seeding => StatusTone.success,
    DelugeState.downloading ||
    DelugeState.checking ||
    DelugeState.allocating ||
    DelugeState.moving ||
    DelugeState.queued => StatusTone.info,
    DelugeState.paused || DelugeState.unknown => StatusTone.neutral,
  };
}

/// How one tracker's last announce reads on the five-arm tone rule.
///
///  * **amber** after a failed announce: a fault, and the daemon alive enough
///    to say so.
///  * **blue** while an announce is on its way.
///  * **green** once it has answered.
///  * **neutral** before the first announce: the resting state of a torrent
///    just added, or of one that is stopped.
StatusTone delugeTrackerTone(DelugeTracker tracker) {
  if (tracker.failed) return StatusTone.warning;
  if (tracker.updating) return StatusTone.info;
  return tracker.verified ? StatusTone.success : StatusTone.neutral;
}
