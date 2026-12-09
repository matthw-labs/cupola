import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/domain/transmission_tone.dart';

/// A Transmission torrent, on the app's one queue plate.
///
/// This was the **last** private copy of [DownloadQueueTile]: qBittorrent's went
/// this morning, SABnzbd's and NZBGet's before it. What it carried that the
/// plate now carries for every client: its own radius and 11px padding, a
/// hand-rolled `LinearProgressIndicator`, a percentage painted from
/// `AppColors.transmission`, a warning line painted from `AppColors.warning`, and
/// was not Transmission's; it was four clients' worth of the same row drifting
/// apart. What genuinely is Transmission's is below: the daemon's own status
/// vocabulary, the stall/error phrase it reports, the two rates, the ratio, and
/// the per-torrent command menu no other client here has.
///
/// The three things the design lets a client differ in are exactly the three
/// used: the label chip, the metrics and the menu.
class TransmissionTorrentTile extends StatelessWidget {
  const TransmissionTorrentTile({
    super.key,
    required this.torrent,
    this.actions,
    this.sampleAge,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  }) : _inGroup = false,
       sortDetail = null,
       highlightWarning = true,
       showStatusMarker = true;

  const TransmissionTorrentTile.preview({
    super.key,
    required this.torrent,
    this.sampleAge,
  }) : _inGroup = true,
       actions = null,
       sortDetail = null,
       highlightWarning = true,
       showStatusMarker = true,
       selected = false,
       onTap = null,
       onLongPress = null;

  const TransmissionTorrentTile.inGroup({
    super.key,
    required this.torrent,
    this.actions,
    this.sampleAge,
    this.sortDetail,
    required this.highlightWarning,
    required this.showStatusMarker,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  }) : _inGroup = true;

  final String? sortDetail;
  final bool highlightWarning;
  final bool showStatusMarker;

  final bool _inGroup;

  final TransmissionTorrent torrent;

  /// How old this row's figures are, when the page is showing the last list it
  /// read under a fault band; null when they are current. The plate trades its
  /// second line for it (see [DownloadQueueTile.sampleAge]).
  final Duration? sampleAge;

  /// The row's trailing ⋯.
  ///
  /// A slot rather than a menu built here, for the reason the plate takes one:
  /// the commands dispatch through the screen's `ref`, and a tile that reached
  /// for a provider would be a screen again. The commands sit behind a 44pt
  /// trailing target rather than a long-press: a menu reachable only by
  /// long-press is a menu a pointer user and a switch user cannot reach at all.
  final Widget? actions;

  /// Whether this row is part of a multi-select; the plate draws the fill and
  /// the border.
  final bool selected;

  /// A tap opens the torrent's own page, or adds the row to a selection already
  /// being made; a long press starts one.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    // The daemon's own sentence when it has one: "Stalled", or the error string
    // it reported, and its plain status otherwise. It used to be printed as a
    // coloured prefix glued onto the front of the subtitle, which is the same
    // fact in a place where nothing could read it as a state.
    final warning = highlightWarning ? torrent.warning : null;
    final incoming = torrent.status.isIncoming;

    final tile = _inGroup ? DownloadQueueTile.inGroup : DownloadQueueTile.new;
    return tile(
      title: torrent.name,
      // One figure, chosen by direction. While bytes are coming in, what is
      // left is the fact that changes; once the torrent is seeding or stopped
      // there is nothing left to arrive and the ratio is what the user is
      // actually watching. The rates moved to the metric row and the status to
      // the chip, so this line no longer repeats either.
      // While it moves, how long the rest will take beside what is left, as
      // the other clients' rows say it; no estimate, no clause.
      subtitleLead: sortDetail,
      subtitle: incoming
          ? [
              torrent.remainingLabel,
              if (torrent.eta > 0 && torrent.rateDownload > 0)
                formatTimeSpan(Duration(seconds: torrent.eta)),
            ].join(dotSeparator)
          : 'Ratio ${torrent.ratioLabel}',
      progress: _drawsBar ? torrent.progress : null,
      percentage: wholePercent(torrent.progress * 100),
      accent: ServiceKey.transmission.accent,
      statusLabel: warning ?? torrent.status.label,
      showStatusMarker: showStatusMarker,
      statusTone: _tone,
      metrics: [
        if (torrent.rateDownload > 0)
          DownloadQueueMetric(
            label: '↓ ${torrent.downloadSpeedLabel}',
            accented: true,
            // The arrow carries the whole meaning and screen readers disagree
            // about it: some skip it, some name the character. Spelt out, it
            // is a sentence.
            spoken: 'downloading at ${torrent.downloadSpeedLabel}',
          ),
        if (torrent.rateUpload > 0)
          DownloadQueueMetric(
            label: '↑ ${torrent.uploadSpeedLabel}',
            spoken: 'uploading at ${torrent.uploadSpeedLabel}',
          ),
      ],
      actions: actions,
      sampleAge: sampleAge,
      selected: selected,
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }

  /// Whether this torrent has a transfer worth drawing a bar for.
  ///
  /// A finished torrent has none. It is seeding, and a full bar under a seeding
  /// row reads as "finishing" about something that finished. Nor does one that
  /// is only queued, or one the daemon has stopped with an error: a 0% bar under
  /// either says "stuck" about a transfer that has not begun. A *stopped*
  /// torrent keeps its bar, because where it got to is the thing the user
  /// stopped it at.
  bool get _drawsBar =>
      torrent.progress < 1 &&
      !torrent.errorKind.isBlocking &&
      torrent.status != TransmissionStatus.downloadWait &&
      torrent.status != TransmissionStatus.seedWait &&
      torrent.status != TransmissionStatus.checkWait;

  /// Transmission's eight states in the app's five tones.
  ///
  /// The private row had no state chip at all: it printed the status as prose
  /// and coloured only the *warning* case, in `AppColors.warning` straight from
  /// the palette. The mapping itself is not this widget's: it is shared with
  /// the Overview's Finished region through [transmissionTorrentTone], because
  /// the two surfaces draw the **same torrent** and a second copy of the switch
  /// is how they came to disagree about it.
  StatusTone get _tone =>
      transmissionTorrentTone(torrent, includeWarning: highlightWarning);
}
