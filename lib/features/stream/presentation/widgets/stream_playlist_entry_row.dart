import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/media/presentation/open_media.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';

/// One entry in a playlist, in its place: the position, the title, and what
/// the server said of it (the series or artist it belongs to, its year, how
/// long it runs, how far the viewer got).
///
/// A numbered row, not a poster tile: in a playlist the order is the fact,
/// so entry seven says seven, in words a screen reader hears as "Entry 7"
/// rather than "seven" alone. The tile leads with [position] in the same
/// tabular column an episode list uses ([MediaChildTile.numbered]), and the
/// facts line carries the watch state as words wherever there is one, since
/// a resume bar spun into text is the only form of it a reader without sight
/// gets.
///
/// Tapping opens the entry's own page through `openStreamItem`, like every
/// other stream row: a movie or a series on its title page where the server
/// knows its ids, a season or an episode on its series', anything else on
/// the server's own page.
class StreamPlaylistEntryRow extends StatelessWidget {
  const StreamPlaylistEntryRow({
    super.key,
    required this.service,
    required this.item,
    required this.position,
    this.instanceId = '',
  });

  final ServiceKey service;

  /// The connection the entry was read from; empty is the active one.
  final String instanceId;

  final StreamItem item;

  /// Where the entry stands in the playlist, from 1.
  final int position;

  @override
  Widget build(BuildContext context) {
    return MediaChildTile.numbered(
      ordinal: '$position',
      ordinalLabel: 'Entry $position',
      title: item.title.trim().isEmpty ? 'Untitled entry' : item.title.trim(),
      facts: _factsOf(item),
      semanticHint: 'opens this entry',
      onTap: () =>
          context.openStreamItem(service, item, instanceId: instanceId),
    );
  }

  static List<String> _factsOf(StreamItem item) {
    final subtitle = item.subtitle?.trim();
    final duration = item.runtimeMs == null || item.runtimeMs! <= 0
        ? null
        : formatTimeSpan(Duration(milliseconds: item.runtimeMs!));
    final progress = item.resumeProgress;
    final watched = item.isPlayed
        ? 'Watched'
        : progress == null
        ? null
        : '${spokenPercent(progress * 100)} watched';
    final videoWords = item.video?.words;
    final video = videoWords == null || videoWords.isEmpty ? null : videoWords;
    return [
      if (subtitle != null && subtitle.isNotEmpty) subtitle,
      if (item.year != null) '${item.year}',
      ?duration,
      ?video,
      ?watched,
    ];
  }
}
