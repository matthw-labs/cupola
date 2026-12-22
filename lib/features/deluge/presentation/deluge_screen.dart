import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/presentation/client_queue_frame.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:cupola/features/services/presentation/services_history.dart'
    show stallClockProvider;
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/domain/deluge_queue_order.dart';
import 'package:cupola/features/deluge/presentation/deluge_actions.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_selection_bar.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_torrent_tile.dart';

/// Deluge dashboard: the live queue, what is seeding, and the controls
/// that act on both.
class DelugeScreen extends ConsumerWidget {
  const DelugeScreen({super.key, this.showAppBar = true, this.topPadding = 0});

  final bool showAppBar;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    final isConfigured = settings.isServiceConfigured(ServiceKey.deluge);

    return AmbientScaffold(
      accent: ServiceKey.deluge.accent,
      appBar: showAppBar ? const GlassAppBar(title: Text('Deluge')) : null,
      body: SafeArea(
        bottom: false,
        child: isConfigured
            ? _DelugeDashboard(
                key: ValueKey(
                  ref.watch(activeInstanceProvider(ServiceKey.deluge))?.id,
                ),
                topPadding: topPadding,
              )
            : NotConfiguredPlaceholder.forService(ServiceKey.deluge),
      ),
    );
  }
}

void _invalidateAll(WidgetRef ref) {
  ref.invalidate(delugeSnapshotProvider);
  // The probe too, not only the wrapper around it: `serviceSummaryProvider`
  // delegates to a probe that stays cached, so a Retry that dropped only the
  // wrapper redrew the band from the answer it already had and never asked
  // the server again.
  invalidateServiceReadout(ref, ServiceKey.deluge);
}

class _DelugeDashboard extends ConsumerWidget {
  const _DelugeDashboard({super.key, required this.topPadding});
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const service = ServiceKey.deluge;
    ref.watchWhileLive(context, delugePollingProvider);
    // The read itself and not [delugeTorrentsProvider], which looks into it: to
    // a provider derived from it every poll is a reload, and the rows would
    // give way to a skeleton until each answer landed.
    final frame = watchClientQueueFrame(
      context,
      ref,
      service,
      ref.watch(delugeSnapshotProvider),
    );
    final (:failed, :silentFor, :staleAge, :sampleAge, list: read, :offline) =
        frame;
    if (offline) {
      return ServiceOfflineState.fromSummary(
        summary: failed!,
        since: silentFor,
        onRetry: () => _invalidateAll(ref),
      );
    }
    final delayed = failed != null || staleAge != null;
    final figures = ref.watch(serviceKpiProvider(service));
    final list = read.whenDataKept((snapshot) => snapshot.torrents);
    final torrents = list.whenOrNull(data: (all) => all);
    final now = ref.watch(stallClockProvider)();
    final summary = clientQueueSummary(
      delugeTorrentCountLabel(torrents?.length),
      figures,
      delayed: delayed,
    );
    DelugeQueueGroup groupOf(DelugeTorrent torrent) =>
        DelugeQueueGroup.of(torrent, now);
    final selected = ref.watch(
      selectedDelugeHashesProvider(
        ref.watch(activeInstanceProvider(service))?.id ?? '',
      ),
    );
    final browser = ClientQueueBrowser<DelugeTorrent>(
      service: service,
      value: list,
      topPadding: topPadding,
      noun: 'torrents',
      searchHint: 'Search torrents',
      summary: summary,
      countLabel: (count) => delugeTorrentCountLabel(count)!,
      band: clientQueueBand(
        service: service,
        failed: failed,
        silentFor: silentFor,
        staleAge: staleAge,
        figures: figures,
        onRefresh: () => _invalidateAll(ref),
      ),
      sections: [
        for (final group in DelugeQueueGroup.values)
          if (group != DelugeQueueGroup.other ||
              (torrents?.any((torrent) => groupOf(torrent) == group) ?? false))
            group.label,
      ],
      sectionOf: (torrent) => groupOf(torrent).label,
      matches: (torrent, query) => torrent.name.toLowerCase().contains(query),
      sorts: DelugeQueueSort.values,
      sortValue: (torrent, sort) => sort == DelugeQueueSort.name
          ? (torrent.name.isEmpty ? null : torrent.name)
          : sort.numberOf(torrent, stale: delayed),
      onRefresh: () async {
        _invalidateAll(ref);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      onRetry: () => ref.invalidate(delugeSnapshotProvider),
      emptyTitle: 'No torrents',
      rowBuilder: (context, torrent, section, sort) {
        final sortValue = sort.numberOf(torrent, stale: delayed);
        final extra = switch (sort) {
          DelugeQueueSort.size =>
            sortValue == null
                ? 'Size unavailable'
                : '${formatBytes(sortValue)} total',
          DelugeQueueSort.added =>
            sortValue == null
                ? 'Date added unavailable'
                : 'Added ${formatShortDay(DateTime.fromMillisecondsSinceEpoch(sortValue.toInt() * 1000))}',
          _ => null,
        };
        return DelugeTorrentTile.inGroup(
          key: ValueKey(torrent.hash),
          torrent: torrent,
          sampleAge: sampleAge,
          sortDetail: extra,
          trouble: delugeTrouble(torrent, now),
          showStatusMarker: torrent.stateLabel != section,
          selected: selected.contains(torrent.hash),
          // Not while a selection is being made: the bar acts on it then, and a
          // menu on one row would act on another set.
          actions: selected.isEmpty ? _TorrentMenu(torrent: torrent) : null,
          onTap: () {
            if (selected.isNotEmpty) {
              _toggleSelection(ref, torrent.hash);
            } else {
              context.push(ServiceRoutes.delugeTorrent(torrent.hash));
            }
          },
          onLongPress: () => _toggleSelection(ref, torrent.hash),
        );
      },
    );
    // The bar stands under the list, pinned: a selection made by scrolling is
    // still one tap from acting on it.
    return Column(
      children: [
        Expanded(child: browser),
        const DelugeSelectionBar(),
      ],
    );
  }

