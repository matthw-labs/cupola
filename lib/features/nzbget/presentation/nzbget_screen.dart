import 'package:cupola/features/services/domain/download_client_faults.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/nzbget/domain/models/nzbget_models.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_actions.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_overview_provider.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/services/presentation/client_queue_frame.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// NZBGet's Queue tab: every group in the download queue, with the controls
/// that act on it.
///
/// History is not drawn here, for the reason the SABnzbd Queue tab states: it
/// has its own tab and an Overview preview, and the ten-row block this page
/// used to end with was a third, shorter copy of it, capped without saying so.
class NzbgetScreen extends ConsumerWidget {
  const NzbgetScreen({super.key, this.showAppBar = true, this.topPadding = 0});

  final bool showAppBar;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    final isConfigured = settings.isServiceConfigured(ServiceKey.nzbget);

    return AmbientScaffold(
      accent: ServiceKey.nzbget.accent,
      appBar: showAppBar ? const GlassAppBar(title: Text('NZBGet')) : null,
      body: SafeArea(
        bottom: false,
        // The shared placeholder, not a private copy: see the note on the
        // SABnzbd dashboard, which had grown the same widget independently.
        child: isConfigured
            ? _NzbgetDashboard(topPadding: topPadding)
            : NotConfiguredPlaceholder.forService(ServiceKey.nzbget),
      ),
    );
  }
}

class _NzbgetDashboard extends ConsumerWidget {
  const _NzbgetDashboard({required this.topPadding});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Live while this page is the page on screen.
    ref.watchWhileLive(context, nzbgetPollingProvider);
    final watched = ref.watch(nzbgetQueueProvider);
    final frame = watchClientQueueFrame(
      context,
      ref,
      ServiceKey.nzbget,
      watched,
    );
    final (:failed, :silentFor, :staleAge, :sampleAge, :list, :offline) = frame;

    // With nothing to keep the failure is the page. Over a queue already read
    // it is a band, and the queue stays under it as it was last said.
    if (offline) {
      return ServiceOfflineState.fromSummary(
        summary: failed!,
        since: silentFor,
        onRetry: () => _invalidateAll(ref),
      );
    }
    final delayed = failed != null || staleAge != null;
    final figures = ref.watch(serviceKpiProvider(ServiceKey.nzbget));

    final groups = list.whenOrNull(data: (groups) => groups);
    final status = ref.watch(nzbgetStatusProvider).value;
    final diskStopped =
        status != null &&
        groups != null &&
        nzbgetQueueStoppedByDisk(status, groups);
    final paused = status?.paused ?? false;
    final selected = ref.watch(
      selectedNzbgetIdsProvider(
        ref.watch(activeInstanceProvider(ServiceKey.nzbget))?.id ?? '',
      ),
    );
    final positions = {
      for (final (index, group) in (groups ?? const <NzbgetGroup>[]).indexed)
        group: index,
    };
    final readings = {
      for (final group in positions.keys)
        group: nzbgetGroupInFlight(
          group,
          stoppedByDisk: diskStopped,
          pausedOnPurpose: paused && !diskStopped,
        ),
    };
    String sectionOf(NzbgetGroup group) {
      final reading = readings[group];
      if (reading?.fault != null) return 'Needs you';
      if (reading?.held ?? false) return 'Stopped';
      return switch (nzbgetGroupState(group.status)) {
        NzbgetGroupState.downloading ||
        NzbgetGroupState.fetching => 'Downloading',
        NzbgetGroupState.postProcessing => 'Processing',
        NzbgetGroupState.paused => 'Stopped',
        NzbgetGroupState.queued => 'Waiting',
        NzbgetGroupState.unknown => 'Other',
      };
    }

