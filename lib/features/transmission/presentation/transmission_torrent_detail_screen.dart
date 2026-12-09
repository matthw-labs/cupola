import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/presentation/transmission_actions.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';

/// One Transmission torrent, drawn like qBittorrent's torrent page.
///
/// **What is here is what this client already models.** Transmission's
/// `torrent-get` can carry `files`, `trackers` and `peers`, but this app has
/// never read any of the three and no capture in this repository holds them, so
/// there are no Files or Trackers tabs: a section built on a field name nobody
/// confirmed is a section that reads `—` for every user. What the list answer
/// does state is all here, under its own headings.
///
/// The page resolves from the hash in the path alone (a deep link), and its
/// torrent comes from the queue's own list ([transmissionTorrentProvider]):
/// this client makes no per-torrent read.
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
    _tabController = TabController(length: 2, vsync: this);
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
                Tab(text: 'Actions'),
              ],
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _InfoTab(torrent: torrent),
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