  /// Adds or removes one torrent from the selection, by its hash.
  void _toggleSelection(WidgetRef ref, String hash) {
    final notifier = ref.read(
      selectedDelugeHashesProvider(
        ref.read(activeInstanceProvider(ServiceKey.deluge))?.id ?? '',
      ).notifier,
    );
    final current = Set<String>.from(notifier.state);
    if (!current.remove(hash)) current.add(hash);
    notifier.state = current;
  }
}

/// The count a Queue section header states, or null while there is nothing to
/// count.
///
/// Null rather than `0 torrents` during a load or after a failure: a figure
/// whose source did not answer is not a zero, and the header goes without a
/// count until the daemon has said how many there are. Public so the rule is
/// testable without a widget tree.
String? delugeTorrentCountLabel(int? count) {
  if (count == null) return null;
  return count == 1 ? '1 torrent' : '$count torrents';
}

/// Per-torrent overflow menu.
class _TorrentMenu extends ConsumerWidget {
  const _TorrentMenu({required this.torrent});

  final DelugeTorrent torrent;

  bool get _stopped => torrent.canStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hashes = [torrent.hash];
    return PopupMenuButton<String>(
      icon: const Icon(Symbols.more_vert_rounded, size: DesignTokens.sizeIcon),
      tooltip: 'Actions for ${torrent.name}',
      onSelected: (value) {
        switch (value) {
          case 'start':
            runDelugeAction(
              context,
              ref,
              action: (c) => c.start(hashes),
              successMessage: 'Started',
              failureMessage: 'Could not start the torrent',
              invalidate: delugeReadAfterWrite,
            );
          case 'stop':
            runDelugeAction(
              context,
              ref,
              action: (c) => c.stop(hashes),
              successMessage: 'Stopped',
              failureMessage: 'Could not stop the torrent',
              invalidate: delugeReadAfterWrite,
            );
          case 'verify':
            runDelugeAction(
              context,
              ref,
              action: (c) => c.verify(hashes),
              // Deliberately not "Verified": `core.force_recheck` returns as
              // soon as the daemon accepts the job, while the check itself
              // runs for minutes or hours.
              successMessage: 'Verifying, this runs in the background',
              failureMessage: 'Could not start verification',
              invalidate: delugeReadAfterWrite,
            );
          case 'reannounce':
            runDelugeAction(
              context,
              ref,
              action: (c) => c.reannounce(hashes),
              successMessage: 'Asked the trackers for more peers',
              failureMessage: 'Could not look for peers again',
              invalidate: delugeReadAfterWrite,
            );
          case 'top':
            runDelugeAction(
              context,
              ref,
              action: (c) => c.queueMove(hashes, DelugeQueueMove.top),
              successMessage: 'Moved to the top of the queue',
              failureMessage: 'Could not move the torrent',
              invalidate: delugeReadAfterWrite,
            );
          case 'downloadLimit':
            setDelugeTorrentLimit(context, ref, torrent, isDownload: true);
          case 'uploadLimit':
            setDelugeTorrentLimit(context, ref, torrent, isDownload: false);
          case 'remove':
            _confirmRemove(context, ref, torrent);
        }
      },
      itemBuilder: (context) => [
        if (_stopped)
          const PopupMenuItem(value: 'start', child: Text('Start'))
        else
          const PopupMenuItem(value: 'stop', child: Text('Stop')),
        const PopupMenuItem(value: 'verify', child: Text('Verify local data')),
        const PopupMenuItem(
          value: 'reannounce',
          child: Text('Look for peers again'),
        ),
        const PopupMenuItem(value: 'top', child: Text('Move to top')),
        // The two limits live beside the commands rather than behind the
        // torrent's page: qBittorrent offers the same pair, and a cap on one
        // torrent is a thing to reach for while looking at the queue.
        const PopupMenuItem(
          value: 'downloadLimit',
          child: Text('Download limit'),
        ),
        const PopupMenuItem(value: 'uploadLimit', child: Text('Upload limit')),
        const PopupMenuItem(value: 'remove', child: Text('Remove…')),
      ],
    );
  }
}

