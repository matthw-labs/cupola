import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/deluge/domain/deluge_queue_order.dart';
import 'package:cupola/features/services/presentation/services_history.dart'
    show stallClockProvider;
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/domain/deluge_tone.dart';
import 'package:cupola/features/deluge/presentation/deluge_actions.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/core/app_radius.dart';

/// One Deluge torrent, drawn like the other torrent clients' page: Info, Files,
/// Trackers and Actions.
///
/// The Files and Trackers tabs read one torrent at a time
/// ([delugeTorrentFilesProvider], [delugeTorrentTrackersProvider]). The summary
/// itself comes from the queue's own list ([delugeTorrentProvider]), so the
/// list poll never pays for either tab.
///
/// The page resolves from the hash in the path alone (a deep link).
class DelugeTorrentDetailScreen extends ConsumerStatefulWidget {
  const DelugeTorrentDetailScreen({super.key, required this.hash});

  final String hash;

  @override
  ConsumerState<DelugeTorrentDetailScreen> createState() =>
      _DelugeTorrentDetailScreenState();
}

class _DelugeTorrentDetailScreenState
    extends ConsumerState<DelugeTorrentDetailScreen>
    with TickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The not-configured gate, before anything is watched: a deep link lands
    // straight on this page, and a provider that throws is a provider Riverpod
    // retries on a backoff for a condition no amount of waiting changes.
    if (!ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.deluge)) {
      return Scaffold(
        body: SafeArea(
          child: NotConfiguredPlaceholder.forService(ServiceKey.deluge),
        ),
      );
    }

    final torrentAsync = ref.watch(delugeTorrentProvider(widget.hash));
    final torrent = torrentAsync.value;
    // Only while this page is the page on screen: the queue's own poll is gated
    // off under it, so this is the read that keeps the figures moving. Keyed by
    // the resolved torrent's own hash, not the route's: a hand-copied upper-case
    // one matches case-insensitively above, but Riverpod family keys compare
    // exactly, so polling by `widget.hash` would refresh a family nobody watches
    // and leave Files and Trackers frozen at their first answer.
    ref.watchWhileLive(
      context,
      delugeDetailPollingProvider(torrent?.hash ?? widget.hash),
    );
    if (torrent != null) return _buildContent(torrent);

    // Loading, failed or gone: the page keeps its frame and its way back.
    return Scaffold(
      appBar: const GlassAppBar.inPage(pageTitle: 'Torrent'),
      body: TitledBody(
        title: 'Torrent',
        child: AsyncValueWidget<DelugeTorrent?>(
          value: torrentAsync,
          serviceName: 'Deluge',
          silentService: ServiceKey.deluge,
          onRetry: () => ref.invalidate(delugeSnapshotProvider),
          data: (_) => const AppEmptyState.compact(
            icon: Symbols.search_off_rounded,
            title: 'This torrent is not in Deluge',
            message: 'It may have been removed there.',
          ),
        ),
      ),
    );
  }

  Widget _buildContent(DelugeTorrent torrent) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverAppBar(
            floating: true,
            pinned: true,
            leading: CupolaBackButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () =>
                  RouteUtils.popOrGo(context, ServiceRoutes.delugeQueue),
            ),
            title: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpacing.s),
                Expanded(
                  child: Text(
                    torrent.name,
                    style: Theme.of(context).appBarTheme.titleTextStyle,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            bottom: TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: 'Info'),
                Tab(text: 'Files'),
                Tab(text: 'Trackers'),
                Tab(text: 'Actions'),
              ],
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _InfoTab(torrent: torrent),
            _FilesTab(hash: torrent.hash),
            _TrackersTab(hash: torrent.hash),
            _ActionsTab(torrent: torrent),
          ],
        ),
      ),
    );
  }
}

/// Epoch seconds on the daemon, or an em dash when the thing never happened,
/// which Deluge writes as `0`.
String delugeEpochLabel(int seconds) {
  if (seconds <= 0) return '—';
  return formatDateTimeStamp(
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
  );
}

class _InfoTab extends ConsumerWidget {
  const _InfoTab({required this.torrent});

