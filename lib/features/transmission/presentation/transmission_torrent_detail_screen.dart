import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/domain/transmission_tone.dart';
import 'package:cupola/features/transmission/presentation/transmission_actions.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

/// One Transmission torrent, drawn like qBittorrent's torrent page: Info,
/// Files, Trackers and Actions.
///
/// The Files and Trackers tabs read one torrent at a time
/// ([transmissionTorrentFilesProvider], [transmissionTorrentTrackersProvider]),
/// fields confirmed against Transmission 4.1.3 captures in
/// `test/fixtures/transmission/`. The summary itself still comes from the
/// queue's own list ([transmissionTorrentProvider]), so the list poll never
/// pays for either tab.
///
/// The page resolves from the hash in the path alone (a deep link).
class TransmissionTorrentDetailScreen extends ConsumerStatefulWidget {
  const TransmissionTorrentDetailScreen({super.key, required this.id});

  /// `hashString`, or the session id for a torrent that has none yet
  /// (`TransmissionTorrent.rpcId`).
  final String id;

  @override
  ConsumerState<TransmissionTorrentDetailScreen> createState() =>
      _TransmissionTorrentDetailScreenState();
}

class _TransmissionTorrentDetailScreenState
    extends ConsumerState<TransmissionTorrentDetailScreen>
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
        .isServiceConfigured(ServiceKey.transmission)) {
      return Scaffold(
        body: SafeArea(
          child: NotConfiguredPlaceholder.forService(ServiceKey.transmission),
        ),
      );
    }

    // Only while this page is the page on screen: the queue's own poll is gated
    // off under it, so this is the read that keeps the figures moving.
    ref.watchWhileLive(context, transmissionDetailPollingProvider(widget.id));
    final torrentAsync = ref.watch(transmissionTorrentProvider(widget.id));

    final torrent = torrentAsync.value;
    if (torrent != null) return _buildContent(torrent);

    // Loading, failed or gone: the page keeps its frame and its way back.
    return Scaffold(
      appBar: const GlassAppBar.inPage(pageTitle: 'Torrent'),
      body: TitledBody(
        title: 'Torrent',
        child: AsyncValueWidget<TransmissionTorrent?>(
          value: torrentAsync,
          serviceName: 'Transmission',
          silentService: ServiceKey.transmission,
          onRetry: () => ref.invalidate(transmissionTorrentsProvider),
          data: (_) => const AppEmptyState.compact(
            icon: Icons.search_off_rounded,
            title: 'This torrent is not in Transmission',
            message: 'It may have been removed there.',
          ),
        ),
      ),
    );
  }

  Widget _buildContent(TransmissionTorrent torrent) {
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
                  RouteUtils.popOrGo(context, ServiceRoutes.transmissionQueue),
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
                const SizedBox(width: 6),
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
            _FilesTab(rpcId: torrent.rpcId),
            _TrackersTab(rpcId: torrent.rpcId),
            _ActionsTab(torrent: torrent),
          ],
        ),
      ),
    );
  }
}

/// Epoch seconds on the daemon, or an em dash when the thing never happened:
/// Transmission writes `0` for "never", not null.
String transmissionEpochLabel(int seconds) {
  if (seconds <= 0) return '—';
  return formatDateTimeStamp(
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
  );
}

class _InfoTab extends StatelessWidget {
  const _InfoTab({required this.torrent});

