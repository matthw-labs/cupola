import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/lifecycle/pull_settle.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/jellyfin/domain/models/jellyfin_models.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_admin_placeholder.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/presentation/stream_connection_provider.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_history_list.dart';

/// What a media server recorded, a section a day, newest first: the History
/// pill of the Activity tab.
///
/// One widget for Jellyfin and Emby, like the four tabs beside it: the two
/// servers answer the same `/System/ActivityLog/Entries` with the same fields
/// (`JellyfinActivityEntry`), so the only per-service input is the key that
/// picks the providers, the accent and the words.
///
/// **Not a fault when it is refused.** The endpoint is an administrator's read
/// on both servers, so a household member's token gets
/// [JellyfinAdminPlaceholder] rather than an error: the same calm note the
/// Users, Devices and Tasks tabs draw.
///
/// The rows are the server's own sentences, never a recomposed one: a name can
/// say "Anna started Sintel on Living room TV", and a page that re-worded it
/// would be inventing a fact the server did not record. The day heading groups
/// them the way Tracearr's History does, and the clock time trails each row
/// ([StreamHistoryList], the list Plex's History view draws too).
class JellyfinActivityHistory extends ConsumerWidget {
  const JellyfinActivityHistory({
    super.key,
    required this.service,
    required this.instanceId,
  });

  final ServiceKey service;

  /// The connection to read; empty is the lens.
  final String instanceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final providers = mediaBrowserProvidersOf(service);
    if (ref.watch(providers.lacksAdministratorFor(instanceId))) {
      return JellyfinAdminPlaceholder(
        service: service,
        what: 'the activity log',
        connectionId: streamConnectionIdOf(ref, service, instanceId),
      );
    }
    final value = ref.watch(providers.activityLogFor(instanceId));
    void reload() {
      ref.invalidate(providers.activityLogFor(instanceId));
      ref.invalidate(providers.activityLog);
    }

    // A pull holds its spinner until the refetch it asked for has landed:
    // invalidating alone dismissed it over rows that were still stale.
    Future<void> refresh() async {
      reload();
      await settlePull(ref.read(providers.activityLogFor(instanceId).future));
    }

    final page = AsyncValueWidget<JellyfinActivityLogPage>(
      value: value,
      serviceName: '${service.title} activity log',
      silentService: service,
      instanceId: instanceId,
      onRetry: reload,
      skeleton: const ListRowsShimmer(count: 6, rowHeight: 72),
      isEmpty: (page) => page.entries.isEmpty,
      emptyBuilder: AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Symbols.history_rounded,
          title: 'No activity yet',
          message: '${service.title} has recorded nothing on this server.',
        ),
      ),
      data: (page) => StreamHistoryList(
        items: [for (final entry in page.entries) _itemOf(entry)],
        totalCount: page.totalCount,
        onRefresh: refresh,
      ),
    );
    // A cold failure is a page with Retry, reached by scrolling: the pill that
    // says which view failed is above it, and the one thing that must not
    // happen is a dead pane.
    return value.hasError && !value.hasValue
        ? AppScrollablePage(child: page)
        : page;
  }
}

StreamHistoryItem _itemOf(JellyfinActivityEntry entry) {
  final (icon, tone) = _presentation(entry);
  // The server's sentence already says what happened; the severity is the one
  // fact it leaves implicit in the tone, so a warning or an error says its
  // word as well, for the reader the colour does not reach.
  final severity = entry.isWarning || entry.isError ? entry.severity : '';
  return StreamHistoryItem(
    title: entry.name,
    detail: severity,
    at: entry.at,
    icon: icon,
    tone: tone,
  );
}

/// A warning or an error is the one tone a log can carry: it is a fault the
/// server wrote down, and amber is the fault tone. Everything else is neutral,
/// including a playback, which is news and not a fault.
(IconData, StatusTone) _presentation(JellyfinActivityEntry entry) {
  if (entry.isError) {
    return (Symbols.error_rounded, StatusTone.warning);
  }
  if (entry.isWarning) {
    return (Symbols.warning_amber_rounded, StatusTone.warning);
  }
  // Only the two types the captured answer carries get a glyph of their own;
  // another one keeps the log's own mark rather than a guess at its meaning.
  return switch (entry.type) {
    'VideoPlayback' => (Symbols.play_circle_rounded, StatusTone.neutral),
    'ItemAdded' => (Symbols.add_circle_rounded, StatusTone.neutral),
    _ => (Symbols.article_rounded, StatusTone.neutral),
  };
}