  final DelugeTorrent torrent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      children: [
        const _SectionLabel('Transfer'),
        _InfoRow(label: 'Name', value: torrent.name),
        _InfoRow(label: 'Size', value: torrent.sizeLabel),
        _InfoRow(label: 'Progress', value: torrent.progressPercentLabel),
        _InfoRow(
          label: 'State',
          value:
              delugeTrouble(torrent, ref.watch(stallClockProvider)()) ??
              torrent.stateLabel,
        ),
        _InfoRow(label: 'Download speed', value: torrent.downloadSpeedLabel),
        _InfoRow(label: 'Upload speed', value: torrent.uploadSpeedLabel),
        _InfoRow(label: 'ETA', value: torrent.etaLabel),
        _InfoRow(label: 'Downloaded', value: torrent.downloadedLabel),
        _InfoRow(label: 'Uploaded', value: torrent.uploadedLabel),
        _InfoRow(label: 'Share ratio', value: torrent.ratioLabel),
        const SizedBox(height: AppSpacing.gutter),
        const _SectionLabel('Peers'),
        // Connected now, and how many the tracker says there are.
        _InfoRow(label: 'Seeds', value: torrent.seedsLabel),
        _InfoRow(label: 'Peers', value: torrent.peersLabel),
        _InfoRow(label: 'Tracker', value: torrent.trackerHost),
        _InfoRow(label: 'Tracker status', value: torrent.trackerStatus),
        const SizedBox(height: AppSpacing.gutter),
        const _SectionLabel('Limits'),
        _InfoRow(label: 'Download limit', value: torrent.downloadLimitLabel),
        _InfoRow(label: 'Upload limit', value: torrent.uploadLimitLabel),
        const SizedBox(height: AppSpacing.gutter),
        const _SectionLabel('Location'),
        _InfoRow(label: 'Download folder', value: torrent.downloadLocation),
        _InfoRow(label: 'Label', value: torrent.label),
        const SizedBox(height: AppSpacing.gutter),
        const _SectionLabel('Dates'),
        _InfoRow(label: 'Added on', value: delugeEpochLabel(torrent.addedDate)),
        _InfoRow(
          label: 'Last activity',
          value: delugeEpochLabel(torrent.lastTransferDate),
        ),
        _InfoRow(
          label: 'Completed on',
          value: delugeEpochLabel(torrent.doneDate),
        ),
      ],
    );
  }
}

/// The torrent's files, drawn like qBittorrent's: one dense row a file, its
/// progress as a thin bar at the leading edge, its size and progress at the
/// trailing edge, and a tap that opens the file's own choices.
class _FilesTab extends ConsumerWidget {
  const _FilesTab({required this.hash});

  final String hash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filesAsync = ref.watch(delugeTorrentFilesProvider(hash));

    return AsyncValueWidget<List<DelugeTorrentFile>>.section(
      value: filesAsync,
      service: ServiceKey.deluge,
      consequence: 'the files are not shown',
      instanceId: ref.watch(activeInstanceProvider(ServiceKey.deluge))?.id,
      onRetry: () => ref.invalidate(delugeTorrentFilesProvider(hash)),
      data: (files) {
        if (files.isEmpty) {
          return const Center(child: Text('No files yet'));
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
          itemCount: files.length,
          itemBuilder: (context, index) =>
              _FileRow(file: files[index], hash: hash),
        );
      },
    );
  }
}

class _FileRow extends ConsumerWidget {
  const _FileRow({required this.file, required this.hash});