  final TransmissionTorrent torrent;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        const _SectionLabel('Transfer'),
        _InfoRow(label: 'Name', value: torrent.name),
        _InfoRow(label: 'Size', value: torrent.sizeLabel),
        _InfoRow(label: 'Progress', value: torrent.progressPercentLabel),
        _InfoRow(
          label: 'State',
          value: torrent.warning ?? torrent.status.label,
        ),
        _InfoRow(label: 'Download speed', value: torrent.downloadSpeedLabel),
        _InfoRow(label: 'Upload speed', value: torrent.uploadSpeedLabel),
        _InfoRow(label: 'ETA', value: torrent.etaLabel),
        _InfoRow(label: 'Downloaded', value: torrent.downloadedLabel),
        _InfoRow(label: 'Uploaded', value: torrent.uploadedLabel),
        _InfoRow(label: 'Share ratio', value: torrent.ratioLabel),
        const SizedBox(height: AppSpacing.lg),
        const _SectionLabel('Peers'),
        // `Connected` alone is the lexicon's state word: this row counts the
        // peers attached, so it says so.
        _InfoRow(label: 'Peers', value: '${torrent.peersConnected}'),
        _InfoRow(
          label: 'Downloading from',
          value: '${torrent.peersSendingToUs}',
        ),
        _InfoRow(label: 'Uploading to', value: '${torrent.peersGettingFromUs}'),
        const SizedBox(height: AppSpacing.lg),
        const _SectionLabel('Limits'),
        _InfoRow(label: 'Download limit', value: torrent.downloadLimitLabel),
        _InfoRow(label: 'Upload limit', value: torrent.uploadLimitLabel),
        const SizedBox(height: AppSpacing.lg),
        const _SectionLabel('Location'),
        _InfoRow(label: 'Download folder', value: torrent.downloadDir),
        _InfoRow(
          label: 'Labels',
          value: torrent.labels.isEmpty ? '' : torrent.labels.join(', '),
        ),
        const SizedBox(height: AppSpacing.lg),
        const _SectionLabel('Dates'),
        _InfoRow(
          label: 'Added on',
          value: transmissionEpochLabel(torrent.addedDate),
        ),
        _InfoRow(
          label: 'Started on',
          value: transmissionEpochLabel(torrent.startDate),
        ),
        _InfoRow(
          label: 'Last activity',
          value: transmissionEpochLabel(torrent.activityDate),
        ),
        _InfoRow(
          label: 'Completed on',
          value: transmissionEpochLabel(torrent.doneDate),
        ),
      ],
    );
  }
}

/// The torrent's files, drawn like qBittorrent's: one dense row a file, its
/// progress as a thin bar at the leading edge, its size and progress at the
/// trailing edge, and a tap that opens the file's own choices.
class _FilesTab extends ConsumerWidget {
  const _FilesTab({required this.rpcId});

  final String rpcId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filesAsync = ref.watch(transmissionTorrentFilesProvider(rpcId));

    return AsyncValueWidget<List<TransmissionTorrentFile>>.section(
      value: filesAsync,
      service: ServiceKey.transmission,
      consequence: 'the files are not shown',
      instanceId: ref
          .watch(activeInstanceProvider(ServiceKey.transmission))
          ?.id,
      onRetry: () => ref.invalidate(transmissionTorrentFilesProvider(rpcId)),
      data: (files) {
        if (files.isEmpty) {
          return const Center(child: Text('No files'));
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          itemCount: files.length,
          itemBuilder: (context, index) =>
              _FileRow(file: files[index], rpcId: rpcId),
        );
      },
    );
  }
}

class _FileRow extends ConsumerWidget {
  const _FileRow({required this.file, required this.rpcId});

  final TransmissionTorrentFile file;
  final String rpcId;