/// Confirms a removal, with deleting the downloaded files as a separate,
/// off-by-default choice.
///
/// Two decisions, not one. Removing a torrent from the daemon is recoverable:
/// re-add it and it re-checks. Deleting its data is not: Deluge unlinks the
/// files and nothing goes to a trash. Folding them into a single "Delete"
/// button is how people lose a library, so the destructive half is a checkbox
/// the user has to reach for, and once they do, the button's own words change
/// to *Remove and delete files*. Nothing turns red: red means unreachable and
/// nothing else.
Future<void> _confirmRemove(
  BuildContext context,
  WidgetRef ref,
  DelugeTorrent torrent,
) async {
  final result = await showAppConfirmDialog(
    context: context,
    icon: Symbols.delete_rounded,
    title: 'Remove ${torrent.name}?',
    message:
        'It stops downloading and leaves the list. The files it has already '
        'written stay on disk unless you also tick the box below.',
    confirmLabel: 'Remove torrent',
    confirmLabelFor: (checked) =>
        checked('deleteData') ? 'Remove and delete files' : 'Remove torrent',
    options: const [
      AppConfirmOption(
        key: 'deleteData',
        label: 'Also delete the downloaded files',
        subtitle:
            'Removes the data from the Deluge host. This cannot be '
            'undone.',
      ),
    ],
  );

  if (!result.confirmed || !context.mounted) return;

  final deleteData = result.option('deleteData');
  await runDelugeAction(
    context,
    ref,
    action: (c) =>
        c.removeTorrents([torrent.hash], deleteLocalData: deleteData),
    successMessage: deleteData ? 'Removed and files deleted' : 'Removed',
    failureMessage: 'Could not remove the torrent',
    invalidate: delugeReadAfterWrite,
  );
}
