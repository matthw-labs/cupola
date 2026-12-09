import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/torrent_tone.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// A torrent, on the app's one queue plate.
///
/// This used to be a full second implementation of [DownloadQueueTile]: 267
/// lines with its own radius, padding, leading glyph tile, state chip, progress
/// bar and speed labels, which is the exact duplication the shared widget was
/// written to prevent, and it had already drifted in the ways duplicates do: no
/// semantics container at all (a screen reader walked a torrent as four unlabelled
/// fragments), a state chip painted from raw `AppColors` constants that measure
/// between 1.4:1 and 2.1:1 on the light theme, and its own `AppRadius`/`Border`
/// spelling that no longer matched the two Usenet dashboards.
///
/// What is left is the mapping, which is the only part that was ever
/// qBittorrent's: field names, the state vocabulary, and the two transfer rates.
/// Three things differ between clients on this plate: the label chip, the
/// metrics and the menu items, and all three of qBittorrent's are below.
class TorrentTile extends StatelessWidget {
  final Torrent torrent;
  final bool selected;

  /// How old this row's figures are, when the page is showing the last list it
  /// read under a fault band; null when they are current. The plate trades the
  /// ETA for it (see [DownloadQueueTile.sampleAge]).
  final Duration? sampleAge;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// The row's trailing ⋯, when the host supplies one.
  ///
  /// A slot rather than a menu built here: decision 28 puts the per-torrent
  /// commands behind a 44pt trailing target and leaves long-press to selection,
  /// and the commands themselves need the screen's `ref` to dispatch. The
  /// qBittorrent screen passes [TorrentRowMenu], the same commands its detail
  /// page's Actions tab runs, so a torrent is stopped or removed in place as it
  /// is on the other three clients.
  final Widget? actions;

  const TorrentTile({
    super.key,
    required this.torrent,
    this.selected = false,
    this.sampleAge,
    this.onTap,
    this.onLongPress,
    this.actions,
  }) : _grouped = false,
       displayState = null,
       showStatusMarker = true,
       sortDetail = null;

  const TorrentTile.inGroup({
    super.key,
    required this.torrent,
    required this.displayState,
    required this.showStatusMarker,
    this.sortDetail,
    this.selected = false,
    this.sampleAge,
    this.onTap,
    this.onLongPress,
    this.actions,
  }) : _grouped = true;

  final bool _grouped;
  final TorrentState? displayState;
  final bool showStatusMarker;
  final String? sortDetail;

  @override
  Widget build(BuildContext context) {
    final state = displayState ?? torrent.parsedState;
    final eta = torrent.etaFormatted;

    final tile = _grouped ? DownloadQueueTile.inGroup : DownloadQueueTile.new;
    return tile(
      subtitleLead: sortDetail,
      showStatusMarker: showStatusMarker,
      title: torrent.name,
      // What the old row put on its second line, in the plate's own order. The
      // ETA only when there is one: qB answers 8640000 seconds for "never",
      // which `etaFormatted` renders `∞` for the detail page, and that is
      // every seeding torrent. Beside a size it read as a figure about the
      // size, and a screen reader said "infinity".
      subtitle: <String>[
        torrent.sizeFormatted,
        if (eta.isNotEmpty && eta != '∞') eta,
      ].join(dotSeparator),
      // Null, not zero, for a torrent that has not started. A checking, queued
      // or errored torrent has no meaningful bar, and the old row expressed that
      // by conditionally omitting the widget; the plate expresses it in the
      // value, so the same fact is stated once instead of twice.
      progress: _drawsBar(state) ? torrent.progress : null,
      percentage: wholePercent(torrent.progress * 100),
      accent: ServiceKey.qbittorrent.accent,
      statusLabel: state.label,
      statusTone: qbittorrentStateTone(state),
      metrics: [
        if (torrent.dlSpeed > 0)
          DownloadQueueMetric(
            label: '↓ ${torrent.dlSpeedFormatted}',
            accented: true,
            // The arrow is the whole meaning of this figure and screen readers
            // do not agree on what to do with it: some skip it, some say
            // "downwards arrow". Spelt out, it is a sentence.
            spoken: 'downloading at ${torrent.dlSpeedFormatted}',
          ),
        if (torrent.upSpeed > 0)
          DownloadQueueMetric(
            label: '↑ ${torrent.upSpeedFormatted}',
            spoken: 'uploading at ${torrent.upSpeedFormatted}',
          ),
      ],
      selected: selected,
      sampleAge: sampleAge,
      onTap: onTap,
      onLongPress: onLongPress,
      actions: actions,
    );
  }

  /// Whether this state has a transfer to draw a bar for.
  ///
  /// A complete torrent has no bar either: it is seeding, and a full bar under
  /// a seeding row says "finishing" about something that finished.
  bool _drawsBar(TorrentState state) =>
      torrent.progress < 1 &&
      state != TorrentState.queuedDl &&
      state != TorrentState.queuedUp &&
      state != TorrentState.error;
}
