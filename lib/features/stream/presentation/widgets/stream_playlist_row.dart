import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

/// One playlist as the Libraries tab's Playlists view draws it, on every
/// server: a glyph, the name, what it holds and how long, the date it moved
/// where the server carries one, and how many entries at the end. Tapping
/// it opens the playlist's entries (`StreamPlaylistScreen`), in order.
///
/// One widget for the three servers, because the view is one view: each server
/// maps its own answer into these fields (Plex's `/playlists`, Jellyfin's and
/// Emby's `GET /Items?includeItemTypes=Playlist`) and the row never asks which
/// server it is on. Nothing here invents a field: a server that did not say a
/// count reads an em dash, and [updatedNote] is null where the endpoint has no
/// such fact, so the line simply ends earlier.
class StreamPlaylistRow extends StatelessWidget {
  const StreamPlaylistRow({
    super.key,
    required this.title,
    required this.itemCount,
    required this.durationMs,
    required this.mediaLabel,
    this.smart = false,
    this.updatedNote,
    this.onTap,
  });

  final String title;

  /// How many entries the playlist holds, or null when the server did not say.
  final int? itemCount;

  /// Total run time in milliseconds, or null when absent.
  final int? durationMs;

  /// The server's word for what it holds, already lowered (`video`, `audio`),
  /// or null.
  final String? mediaLabel;

  /// Plex's smart playlists: a rule, not a list, and the one kind that is not
  /// neutral.
  final bool smart;

  /// The update atom, already worded: Plex's `/playlists` carries `updatedAt`
  /// and passes `Updated 4 days ago` (or `Updated unavailable` when the field
  /// was absent); the MediaBrowser servers' item query carries no update date
  /// and passes null, so the row says the two facts it has.
  final String? updatedNote;

  /// Opens the playlist. Set together with the hint the row speaks, or
  /// neither: a row that opens something says where it leads, and a plain
  /// record says nothing it cannot do.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = title.trim().isEmpty ? 'Untitled playlist' : title.trim();
    final kind = smart ? 'Smart playlist' : 'Playlist';
    final media = mediaLabel?.trim().isEmpty ?? true
        ? 'Media type unavailable'
        : mediaLabel!.trim();
    final duration = _durationLabel(durationMs);
    final itemLabel = itemCount == null
        ? 'Items unavailable'
        : countLabel(itemCount!, 'item');
    final detail = [media, ?duration, ?updatedNote].join(dotSeparator);
    return ServiceRecordRow(
      icon: smart
          ? Symbols.auto_awesome_rounded
          : Symbols.playlist_play_rounded,
      tone: smart ? StatusTone.info : StatusTone.neutral,
      title: name,
      detail: detail,
      trailing: itemCount == null ? '—' : '$itemCount',
      semanticLabel: '$name, $kind, $itemLabel, ${spokenFromDotted(detail)}',
      onTap: onTap,
      semanticHint: onTap == null ? null : 'opens this playlist',
    );
  }

  static String? _durationLabel(int? milliseconds) {
    // Zero is an empty playlist's answer, not a run time: it says nothing
    // about how long anything in it runs, so the detail leaves it out.
    if (milliseconds == null || milliseconds <= 0) return null;
    return formatTimeSpan(Duration(milliseconds: milliseconds));
  }
}
