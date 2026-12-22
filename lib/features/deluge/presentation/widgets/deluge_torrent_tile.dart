import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/domain/deluge_tone.dart';

/// A Deluge torrent, on the app's one queue plate ([DownloadQueueTile]).
///
/// What is Deluge's is only what the plate lets a client differ in: the state
/// in its words, the reason when it cannot go on, the two rates, the ratio, and
/// the per-torrent command menu.
class DelugeTorrentTile extends StatelessWidget {
  /// The Overview's sample of the queue: the row alone, with nothing to tap.
  const DelugeTorrentTile.preview({
    super.key,
    required this.torrent,
    required this.trouble,
    this.sampleAge,
  }) : actions = null,
       sortDetail = null,
       showStatusMarker = true,
       selected = false,
       onTap = null,
       onLongPress = null;

  const DelugeTorrentTile.inGroup({
    super.key,
    required this.torrent,
    required this.trouble,
    this.actions,
    this.sampleAge,
    this.sortDetail,
    required this.showStatusMarker,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  final String? sortDetail;
  final bool showStatusMarker;

  final DelugeTorrent torrent;

  /// What is wrong with it (`delugeTrouble`), said in the state's place; null
  /// when nothing is.
  final String? trouble;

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
    return DownloadQueueTile.inGroup(
      title: torrent.name,
      // One figure, chosen by direction: while bytes are coming in, what is left
      // and how long that will take; once there is nothing left to arrive, the
      // ratio.
      subtitleLead: sortDetail,
      subtitle: torrent.isIncoming
          ? [
              torrent.remainingLabel,
              if (torrent.eta > 0 && torrent.rateDownload > 0)
                formatTimeSpan(Duration(seconds: torrent.eta)),
            ].join(dotSeparator)
          : 'Ratio ${torrent.ratioLabel}',
      progress: _drawsBar ? torrent.progress : null,
      percentage: wholePercent(torrent.progress * 100),
      accent: ServiceKey.deluge.accent,
      statusLabel: trouble ?? torrent.stateLabel,
      showStatusMarker: showStatusMarker,
      statusTone: _tone,
      metrics: [
        if (torrent.rateDownload > 0)
          DownloadQueueMetric(
            label: '↓ ${torrent.downloadSpeedLabel}',
            accented: true,
            // Screen readers disagree about the arrow: some skip it, some name
            // the character. Spelt out, it is a sentence.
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
  /// A finished one has none: a full bar under a seeding row reads as
  /// "finishing" about something that finished. Nor does one that only waits its
  /// turn, one the daemon stopped with an error, or a magnet with nothing to
  /// measure yet: an empty bar under any of those says "stuck" about a transfer
  /// that has not begun. A *stopped* torrent keeps its bar, because where it got
  /// to is the thing the user stopped it at, and one being checked shows how far
  /// the check has come.
  bool get _drawsBar =>
      torrent.progress < 1 &&
      torrent.totalSize > 0 &&
      torrent.warning == null &&
      torrent.state != DelugeState.queued;

  /// Shared with the Overview's Finished region through [delugeTorrentTone],
  /// because the two surfaces draw the same torrent.
  StatusTone get _tone =>
      trouble == null ? delugeTorrentTone(torrent) : StatusTone.warning;
}