  static const _priorityLabels = <int, String>{
    1: 'High',
    0: 'Normal',
    -1: 'Low',
  };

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
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(2),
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
        file.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      subtitle: Text(
        file.subtitleLabel,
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

  /// The file's two choices in one sheet, qBittorrent's priority picker's
  /// shape: the wanted rows first, then the three priorities, the current
  /// entry checked. Picking one closes the sheet and writes that one choice.
  ///
  /// The write goes through `runTransmissionAction`, so a failure whose
  /// outcome is unknown (`writeMayHaveLanded`: a timeout after it was sent,
  /// a 5xx) is read back by invalidating the files provider and is not
  /// offered again as made: the shared runner suppresses its Retry for
  /// exactly that case.
  Future<void> _showFileMenu(BuildContext context, WidgetRef ref) async {
    final picked = await AppBottomSheet.show<({bool? wanted, int? priority})>(
      context: context,
      title: 'File',
      icon: Icons.insert_drive_file_outlined,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            dense: true,
            title: const Text('Wanted'),
            trailing: file.wanted
                ? Icon(
                    Icons.check_rounded,
                    color: Theme.of(ctx).colorScheme.onSurface,
                    size: DesignTokens.sizeIcon,
                  )
                : null,
            onTap: () => Navigator.of(ctx).pop((wanted: true, priority: null)),
          ),
          ListTile(
            dense: true,
            title: const Text('Not wanted'),
            trailing: !file.wanted
                ? Icon(
                    Icons.check_rounded,
                    color: Theme.of(ctx).colorScheme.onSurface,
                    size: DesignTokens.sizeIcon,
                  )
                : null,
            onTap: () => Navigator.of(ctx).pop((wanted: false, priority: null)),
          ),
          const Divider(),
          for (final entry in _priorityLabels.entries)
            ListTile(
              dense: true,
              title: Text(entry.value),
              trailing: file.priority == entry.key
                  ? Icon(
                      Icons.check_rounded,
                      color: Theme.of(ctx).colorScheme.onSurface,
                      size: DesignTokens.sizeIcon,
                    )
                  : null,
              onTap: () =>
                  Navigator.of(ctx).pop((wanted: null, priority: entry.key)),
            ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;

    if (picked.wanted != null && picked.wanted != file.wanted) {
      final wanted = picked.wanted!;
      await runTransmissionAction(
        context,
        ref,
        action: (c) =>
            c.setTorrentFilesWanted(rpcId, [file.index], wanted: wanted),
        successMessage: wanted
            ? 'This file will download'
            : 'This file will not download',
        failureMessage: 'Could not set the download choice for this file',
        invalidate: [transmissionTorrentFilesProvider(rpcId)],
      );
      return;
    }

    if (picked.priority != null && picked.priority != file.priority) {
      final priority = picked.priority!;
      await runTransmissionAction(
        context,
        ref,
        action: (c) => c.setTorrentFilePriority(rpcId, [
          file.index,
        ], _priorityOf(priority)),
        successMessage: 'File priority set to ${_priorityLabels[priority]}',
        failureMessage: 'Could not set the priority of this file',
        invalidate: [transmissionTorrentFilesProvider(rpcId)],
      );
    }
  }

  TransmissionFilePriority _priorityOf(int code) =>
      TransmissionFilePriority.tryFromCode(code) ??
      TransmissionFilePriority.normal;
}

/// The torrent's trackers, read only: qBittorrent's row shape (dot, status
/// words, trailing counts) with Transmission's own figures under it. No
/// add, edit or remove control: nothing offline confirms those calls.
class _TrackersTab extends ConsumerWidget {
  const _TrackersTab({required this.rpcId});

  final String rpcId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trackersAsync = ref.watch(transmissionTorrentTrackersProvider(rpcId));

    return AsyncValueWidget<List<TransmissionTrackerStat>>.section(
      value: trackersAsync,
      service: ServiceKey.transmission,
      consequence: 'the trackers are not shown',
      instanceId: ref
          .watch(activeInstanceProvider(ServiceKey.transmission))
          ?.id,
      onRetry: () => ref.invalidate(transmissionTorrentTrackersProvider(rpcId)),
      data: (trackers) {
        if (trackers.isEmpty) {
          return const Center(child: Text('No trackers'));
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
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

  final TransmissionTrackerStat tracker;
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
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                tracker.announceLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall!.tabular,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          [
            tracker.announceStatusLabel,
            'Tier ${tracker.tier}',
            if (tracker.isBackup) 'Backup tracker',
          ].join(dotSeparator),
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: AppSpacing.xs),
        _InfoRow(label: 'Host', value: tracker.hostLabel),
        _InfoRow(label: 'Last announce', value: tracker.lastAnnounceLabel),
        if (tracker.lastAnnounceResult.isNotEmpty)
          _InfoRow(label: 'Announce result', value: tracker.lastAnnounceResult),
        _InfoRow(label: 'Next announce', value: tracker.nextAnnounceLabel),
        _InfoRow(
          label: 'Peers from last announce',
          value: tracker.lastAnnouncePeerCountLabel,
        ),
        _InfoRow(label: 'Seeders', value: tracker.seederCountLabel),
        _InfoRow(label: 'Leechers', value: tracker.leecherCountLabel),
        _InfoRow(label: 'Downloads', value: tracker.downloadCountLabel),
        _InfoRow(label: 'Last scrape', value: tracker.lastScrapeLabel),
        _InfoRow(label: 'Next scrape', value: tracker.nextScrapeLabel),
        if (tracker.scrape.isNotEmpty)
          _InfoRow(label: 'Scrape', value: tracker.scrape),
        if (!last) const Divider(height: AppSpacing.lg),
      ],
    );
  }
}

class _TrackerStatusDot extends StatelessWidget {
  const _TrackerStatusDot({required this.tracker});