    final browser = ClientQueueBrowser<NzbgetGroup>(
      key: ValueKey(ref.watch(activeInstanceProvider(ServiceKey.nzbget))?.id),
      service: ServiceKey.nzbget,
      topPadding: topPadding,
      value: list,
      summary: clientQueueSummary(
        nzbgetQueueCountLabel(groups?.length),
        figures,
        delayed: delayed,
      ),
      countLabel: (count) => count == 1 ? '1 job' : '$count jobs',
      sections: [
        'Needs you',
        'Downloading',
        'Waiting',
        'Processing',
        'Stopped',
        if (positions.keys.any((row) => sectionOf(row) == 'Other')) 'Other',
      ],
      sectionOf: sectionOf,
      matches: (row, query) =>
          row.name.toLowerCase().contains(query) ||
          row.category.toLowerCase().contains(query),
      sorts: const [
        DownloadQueueSort.queue,
        DownloadQueueSort.name,
        DownloadQueueSort.progress,
        DownloadQueueSort.size,
      ],
      sortValue: (row, sort) => switch (sort) {
        DownloadQueueSort.queue => positions[row],
        DownloadQueueSort.name => row.name,
        DownloadQueueSort.progress => row.progress,
        DownloadQueueSort.size => row.fileSizeMb,
        _ => null,
      },
      rowBuilder: (context, row, section, sort) => _QueueTile(
        group: row,
        sampleAge: sampleAge,
        reason: readings[row]?.reason,
        showSize: sort == DownloadQueueSort.size,
        selected: selected.contains(row.nzbId),
        managingSelection: selected.isNotEmpty,
        onToggleSelection: () => _toggleSelection(ref, row.nzbId),
      ),
      actions: const _NzbgetActionsBar(),
      band: clientQueueBand(
        service: ServiceKey.nzbget,
        failed: failed,
        silentFor: silentFor,
        staleAge: staleAge,
        figures: figures,
        onRefresh: () => _invalidateAll(ref),
      ),
      onRefresh: () async {
        _invalidateAll(ref);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      onRetry: () => ref.invalidate(nzbgetQueueProvider),
      emptyTitle: 'Queue is empty',
    );

    // The selection bar is the qBittorrent one, in the same place: pinned
    // below the list, over the floating nav bar.
    return Column(
      children: [
        Expanded(child: browser),
        const _NzbgetSelectionBar(),
      ],
    );
  }
}

/// The count the Queue header states, or null while there is nothing to count.
///
/// Null rather than `0 jobs` during a load or after a failure: a figure whose
/// source did not answer is not a zero.
String? nzbgetQueueCountLabel(int? count) {
  if (count == null) return null;
  return count == 1 ? '1 job' : '$count jobs';
}

/// Providers refreshed after any NZBGet mutation.
final _nzbgetInvalidateAfterAction = <ProviderOrFamily>[
  nzbgetStatusProvider,
  nzbgetQueueProvider,
  nzbgetHistoryProvider,
];

/// Everything a queue-wide action or a pull re-reads: the queue, its history
/// and the service's readout. Adding an NZB is the band's action now, on every
/// tab, as qBittorrent's Add is.
void _invalidateAll(WidgetRef ref) {
  ref.invalidate(nzbgetStatusProvider);
  ref.invalidate(nzbgetQueueProvider);
  ref.invalidate(nzbgetHistoryProvider);
  // The probe too, not only the wrapper around it: `serviceSummaryProvider`
  // delegates to a probe that stays cached, so a Retry that dropped only the
  // wrapper redrew the band from the answer it already had and never asked
  // the server again.
  invalidateServiceReadout(ref, ServiceKey.nzbget);
}

class _NzbgetActionsBar extends ConsumerWidget {
  const _NzbgetActionsBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Null until the first status load lands. Defaulting that to `false` meant
    // an already-paused client rendered "Pause all" for the duration of the
    // first fetch, and a tap in that window sent `pausedownload()` to something
    // that was already paused. The toggle is inert until its state is known.
    final paused = ref.watch(nzbgetStatusProvider).value?.paused;
    return PopupMenuButton<bool>(
      icon: const Icon(Symbols.more_vert_rounded),
      tooltip: 'Queue options',
      enabled: paused != null,
      onSelected: (_) {
        if (paused == null) return;
        HapticFeedback.selectionClick();
        runNzbgetAction(
          context,
          ref,
          action: (c) => paused ? c.resumeDownload() : c.pauseDownload(),
          successMessage: paused ? 'Downloads resumed' : 'Downloads stopped',
          failureMessage: paused
              ? 'Could not resume downloads'
              : 'Could not stop downloads',
          invalidate: _nzbgetInvalidateAfterAction,
        );
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: true,
          child: Text(paused == true ? 'Resume all' : 'Stop all'),
        ),
      ],
    );
  }
}

