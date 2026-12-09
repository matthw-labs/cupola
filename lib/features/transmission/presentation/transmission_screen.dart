import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/presentation/client_queue_frame.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:cupola/features/services/presentation/services_history.dart'
    show stallClockProvider;
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/domain/transmission_queue_order.dart';
import 'package:cupola/features/transmission/presentation/transmission_actions.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/widgets/transmission_selection_bar.dart';
import 'package:cupola/features/transmission/presentation/widgets/transmission_torrent_tile.dart';

/// Transmission dashboard: the live queue, what is seeding, and the controls
/// that act on both.
class TransmissionScreen extends ConsumerWidget {
  const TransmissionScreen({
    super.key,
    this.showAppBar = true,
    this.topPadding = 0,
  });

  final bool showAppBar;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    final isConfigured = settings.isServiceConfigured(ServiceKey.transmission);

    return AmbientScaffold(
      accent: ServiceKey.transmission.accent,
      appBar: showAppBar
          ? const GlassAppBar(title: Text('Transmission'))
          : null,
      body: SafeArea(
        bottom: false,
        child: isConfigured
            ? _TransmissionDashboard(
                key: ValueKey(
                  ref
                      .watch(activeInstanceProvider(ServiceKey.transmission))
                      ?.id,
                ),
                topPadding: topPadding,
              )
            : NotConfiguredPlaceholder.forService(ServiceKey.transmission),
      ),
    );
  }
}

void _invalidateAll(WidgetRef ref) {
  ref.invalidate(transmissionTorrentsProvider);
  ref.invalidate(transmissionStatsProvider);
  ref.invalidate(transmissionSessionProvider);
  // The probe too, not only the wrapper around it: `serviceSummaryProvider`
  // delegates to a probe that stays cached, so a Retry that dropped only the
  // wrapper redrew the band from the answer it already had and never asked
  // the server again.
  invalidateServiceReadout(ref, ServiceKey.transmission);
}

class _TransmissionDashboard extends ConsumerWidget {
  const _TransmissionDashboard({super.key, required this.topPadding});
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const service = ServiceKey.transmission;
    ref.watchWhileLive(context, transmissionPollingProvider);
    final frame = watchClientQueueFrame(
      context,
      ref,
      service,
      ref.watch(transmissionTorrentsProvider),
    );
    final (:failed, :silentFor, :staleAge, :sampleAge, :list, :offline) = frame;
    if (offline) {
      return ServiceOfflineState.fromSummary(
        summary: failed!,
        since: silentFor,
        onRetry: () => _invalidateAll(ref),
      );
    }
    final delayed = failed != null || staleAge != null;
    final figures = ref.watch(serviceKpiProvider(service));
    final torrents = list.whenOrNull(data: (all) => all);
    final now = ref.watch(stallClockProvider)();
    final summary = clientQueueSummary(
      transmissionTorrentCountLabel(torrents?.length),
      figures,
      delayed: delayed,
    );
    TransmissionQueueGroup groupOf(TransmissionTorrent torrent) =>
        TransmissionQueueGroup.of(torrent, now);
    final selected = ref.watch(selectedTransmissionIdsProvider);
    final browser = ClientQueueBrowser<TransmissionTorrent>(
      service: service,
      value: list,
      topPadding: topPadding,
      noun: 'torrents',
      searchHint: 'Search torrents',
      summary: summary,
      countLabel: (count) => transmissionTorrentCountLabel(count)!,
      band: clientQueueBand(
        service: service,
        failed: failed,
        silentFor: silentFor,
        staleAge: staleAge,
        figures: figures,
        onRefresh: () => _invalidateAll(ref),
      ),
      sections: [
        for (final group in TransmissionQueueGroup.values)
          if (group != TransmissionQueueGroup.other ||
              (torrents?.any((torrent) => groupOf(torrent) == group) ?? false))
            group.label,
      ],
      sectionOf: (torrent) => groupOf(torrent).label,
      matches: (torrent, query) => torrent.name.toLowerCase().contains(query),
      sorts: TransmissionQueueSort.values,
      sortValue: (torrent, sort) => sort == TransmissionQueueSort.name
          ? (torrent.name.isEmpty ? null : torrent.name)
          : sort.numberOf(torrent, stale: delayed),
      onRefresh: () async {
        _invalidateAll(ref);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      onRetry: () => ref.invalidate(transmissionTorrentsProvider),
      emptyTitle: 'No torrents',
      rowBuilder: (context, torrent, section, sort) {
        final sortValue = sort.numberOf(torrent, stale: delayed);
        final extra = switch (sort) {
          TransmissionQueueSort.size =>
            sortValue == null
                ? 'Size unavailable'
                : '${formatBytes(sortValue)} total',
          TransmissionQueueSort.added =>
            sortValue == null
                ? 'Date added unavailable'
                : 'Added ${formatShortDay(DateTime.fromMillisecondsSinceEpoch(sortValue.toInt() * 1000))}',
          _ => null,
        };
        return TransmissionTorrentTile.inGroup(
          key: ValueKey(torrent.id),
          torrent: torrent,
          sampleAge: sampleAge,
          sortDetail: extra,
          highlightWarning: section == TransmissionQueueGroup.attention.label,
          showStatusMarker: torrent.status.label != section,
          selected: selected.contains(torrent.rpcId),
          // Not while a selection is being made: the bar acts on it then, and a
          // menu on one row would act on another set.
          actions: selected.isEmpty ? _TorrentMenu(torrent: torrent) : null,
          onTap: () {
            if (selected.isNotEmpty) {
              _toggleSelection(ref, torrent.rpcId);
            } else {
              context.push(ServiceRoutes.transmissionTorrent(torrent.rpcId));
            }
          },
          onLongPress: () => _toggleSelection(ref, torrent.rpcId),
        );
      },
    );
    // The bar stands under the list, pinned: a selection made by scrolling is
    // still one tap from acting on it.
    return Column(
      children: [
        Expanded(child: browser),
        const TransmissionSelectionBar(),
      ],
    );
  }