  final DelugeTorrentFile file;
  final String hash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    // No capability gate on this control, exactly as qBittorrent's file rows
    // carry none: neither client probes a scoped credential, so the tap is
    // drawn live and a refusal, if one ever comes, is the daemon's answer to
    // the write itself.
    return ListTile(
      dense: true,
      onTap: () => _showFileMenu(context, ref),
      leading: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: SizedBox(
          // The progress bar's own geometry, not a layout gap: these stay
          // literals rather than borrowing the AppSpacing vocabulary, as
          // qBittorrent's file row states.
          width: 4,
          height: 32,
          child: LinearProgressIndicator(
            value: file.progress,
            backgroundColor: colorScheme.outline,
          ),
        ),
      ),
      title: Text(
        file.path,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      subtitle: Text(
        file.priority.label,
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
      trailing: Text(
        '${file.sizeFormatted}\u00A0· ${file.progressFormatted}',
        style: Theme.of(context).textTheme.labelSmall!.tabular.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// The file's four priorities in one sheet, the current one checked. *Do not
  /// download* is one of them, because in Deluge it is: there is no separate
  /// wanted flag. Picking one closes the sheet and writes it.
  ///
  /// The write goes through `runDelugeAction`, so a failure whose outcome is
  /// unknown (`writeMayHaveLanded`) is read back by invalidating the files
  /// provider and is not offered again as made.
  Future<void> _showFileMenu(BuildContext context, WidgetRef ref) async {
    final picked = await AppBottomSheet.show<DelugeFilePriority>(
      context: context,
      title: 'File',
      icon: Symbols.insert_drive_file_rounded,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final priority in DelugeFilePriority.values.reversed)
            ListTile(
              dense: true,
              title: Text(priority.label),
              trailing: file.priority == priority
                  ? Icon(
                      Symbols.check_rounded,
                      color: Theme.of(ctx).colorScheme.onSurface,
                      size: DesignTokens.sizeIcon,
                    )
                  : null,
              onTap: () => Navigator.of(ctx).pop(priority),
            ),
        ],
      ),
    );
    if (picked == null || picked == file.priority || !context.mounted) return;

    await runDelugeAction(
      context,
      ref,
      action: (client) => client.setFilePriority(hash, [file.index], picked),
      successMessage: switch (picked) {
        DelugeFilePriority.skip => 'This file will not download',
        _ => 'File priority set to ${picked.label}',
      },
      failureMessage: 'Could not set the priority of this file',
      invalidate: [delugeTorrentFilesProvider(hash), delugeSnapshotProvider],
    );
  }
}

/// The torrent's trackers, read only: the other torrent clients' row (dot,
/// status words, counts) with Deluge's own figures under it.
class _TrackersTab extends ConsumerWidget {
  const _TrackersTab({required this.hash});

  final String hash;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackersAsync = ref.watch(delugeTorrentTrackersProvider(hash));

    return AsyncValueWidget<List<DelugeTracker>>.section(
      value: trackersAsync,
      service: ServiceKey.deluge,
      consequence: 'the trackers are not shown',
      instanceId: ref.watch(activeInstanceProvider(ServiceKey.deluge))?.id,
      onRetry: () => ref.invalidate(delugeTorrentTrackersProvider(hash)),
      data: (trackers) {
        if (trackers.isEmpty) {
          return const Center(child: Text('No trackers'));
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.gutter,
            vertical: AppSpacing.m,
          ),
          itemCount: trackers.length,
          itemBuilder: (context, index) => _TrackerRow(
            tracker: trackers[index],
            last: index == trackers.length - 1,
          ),
        );
      },
    );
  }
}

class _TrackerRow extends StatelessWidget {
  const _TrackerRow({required this.tracker, required this.last});

  final DelugeTracker tracker;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _TrackerStatusDot(tracker: tracker),
            const SizedBox(width: AppSpacing.s),
            Expanded(
              child: Text(
                tracker.url,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall!.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          [tracker.statusLabel, 'Tier ${tracker.tier}'].join(dotSeparator),
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (tracker.message.isNotEmpty)
          _InfoRow(label: 'Message', value: tracker.message),
        if (tracker.failed)
          _InfoRow(label: 'Failed in a row', value: '${tracker.fails}'),
        _InfoRow(label: 'Next announce', value: tracker.nextAnnounceLabel),
        _InfoRow(
          label: 'Seeders',
          value: DelugeTracker.countLabel(tracker.seeders),
        ),
        _InfoRow(
          label: 'Leechers',
          value: DelugeTracker.countLabel(tracker.leechers),
        ),
        _InfoRow(
          label: 'Downloads',
          value: DelugeTracker.countLabel(tracker.downloads),
        ),
        if (!last) const Divider(height: AppSpacing.gutter),
      ],
    );
  }
}

class _TrackerStatusDot extends StatelessWidget {
  const _TrackerStatusDot({required this.tracker});

  final DelugeTracker tracker;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Through the tone rule, never the raw palette, as qBittorrent states on
    // its own trackers tab: the walk resolves the tone against the surface
    // the dot lands on.
    final color = statusToneColor(
      colorScheme,
      delugeTrackerTone(tracker),
      surface: colorScheme.surface,
    );

    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '—' : value,
              style: Theme.of(context).textTheme.bodySmall!.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Text(
      label,
      style: Theme.of(context).textTheme.labelSmall!
          .weight(FontWeight.w600)
          .copyWith(color: colorScheme.onSurfaceVariant),
    );
  }
}