/// The bar that stands up while jobs are selected.
///
/// The bar both torrent clients show ([QueueSelectionBar]), with the three
/// commands NZBGet has for a set of groups. Each is one `editqueue` call with
/// the whole list of ids, never a loop: the server either takes the set or
/// answers the one failure the toast names.
class _NzbgetSelectionBar extends ConsumerWidget {
  const _NzbgetSelectionBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      selectedNzbgetIdsProvider(
        ref.watch(activeInstanceProvider(ServiceKey.nzbget))?.id ?? '',
      ),
    );
    final ids = selected.toList()..sort();
    return QueueSelectionBar(
      count: ids.length,
      cancelKey: const ValueKey('nzbget-selection-cancel'),
      onCancel: () => clearNzbgetSelection(ref),
      actions: [
        QueueSelectionAction(
          buttonKey: const ValueKey('nzbget-selection-resume'),
          icon: Symbols.play_arrow_rounded,
          label: 'Resume',
          onPressed: () => runNzbgetAction(
            context,
            ref,
            action: (c) => c.resumeGroups(ids),
            successMessage: 'Jobs resumed',
            failureMessage: 'Could not resume the jobs',
            invalidate: _nzbgetInvalidateAfterAction,
          ),
        ),
        QueueSelectionAction(
          buttonKey: const ValueKey('nzbget-selection-stop'),
          // An action, not a fault: the same glyph and word the single-job
          // menu uses.
          icon: Symbols.pause_rounded,
          label: 'Stop',
          onPressed: () => runNzbgetAction(
            context,
            ref,
            action: (c) => c.pauseGroups(ids),
            successMessage: 'Jobs stopped',
            failureMessage: 'Could not stop the jobs',
            invalidate: _nzbgetInvalidateAfterAction,
          ),
        ),
        QueueSelectionAction(
          buttonKey: const ValueKey('nzbget-selection-remove'),
          // Neutral like its neighbours: the confirmation carries the weight,
          // in words. Red means unreachable and nothing else.
          icon: Symbols.delete_rounded,
          label: 'Remove jobs',
          semanticLabel: 'Remove selected jobs',
          filled: true,
          onPressed: () => _confirmRemove(context, ref, ids),
        ),
      ],
    );
  }

  /// Asks before the jobs leave the queue, in the same words a single job's
  /// confirmation uses. No files choice: see [_QueueTile._confirmDelete].
  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    List<int> ids,
  ) async {
    final count = ids.length;
    final result = await showAppConfirmDialog(
      context: context,
      icon: Symbols.delete_rounded,
      title: count > 1 ? 'Remove $count jobs?' : 'Remove this job?',
      message: count > 1
          ? 'They leave the NZBGet queue and stop downloading. NZBGet moves '
                'them to its history.'
          : 'It leaves the NZBGet queue and stops downloading. NZBGet moves it '
                'to its history.',
      confirmLabel: count > 1 ? 'Remove jobs' : 'Remove job',
    );
    if (!result.confirmed || !context.mounted) return;

    final ok = await runNzbgetAction(
      context,
      ref,
      action: (c) => c.deleteGroups(ids),
      successMessage: 'Removed',
      failureMessage: 'Could not remove the jobs',
      invalidate: _nzbgetInvalidateAfterAction,
    );
    if (ok) clearNzbgetSelection(ref);
  }
}

/// The selected ids, as the set the bar acts on.
void clearNzbgetSelection(WidgetRef ref) {
  ref
          .read(
            selectedNzbgetIdsProvider(
              ref.read(activeInstanceProvider(ServiceKey.nzbget))?.id ?? '',
            ).notifier,
          )
          .state =
      const {};
}

/// Adds or removes one job from the selection, as qBittorrent's rows do.
void _toggleSelection(WidgetRef ref, int nzbId) {
  final notifier = ref.read(
    selectedNzbgetIdsProvider(
      ref.read(activeInstanceProvider(ServiceKey.nzbget))?.id ?? '',
    ).notifier,
  );
  final current = Set<int>.from(notifier.state);
  if (current.contains(nzbId)) {
    current.remove(nzbId);
  } else {
    current.add(nzbId);
  }
  notifier.state = current;
}