  /// Adds or removes one torrent from the selection, by `rpcId`: the durable
  /// identifier, so a daemon restart between the tap and the write cannot make
  /// the action land on a different torrent.
  void _toggleSelection(WidgetRef ref, String id) {
    final notifier = ref.read(selectedTransmissionIdsProvider.notifier);
    final current = Set<String>.from(notifier.state);
    if (!current.remove(id)) current.add(id);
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
String? transmissionTorrentCountLabel(int? count) {
  if (count == null) return null;
  return count == 1 ? '1 torrent' : '$count torrents';
}

/// Per-torrent overflow menu.
class _TorrentMenu extends ConsumerWidget {
  const _TorrentMenu({required this.torrent});

  final TransmissionTorrent torrent;

  bool get _stopped => torrent.status == TransmissionStatus.stopped;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = [torrent.rpcId];
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, size: DesignTokens.sizeIcon),
      tooltip: 'Actions for ${torrent.name}',
      onSelected: (value) {
        switch (value) {
          case 'start':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.start(ids),
              successMessage: 'Started',
              failureMessage: 'Could not start the torrent',
              invalidate: transmissionReadAfterWrite,
            );
          case 'stop':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.stop(ids),
              successMessage: 'Stopped',
              failureMessage: 'Could not stop the torrent',
              invalidate: transmissionReadAfterWrite,
            );
          case 'verify':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.verify(ids),
              // Deliberately not "Verified": `torrent-verify` returns as soon
              // as the daemon accepts the job, while the re-check itself runs
              // for minutes or hours. Claiming completion here would be false.
              successMessage: 'Verifying, this runs in the background',
              failureMessage: 'Could not start verification',
              invalidate: transmissionReadAfterWrite,
            );
          case 'reannounce':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.reannounce(ids),
              successMessage: 'Asked the trackers for more peers',
              failureMessage: 'Could not look for peers again',
              invalidate: transmissionReadAfterWrite,
            );
          case 'top':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.queueMove(ids, TransmissionQueueMove.top),
              successMessage: 'Moved to the top of the queue',
              failureMessage: 'Could not move the torrent',
              invalidate: transmissionReadAfterWrite,
            );
          case 'downloadLimit':
            _setLimit(context, ref, isDownload: true);
          case 'uploadLimit':
            _setLimit(context, ref, isDownload: false);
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

  /// Asks for this torrent's own limit and writes it, in the API's KB/s.
  ///
  /// The field starts from the limit the daemon reported when there is one in
  /// force. Transmission keeps the number while the `*Limited` flag is off, so
  /// a limit that is switched off starts empty rather than at a figure that is
  /// not being applied. Zero is how *no limit* is written.
  Future<void> _setLimit(
    BuildContext context,
    WidgetRef ref, {
    required bool isDownload,
  }) async {
    final currentKb = isDownload ? torrent.downloadLimit : torrent.uploadLimit;
    final inForce = isDownload
        ? torrent.downloadLimited
        : torrent.uploadLimited;
    final result = await showSpeedLimitDialog(
      context,
      title: isDownload ? 'Download limit' : 'Upload limit',
      currentLimitBytes: inForce && currentKb > 0 ? currentKb * 1024 : 0,
    );
    if (result == null || !context.mounted) return;
    final bytes = result.bytesPerSecond;
    // Not a figure: nothing is written rather than clearing a live limit.
    if (bytes == null) return;
    final kb = (bytes / 1024).round();
    final label = kb == 0 ? 'cleared' : withUnit(kb, 'KB/s');
    await runTransmissionAction(
      context,
      ref,
      action: (c) => isDownload
          ? c.setSpeedLimits([torrent.rpcId], downloadKbPerSec: kb)
          : c.setSpeedLimits([torrent.rpcId], uploadKbPerSec: kb),
      successMessage: isDownload
          ? 'Download limit set to $label'
          : 'Upload limit set to $label',
      failureMessage: isDownload
          ? 'Could not set the download limit'
          : 'Could not set the upload limit',
      invalidate: transmissionReadAfterWrite,
    );
  }
}

/// Confirms a removal, with deleting the downloaded files as a separate,
/// off-by-default choice.
///
/// Two decisions, not one. Removing a torrent from the daemon is recoverable:
/// re-add it and it re-checks. Deleting its data is not: Transmission unlinks
/// the files and nothing goes to a trash. Folding them into a single "Delete"
/// button is how people lose a library, so the destructive half is a checkbox
/// the user has to reach for, and once they do, the button's own words change
/// to *Remove and delete files*. Nothing turns red: red means unreachable and
/// nothing else.
Future<void> _confirmRemove(
  BuildContext context,
  WidgetRef ref,
  TransmissionTorrent torrent,
) async {
  final result = await showAppConfirmDialog(
    context: context,
    icon: Icons.delete_outline_rounded,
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
            'Removes the data from the Transmission host. This cannot be '
            'undone.',
      ),
    ],
  );

  if (!result.confirmed || !context.mounted) return;

  final deleteData = result.option('deleteData');
  await runTransmissionAction(
    context,
    ref,
    action: (c) =>
        c.removeTorrents([torrent.rpcId], deleteLocalData: deleteData),
    successMessage: deleteData ? 'Removed and files deleted' : 'Removed',
    failureMessage: 'Could not remove the torrent',
    invalidate: transmissionReadAfterWrite,
  );
}