  final TransmissionTrackerStat tracker;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Through the tone rule, never the raw palette, as qBittorrent states on
    // its own trackers tab: the walk resolves the tone against the surface
    // the dot lands on.
    final color = statusToneColor(
      colorScheme,
      transmissionTrackerTone(tracker),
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

  final TransmissionTorrent torrent;

  bool get _stopped => torrent.status == TransmissionStatus.stopped;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ids = [torrent.rpcId];
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      children: [
        FilledButton.icon(
          onPressed: () => runTransmissionAction(
            context,
            ref,
            action: (c) => _stopped ? c.start(ids) : c.stop(ids),
            successMessage: _stopped ? 'Started' : 'Stopped',
            failureMessage: _stopped
                ? 'Could not start the torrent'
                : 'Could not stop the torrent',
            invalidate: transmissionReadAfterWrite,
          ),
          icon: Icon(
            _stopped ? Icons.play_arrow_rounded : Icons.pause_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: Text(_stopped ? 'Start' : 'Stop'),
        ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton.icon(
          onPressed: () => _confirmRemove(context, ref),
          icon: const Icon(
            Icons.delete_outline_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: const Text('Remove torrent'),
        ),
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: torrent.hashString));
            SnackBarHelper.info(context, 'Copied');
          },
          icon: const Icon(Icons.copy_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Copy hash'),
        ),
        const SizedBox(height: AppSpacing.xl),
        const _SectionLabel('Maintenance'),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => runTransmissionAction(
            context,
            ref,
            action: (c) => c.verify(ids),
            // Deliberately not "Verified": `torrent-verify` returns as soon as
            // the daemon accepts the job, while the re-check itself runs for
            // minutes or hours.
            successMessage: 'Verifying, this runs in the background',
            failureMessage: 'Could not start verification',
            invalidate: transmissionReadAfterWrite,
          ),
          icon: const Icon(Icons.refresh_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Verify local data'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => runTransmissionAction(
            context,
            ref,
            action: (c) => c.reannounce(ids),
            successMessage: 'Asked the trackers for more peers',
            failureMessage: 'Could not look for peers again',
            invalidate: transmissionReadAfterWrite,
          ),
          icon: const Icon(Icons.campaign_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Look for peers again'),
        ),
        const SizedBox(height: AppSpacing.xl),
        const _SectionLabel('Queue'),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => runTransmissionAction(
            context,
            ref,
            action: (c) => c.queueMove(ids, TransmissionQueueMove.top),
            successMessage: 'Moved to the top of the queue',
            failureMessage: 'Could not move the torrent',
            invalidate: transmissionReadAfterWrite,
          ),
          icon: const Icon(
            Icons.vertical_align_top_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: const Text('Move to top'),
        ),
        const SizedBox(height: AppSpacing.xl),
        const _SectionLabel('Speed limits (this torrent)'),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => _setLimit(context, ref, isDownload: true),
          icon: const Icon(Icons.south_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Download limit'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: () => _setLimit(context, ref, isDownload: false),
          icon: const Icon(Icons.north_rounded, size: DesignTokens.sizeIcon),
          label: const Text('Upload limit'),
        ),
      ],
    );
  }

  /// Asks for this torrent's own limit and writes it, in the API's KB/s. The
  /// field starts from the limit in force; a limit the daemon keeps while its
  /// flag is off starts empty, because zero is how *no limit* is written.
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
    final ids = [torrent.rpcId];
    await runTransmissionAction(
      context,
      ref,
      action: (c) => isDownload
          ? c.setSpeedLimits(ids, downloadKbPerSec: kb)
          : c.setSpeedLimits(ids, uploadKbPerSec: kb),
      successMessage: isDownload
          ? 'Download limit set to $label'
          : 'Upload limit set to $label',
      failureMessage: isDownload
          ? 'Could not set the download limit'
          : 'Could not set the upload limit',
      invalidate: transmissionReadAfterWrite,
    );
  }

  /// Removing asks about the files as a separate, off-by-default choice: the
  /// same dialog the queue's row menu opens.
  Future<void> _confirmRemove(BuildContext context, WidgetRef ref) async {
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
    final ok = await runTransmissionAction(
      context,
      ref,
      action: (c) =>
          c.removeTorrents([torrent.rpcId], deleteLocalData: deleteData),
      successMessage: deleteData ? 'Removed and files deleted' : 'Removed',
      failureMessage: 'Could not remove the torrent',
      invalidate: transmissionReadAfterWrite,
    );
    if (ok && context.mounted) context.pop();
  }
}