class _QueueTile extends ConsumerWidget {
  const _QueueTile({
    required this.group,
    required this.sampleAge,
    required this.showSize,
    required this.selected,
    required this.managingSelection,
    required this.onToggleSelection,
    this.reason,
  });

  final NzbgetGroup group;

  /// How old the group's figures are, while the queue is shown under a fault
  /// band; null when they are current.
  final Duration? sampleAge;
  final String? reason;
  final bool showSize;

  /// Whether this row is in the selection.
  final bool selected;

  /// Whether a selection is being made at all. A row's own menu is hidden then,
  /// because the bar acts on the selection and a menu would act on one job.
  final bool managingSelection;

  final VoidCallback onToggleSelection;

  bool get _paused => group.status.toUpperCase().contains('PAUSED');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = group.fileSizeMb;
    return DownloadQueueTile.inGroup(
      statusLabel: reason,
      statusTone: reason == null ? StatusTone.neutral : StatusTone.warning,
      title: group.name,
      // The stage in the Overview's words (`Downloading`, `Stopped`,
      // `Par-check`), never NZBGet's raw `PAUSED` or `PP_QUEUED`.
      subtitleLead: <String>[
        capitalizeFirst(nzbgetGroupStageLabel(group.status)),
        if (showSize)
          size == null ? 'Size unavailable' : '${formatMegabytes(size)} total',
        if (group.category.isNotEmpty) group.category,
      ].join(dotSeparator),
      // "progress unknown" rather than "— left": the em dash alone reads as a
      // missing size, and what is actually missing is the whole measurement.
      // It is also the line that contradicts the `0%` below.
      subtitle: group.percentage == null
          ? 'progress unknown'
          : group.remainingLabel,
      // Null when NZBGet reported no size or no remaining size, so the bar is
      // simply not drawn. That is the fix: the old `0` default computed a
      // full bar for a job nobody measured.
      progress: group.progress,
      // Preserve the distinction between a real zero and a percentage NZBGet
      // could not compute. The shared plate renders the latter as an em dash.
      percentage: group.percentage,
      accent: ServiceKey.nzbget.accent,
      sampleAge: sampleAge,
      selected: selected,
      onTap: managingSelection ? onToggleSelection : null,
      onLongPress: onToggleSelection,
      actions: managingSelection
          ? null
          : DownloadQueueActionsMenu(
              paused: _paused,
              subject: group.name,
              onCommand: (command) => _run(context, ref, command),
            ),
    );
  }

  void _run(BuildContext context, WidgetRef ref, DownloadQueueCommand command) {
    switch (command) {
      case DownloadQueueCommand.pause:
        runNzbgetAction(
          context,
          ref,
          action: (c) => c.pauseGroup(group.nzbId),
          successMessage: 'Job stopped',
          failureMessage: 'Could not stop the job',
          invalidate: _nzbgetInvalidateAfterAction,
        );
      case DownloadQueueCommand.resume:
        runNzbgetAction(
          context,
          ref,
          action: (c) => c.resumeGroup(group.nzbId),
          successMessage: 'Job resumed',
          failureMessage: 'Could not resume the job',
          invalidate: _nzbgetInvalidateAfterAction,
        );
      case DownloadQueueCommand.remove:
        _confirmDelete(context, ref);
    }
  }

  /// Asks before a job leaves the queue.
  ///
  /// It used to go on the tap. No "also delete files" choice, unlike SABnzbd:
  /// `GroupDelete` is documented only as "delete groups and put to history",
  /// and whether it clears what was already downloaded depends on the
  /// server's own settings and version: a checkbox here would be a promise
  /// this app cannot check. The sentence says only what the API does say.
  ///
  /// The verb is the lexicon's *Remove download*, as on the other three
  /// clients and on Activity.
  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final result = await showAppConfirmDialog(
      context: context,
      icon: Symbols.delete_rounded,
      title: 'Remove this job?',
      message:
          '${group.name} leaves the NZBGet queue and stops downloading. '
          'NZBGet moves it to its history.',
      confirmLabel: 'Remove job',
    );
    if (!result.confirmed || !context.mounted) return;

    await runNzbgetAction(
      context,
      ref,
      action: (c) => c.deleteGroup(group.nzbId),
      successMessage: 'Removed',
      failureMessage: 'Could not remove the job',
      invalidate: _nzbgetInvalidateAfterAction,
    );
  }
}
