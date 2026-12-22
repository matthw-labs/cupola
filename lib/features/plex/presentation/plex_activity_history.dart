import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/lifecycle/pull_settle.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/plex/domain/models/plex_models.dart';
import 'package:cupola/features/plex/presentation/plex_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_history_list.dart';

/// What was watched on a Plex server, a section a day, newest first: the
/// History pill of its Activity tab.
///
/// `GET /status/sessions/history/all` (the Plex Media Server OpenAPI,
/// `paths./status/sessions/history/all.get`), asked for `viewedAt:desc` and one
/// page of `X-Plex-Container-Size`, with the container's `totalSize` beside
/// the rows so a capped page reads as a floor (`50+ recorded`).
///
/// **The list is already scoped to the token.** The endpoint's own description
/// is "Admin can see all users, others can only see their own", so an
/// administrator's token reads the household and any other reads its own
/// history: the client filters nothing and the pill is drawn for every token,
/// because the server has an honest answer for all of them. No row names a
/// person either: `accountID` is in the answer, but there is no name here to
/// put beside it, and an id is not a person's word.
///
/// Drawn with [StreamHistoryList], the same list and the same day headings the
/// Jellyfin and Emby log uses: one History view across the three servers.
class PlexActivityHistory extends ConsumerWidget {
  const PlexActivityHistory({super.key, required this.instanceId});

  /// The connection to read; empty is the lens.
  final String instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(plexPlaybackHistoryForProvider(instanceId));
    void reload() {
      ref.invalidate(plexPlaybackHistoryForProvider(instanceId));
      ref.invalidate(plexPlaybackHistoryProvider);
    }

    // A pull holds its spinner until the refetch it asked for has landed:
    // invalidating alone dismissed it over rows that were still stale.
    Future<void> refresh() async {
      reload();
      await settlePull(
        ref.read(plexPlaybackHistoryForProvider(instanceId).future),
      );
    }

    final page = AsyncValueWidget<PlexHistoryPage>(
      value: value,
      serviceName: 'Plex history',
      silentService: ServiceKey.plex,
      instanceId: instanceId,
      onRetry: reload,
      skeleton: const ListRowsShimmer(count: 6, rowHeight: 72),
      isEmpty: (page) => page.entries.isEmpty,
      emptyBuilder: const AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Symbols.history_rounded,
          title: 'No history yet',
          message: 'Plex has recorded no playback on this server.',
        ),
      ),
      data: (page) => StreamHistoryList(
        items: [for (final entry in page.entries) _itemOf(entry)],
        totalCount: page.totalCount,
        onRefresh: refresh,
      ),
    );
    return value.hasError && !value.hasValue
        ? AppScrollablePage(child: page)
        : page;
  }
}

StreamHistoryItem _itemOf(PlexHistoryEntry entry) {
  // An episode's own title is the row's; the show it belongs to is the line
  // under it, the one thing that makes "The Second Cycle" findable.
  final show = entry.grandparentTitle?.trim() ?? '';
  return StreamHistoryItem(
    title: entry.title,
    detail: show,
    at: entry.viewedAt,
    icon: switch (entry.type) {
      'episode' => Symbols.play_circle_rounded,
      'movie' => Symbols.movie_rounded,
      'track' => Symbols.music_note_rounded,
      _ => Symbols.play_circle_rounded,
    },
    // A playback is news, not a fault: the log's neutral, as on the other two.
    tone: StatusTone.neutral,
  );
}
