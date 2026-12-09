import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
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
import 'package:cupola/features/transmission/presentation/transmission_overview_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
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

final _invalidateAfterAction = <ProviderOrFamily>[
  transmissionTorrentsProvider,
  transmissionStatsProvider,
  transmissionSessionProvider,
];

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
    return ClientQueueBrowser<TransmissionTorrent>(
      service: service,
      value: list,
      topPadding: topPadding,
      noun: 'torrents',
      searchHint: 'Search torrents',
      summary: summary,
      countLabel: (count) => transmissionTorrentCountLabel(count)!,
      actions: const _TransmissionActionsBar(),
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
          actions: _TorrentMenu(torrent: torrent),
        );
      },
    );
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

/// Global controls: add a torrent, and the turtle toggle.
///
/// Turtle rather than a "pause all": Transmission has no global pause, and
/// faking one by stopping every torrent would be a lie with a bad recovery:
/// "resume all" could not know which ones the user had stopped deliberately.
/// The alternative speed limit is the real control the daemon offers for
/// "quieten down without losing my state", so that is what is here.
class _TransmissionActionsBar extends ConsumerWidget {
  const _TransmissionActionsBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final turtle =
        ref.watch(transmissionSessionProvider).asData?.value.altSpeedEnabled ??
        false;
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton(
          onPressed: () => _showAddTorrentDialog(context, ref),
          child: const Text('Add torrent'),
        ),
        PopupMenuButton<bool>(
          tooltip: 'Queue options',
          onSelected: (enabled) {
            HapticFeedback.selectionClick();
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.setAltSpeedEnabled(enabled),
              successMessage: enabled
                  ? 'Alternative speed limits on'
                  : 'Speed limits off',
              failureMessage: enabled
                  ? 'Could not turn speed limits on'
                  : 'Could not turn speed limits off',
              invalidate: _invalidateAfterAction,
            );
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: !turtle,
              child: Text(turtle ? 'Full speed' : 'Slow mode'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Prompts for a magnet link, a `.torrent` URL or a `.torrent` file on this
/// device, and hands it to the daemon.
Future<void> _showAddTorrentDialog(BuildContext context, WidgetRef ref) async {
  final request = await showDialog<_AddTorrentRequest>(
    context: context,
    builder: (context) => const _AddTorrentDialog(),
  );
  if (!context.mounted || request == null) return;
  if (request.file == null && request.link.isEmpty) return;

  // Not [runTransmissionAction]: its yes/no cannot say "already there" or
  // "may have been added", and this flow used to print "Torrent added" after
  // the failure toast whatever the daemon said.
  await runTransmissionAdd(
    context,
    ref,
    request.link,
    file: request.file,
    downloadDir: request.downloadDir,
    labels: request.labels,
    invalidate: _invalidateAfterAction,
  );
}

/// What the add dialog hands back once the user commits: a link or a file's
/// bytes, the download directory and the labels it should wear.
@immutable
class _AddTorrentRequest {
  const _AddTorrentRequest({
    required this.link,
    required this.file,
    required this.downloadDir,
    required this.labels,
  });

  final String link;
  final Uint8List? file;
  final String? downloadDir;
  final List<String> labels;
}

/// The labels an add carries: the ones picked from the queue's own, then any
/// typed in the field, trimmed, without blanks and without duplicates.
///
/// Public so the rule is testable without a widget tree. Order is kept: the
/// daemon stores labels in the order it is sent them, and the Labels tab lists
/// them in that order.
List<String> transmissionAddLabels({
  required Iterable<String> picked,
  required String typed,
}) {
  final labels = <String>[];
  void add(String raw) {
    final label = raw.trim();
    if (label.isEmpty || labels.contains(label)) return;
    labels.add(label);
  }

  for (final label in picked) {
    add(label);
  }
  for (final label in typed.split(',')) {
    add(label);
  }
  return List.unmodifiable(labels);
}

/// The link, folder and label fields of the add flow. Pops with the request on
/// Add, null on Cancel.
///
/// A widget of its own so the fields' controllers live exactly as long as the
/// dialog. The link field used to be disposed the moment `showDialog`
/// returned, which is when the route *starts* its exit animation, with the
/// field still on screen and still listening to it.
///
/// The save path starts at the daemon's own `download-dir` (read from the
/// session the page already holds) rather than empty: a field that starts empty
/// says "the default folder" only by accident, and the folder it names is the
/// one thing an added torrent cannot be asked about afterwards without opening
/// Transmission.
class _AddTorrentDialog extends ConsumerStatefulWidget {
  const _AddTorrentDialog();

  @override
  ConsumerState<_AddTorrentDialog> createState() => _AddTorrentDialogState();
}

class _AddTorrentDialogState extends ConsumerState<_AddTorrentDialog> {
  final _linkController = TextEditingController();
  final _newLabelController = TextEditingController();
  late final TextEditingController _pathController;
  final _pickedLabels = <String>{};

  @override
  void initState() {
    super.initState();
    // The daemon's own folder, read once: the field is the user's from here
    // on, and a session answer that landed while the dialog was open must not
    // overwrite what they typed.
    _pathController = TextEditingController(
      text:
          ref.read(transmissionSessionProvider).value?.downloadDir.trim() ?? '',
    );
  }

  @override
  void dispose() {
    _linkController.dispose();
    _newLabelController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  /// The labels the queue already uses, busiest first: the only registry this
  /// API has (a label exists exactly as long as a torrent carries it).
  List<String> get _knownLabels => [
    for (final tally in ref.watch(transmissionLabelsProvider).value ?? const [])
      tally.label,
  ];

  void _submit() {
    final downloadDir = _pathController.text.trim();
    Navigator.of(context).pop(
      _AddTorrentRequest(
        link: _linkController.text.trim(),
        file: null,
        downloadDir: downloadDir.isEmpty ? null : downloadDir,
        labels: transmissionAddLabels(
          picked: _pickedLabels,
          typed: _newLabelController.text,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final known = _knownLabels;
    return AlertDialog(
      title: const Text('Add torrent'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _linkController,
            autofocus: true,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Magnet link or .torrent URL',
              hintText: 'magnet:?xt=urn:btih:…',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _pathController,
            decoration: const InputDecoration(
              labelText: 'Save path (optional)',
              hintText: 'The daemon downloads into its own folder',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _newLabelController,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Labels (optional)',
              hintText: 'movies, italian',
            ),
          ),
          if (known.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: [
                for (final label in known)
                  FilterChip(
                    label: Text(label),
                    selected: _pickedLabels.contains(label),
                    onSelected: (selected) => setState(() {
                      if (selected) {
                        _pickedLabels.add(label);
                      } else {
                        _pickedLabels.remove(label);
                      }
                    }),
                  ),
              ],
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _chooseFile,
          child: const Text('Choose a .torrent file'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }

  Future<void> _chooseFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['torrent'],
    );
    if (file == null || !mounted) return;
    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } on Exception {
      return;
    }
    if (!mounted) return;
    final downloadDir = _pathController.text.trim();
    Navigator.of(context).pop(
      _AddTorrentRequest(
        link: '',
        file: bytes,
        downloadDir: downloadDir.isEmpty ? null : downloadDir,
        labels: transmissionAddLabels(
          picked: _pickedLabels,
          typed: _newLabelController.text,
        ),
      ),
    );
  }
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
              invalidate: _invalidateAfterAction,
            );
          case 'stop':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.stop(ids),
              successMessage: 'Stopped',
              failureMessage: 'Could not stop the torrent',
              invalidate: _invalidateAfterAction,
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
              invalidate: _invalidateAfterAction,
            );
          case 'reannounce':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.reannounce(ids),
              successMessage: 'Asked the trackers for more peers',
              failureMessage: 'Could not look for peers again',
              invalidate: _invalidateAfterAction,
            );
          case 'top':
            runTransmissionAction(
              context,
              ref,
              action: (c) => c.queueMove(ids, TransmissionQueueMove.top),
              successMessage: 'Moved to the top of the queue',
              failureMessage: 'Could not move the torrent',
              invalidate: _invalidateAfterAction,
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
      invalidate: _invalidateAfterAction,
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
    invalidate: _invalidateAfterAction,
  );
}