/// The row menu's commands, one page's worth: the same calls, the same words.
class _ActionsTab extends ConsumerWidget {
  const _ActionsTab({required this.torrent});

  final DelugeTorrent torrent;

  bool get _stopped => torrent.canStart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hashes = [torrent.hash];
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      children: [
        FilledButton.icon(
          onPressed: () => runDelugeAction(
            context,
            ref,
            action: (c) => _stopped ? c.start(hashes) : c.stop(hashes),
            successMessage: _stopped ? 'Started' : 'Stopped',
            failureMessage: _stopped
                ? 'Could not start the torrent'
                : 'Could not stop the torrent',
            invalidate: delugeReadAfterWrite,
          ),
          icon: Icon(
            _stopped ? Symbols.play_arrow_rounded : Symbols.pause_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: Text(_stopped ? 'Start' : 'Stop'),
        ),
        const SizedBox(height: AppSpacing.m),
        FilledButton.icon(
          onPressed: () => _confirmRemove(context, ref),
          icon: const Icon(Symbols.delete_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Remove torrent'),
        ),
        const SizedBox(height: AppSpacing.gutter),
        OutlinedButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: torrent.hash));
            SnackBarHelper.info(context, 'Copied');
          },
          icon: const Icon(
            Symbols.content_copy_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: const Text('Copy hash'),
        ),
        const SizedBox(height: AppSpacing.x2l),
        const _SectionLabel('Maintenance'),
        const SizedBox(height: AppSpacing.m),
        OutlinedButton.icon(
          onPressed: () => runDelugeAction(
            context,
            ref,
            action: (c) => c.verify(hashes),
            // Deliberately not "Verified": `core.force_recheck` returns as soon
            // as the daemon accepts the job, while the check itself runs for
            // minutes or hours.
            successMessage: 'Verifying, this runs in the background',
            failureMessage: 'Could not start verification',
            invalidate: delugeReadAfterWrite,
          ),
          icon: const Icon(
            Symbols.refresh_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: const Text('Verify local data'),
        ),
        const SizedBox(height: AppSpacing.m),
        OutlinedButton.icon(
          onPressed: () => runDelugeAction(
            context,
            ref,
            action: (c) => c.reannounce(hashes),
            successMessage: 'Asked the trackers for more peers',
            failureMessage: 'Could not look for peers again',
            invalidate: delugeReadAfterWrite,
          ),
          icon: const Icon(
            Symbols.campaign_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: const Text('Look for peers again'),
        ),
        const SizedBox(height: AppSpacing.x2l),
        const _SectionLabel('Queue'),
        const SizedBox(height: AppSpacing.m),
        OutlinedButton.icon(
          onPressed: () => runDelugeAction(
            context,
            ref,
            action: (c) => c.queueMove(hashes, DelugeQueueMove.top),
            successMessage: 'Moved to the top of the queue',
            failureMessage: 'Could not move the torrent',
            invalidate: delugeReadAfterWrite,
          ),
          icon: const Icon(
            Symbols.vertical_align_top_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: const Text('Move to top'),
        ),
        const SizedBox(height: AppSpacing.x2l),
        const _SectionLabel('Speed limits (this torrent)'),
        const SizedBox(height: AppSpacing.m),
        OutlinedButton.icon(
          onPressed: () =>
              setDelugeTorrentLimit(context, ref, torrent, isDownload: true),
          icon: const Icon(Symbols.south_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Download limit'),
        ),
        const SizedBox(height: AppSpacing.m),
        OutlinedButton.icon(
          onPressed: () =>
              setDelugeTorrentLimit(context, ref, torrent, isDownload: false),
          icon: const Icon(Symbols.north_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Upload limit'),
        ),
      ],
    );
  }

  /// Removing asks about the files as a separate, off-by-default choice: the
  /// same dialog the queue's row menu opens.
  Future<void> _confirmRemove(BuildContext context, WidgetRef ref) async {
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
    final ok = await runDelugeAction(
      context,
      ref,
      action: (c) =>
          c.removeTorrents([torrent.hash], deleteLocalData: deleteData),
      successMessage: deleteData ? 'Removed and files deleted' : 'Removed',
      failureMessage: 'Could not remove the torrent',
      invalidate: delugeReadAfterWrite,
    );
    if (ok && context.mounted) context.pop();
  }
}
