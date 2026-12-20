import 'package:cupola/features/services/domain/download_client_faults.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_overview_provider.dart';
import 'package:cupola/features/sabnzbd/domain/models/sabnzbd_models.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_actions.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/services/presentation/client_queue_frame.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// SABnzbd's Queue tab: the whole download queue, with the controls that act
/// on it.
///
/// History is not drawn here. It has its own tab, and the Overview previews it
/// with a link there; the ten-row block this page used to end with was a third,
/// shorter copy of the same list, capped without saying so.
class SabnzbdScreen extends ConsumerWidget {
  const SabnzbdScreen({super.key, this.showAppBar = true, this.topPadding = 0});

  final bool showAppBar;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    final isConfigured = settings.isServiceConfigured(ServiceKey.sabnzbd);

    return AmbientScaffold(
      accent: ServiceKey.sabnzbd.accent,
      appBar: showAppBar ? const GlassAppBar(title: Text('SABnzbd')) : null,
      body: SafeArea(
        bottom: false,
        // The shared placeholder, not a private copy. Four dashboards had grown
        // their own version of "this service isn't set up", same shape, four
        // different icons, paddings and sentences, while
        // `NotConfiguredPlaceholder` exists precisely to unify that state.
        child: isConfigured
            ? _SabnzbdDashboard(topPadding: topPadding)
            : NotConfiguredPlaceholder.forService(ServiceKey.sabnzbd),
      ),
    );
  }
}

class _SabnzbdDashboard extends ConsumerWidget {
  const _SabnzbdDashboard({required this.topPadding});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Live while this page is the page on screen.
    ref.watchWhileLive(context, sabnzbdPollingProvider);
    final watched = ref.watch(sabnzbdQueueProvider);
    final frame = watchClientQueueFrame(
      context,
      ref,
      ServiceKey.sabnzbd,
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
    final figures = ref.watch(serviceKpiProvider(ServiceKey.sabnzbd));
    final selected = ref.watch(
      selectedSabnzbdIdsProvider(
        ref.watch(activeInstanceProvider(ServiceKey.sabnzbd))?.id ?? '',
      ),
    );

    final queue = list.whenOrNull(data: (queue) => queue);
    final diskStopped = queue != null && sabnzbdQueueStoppedByDisk(queue);
    final paused = queue?.paused ?? false;
    final positions = {
      for (final (index, slot)
          in (queue?.slots ?? const <SabnzbdQueueSlot>[]).indexed)
        slot: index,
    };
    final readings = {
      for (final slot in positions.keys)
        slot: sabnzbdSlotInFlight(
          slot,
          stoppedByDisk: diskStopped,
          pausedOnPurpose: paused && !diskStopped,
        ),
    };
    String sectionOf(SabnzbdQueueSlot slot) {
      final reading = readings[slot];
      final status = slot.status.trim().toLowerCase();
      if (reading?.fault != null || status == 'failed') {
        return 'Needs you';
      }
      if (const {
        'repairing',
        'extracting',
        'verifying',
        'moving',
        'running',
        'checking',
        'unpacking',
      }.contains(status)) {
        return 'Processing';
      }
      if (reading?.held ?? false) return 'Stopped';
      return switch (status) {
        'downloading' || 'grabbing' || 'fetching' => 'Downloading',
        'queued' || 'propagating' || '' => 'Waiting',
        _ => 'Other',
      };
    }

    final browser = ClientQueueBrowser<SabnzbdQueueSlot>(
      key: ValueKey(ref.watch(activeInstanceProvider(ServiceKey.sabnzbd))?.id),
      service: ServiceKey.sabnzbd,
      topPadding: topPadding,
      value: list.whenDataKept((queue) => queue.slots),
      summary: clientQueueSummary(
        sabnzbdQueueCountLabel(queue),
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
          row.filename.toLowerCase().contains(query) ||
          row.category.toLowerCase().contains(query),
      sorts: const [
        DownloadQueueSort.queue,
        DownloadQueueSort.name,
        DownloadQueueSort.progress,
        DownloadQueueSort.eta,
        DownloadQueueSort.size,
      ],
      sortValue: (row, sort) => switch (sort) {
        DownloadQueueSort.queue => positions[row],
        DownloadQueueSort.name => row.filename,
        DownloadQueueSort.progress =>
          row.hasReportedPercentage ? row.percentage : null,
        DownloadQueueSort.eta =>
          delayed ||
                  paused ||
                  sectionOf(row) == 'Stopped' ||
                  sectionOf(row) == 'Needs you'
              ? null
              : sabnzbdParseTimeLeft(row.timeLeft)?.inSeconds,
        DownloadQueueSort.size => row.mb,
        _ => null,
      },
      rowBuilder: (context, row, section, sort) => _QueueTile(
        slot: row,
        sampleAge: sampleAge,
        reason: readings[row]?.reason,
        selected: selected.contains(row.nzoId),
        managingSelection: selected.isNotEmpty,
        onToggleSelection: () => _toggleSelection(ref, row.nzoId),
      ),
      actions: _SabnzbdActionsBar(queueAsync: list),
      band: clientQueueBand(
        service: ServiceKey.sabnzbd,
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
      onRetry: () => ref.invalidate(sabnzbdQueueProvider),
      emptyTitle: 'Queue is empty',
    );

    // The selection bar is the shared one, in the same place NZBGet puts it:
    // pinned below the list, over the floating nav bar.
    return Column(
      children: [
        Expanded(child: browser),
        const _SabnzbdSelectionBar(),
      ],
    );
  }
}

/// The count the Queue header states, or null while there is nothing to count.
///
/// Null rather than `0 jobs` during a load or after a failure: a figure whose
/// source did not answer is not a zero. The number is [SabnzbdQueue.jobCount]:
/// the server's own `noofslots_total`, never the length of the page in hand,
/// and should the server ever report more jobs than it sent, the header says
/// how many of them are drawn instead of passing the page off as the queue.
String? sabnzbdQueueCountLabel(SabnzbdQueue? queue) {
  if (queue == null) return null;
  final total = queue.jobCount;
  final noun = total == 1 ? 'job' : 'jobs';
  final shown = queue.slots.length;
  if (shown < total) return '$shown of $total $noun shown';
  return '$total $noun';
}

/// Providers refreshed after any SABnzbd mutation.
final _sabnzbdInvalidateAfterAction = <ProviderOrFamily>[
  sabnzbdQueueProvider,
  sabnzbdHistoryProvider,
];

/// Everything a queue-wide action or a pull re-reads: the queue, its history
/// and the service's readout. Adding an NZB is the band's action now, on every
/// tab, as qBittorrent's Add is.
void _invalidateAll(WidgetRef ref) {
  ref.invalidate(sabnzbdQueueProvider);
  ref.invalidate(sabnzbdHistoryProvider);
  // The probe too, not only the wrapper around it: `serviceSummaryProvider`
  // delegates to a probe that stays cached, so a Retry that dropped only the
  // wrapper redrew the band from the answer it already had and never asked
  // the server again.
  invalidateServiceReadout(ref, ServiceKey.sabnzbd);
}

class _SabnzbdActionsBar extends ConsumerWidget {
  const _SabnzbdActionsBar({required this.queueAsync});

  final AsyncValue<SabnzbdQueue> queueAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Null until the first queue load lands. Defaulting that to `false` meant
    // an already-paused queue rendered "Pause all" for the duration of the
    // first fetch, and a tap in that window sent `pause()` to a queue that was
    // already paused. The toggle is inert until its own state is known.
    final paused = queueAsync.value?.paused;
    return PopupMenuButton<bool>(
      icon: const Icon(Symbols.more_vert_rounded),
      tooltip: 'Queue options',
      enabled: paused != null,
      onSelected: (_) {
        if (paused == null) return;
        HapticFeedback.selectionClick();
        runSabnzbdAction(
          context,
          ref,
          action: (c) => paused ? c.resume() : c.pause(),
          successMessage: paused ? 'Queue resumed' : 'Queue stopped',
          failureMessage: paused
              ? 'Could not resume downloads'
              : 'Could not stop downloads',
          invalidate: _sabnzbdInvalidateAfterAction,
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
/// The bar NZBGet shows ([QueueSelectionBar]), with the three commands
/// SABnzbd confirms for a comma-separated set of ids. Each is one queue
/// request carrying every selected id, never a loop, and every outcome
/// re-reads the queue and its history: a reply that acted on only part of
/// the set is read back the same way, so what is drawn next is what the
/// server holds.
class _SabnzbdSelectionBar extends ConsumerWidget {
  const _SabnzbdSelectionBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      selectedSabnzbdIdsProvider(
        ref.watch(activeInstanceProvider(ServiceKey.sabnzbd))?.id ?? '',
      ),
    );
    final ids = selected.toList()..sort();
    return QueueSelectionBar(
      count: ids.length,
      cancelKey: const ValueKey('sabnzbd-selection-cancel'),
      onCancel: () => clearSabnzbdSelection(ref),
      actions: [
        QueueSelectionAction(
          buttonKey: const ValueKey('sabnzbd-selection-resume'),
          icon: Symbols.play_arrow_rounded,
          label: 'Resume',
          onPressed: () => runSabnzbdBulkAction(
            context,
            ref,
            action: (c) => c.resumeJobs(ids),
            requestedIds: ids,
            successMessage: 'Jobs resumed',
            partialMessage: (done, total) => 'Resumed $done of $total jobs',
            failureMessage: 'Could not resume the jobs',
            invalidate: _sabnzbdInvalidateAfterAction,
          ),
        ),
        QueueSelectionAction(
          buttonKey: const ValueKey('sabnzbd-selection-stop'),
          // An action, not a fault: the same glyph and word the single-job
          // menu uses.
          icon: Symbols.pause_rounded,
          label: 'Stop',
          onPressed: () => runSabnzbdBulkAction(
            context,
            ref,
            action: (c) => c.pauseJobs(ids),
            requestedIds: ids,
            successMessage: 'Jobs stopped',
            partialMessage: (done, total) => 'Stopped $done of $total jobs',
            failureMessage: 'Could not stop the jobs',
            invalidate: _sabnzbdInvalidateAfterAction,
          ),
        ),
        QueueSelectionAction(
          buttonKey: const ValueKey('sabnzbd-selection-remove'),
          // Neutral like its neighbours: the confirmation carries the
          // weight, in words. Red means unreachable and nothing else.
          icon: Symbols.delete_rounded,
          label: 'Remove jobs',
          semanticLabel: 'Remove selected jobs',
          filled: true,
          onPressed: () => _confirmRemove(context, ref, ids),
        ),
      ],
    );
  }

  /// Asks before the jobs leave the queue, with the files choice a single
  /// job's confirmation carries: SABnzbd keeps what it downloaded unless
  /// told otherwise, so the box starts unticked at any count.
  Future<void> _confirmRemove(
    BuildContext context,
    WidgetRef ref,
    List<String> ids,
  ) async {
    final count = ids.length;
    final result = await showAppConfirmDialog(
      context: context,
      icon: Symbols.delete_rounded,
      title: count > 1 ? 'Remove $count jobs?' : 'Remove this job?',
      message: count > 1
          ? 'They leave the SABnzbd queue and stop downloading.'
          : 'It leaves the SABnzbd queue and stops downloading.',
      confirmLabel: count > 1 ? 'Remove jobs' : 'Remove job',
      confirmLabelFor: (checked) => checked(_deleteFilesOption)
          ? (count > 1 ? 'Remove jobs and files' : 'Remove job and files')
          : (count > 1 ? 'Remove jobs' : 'Remove job'),
      options: const [
        AppConfirmOption(
          key: _deleteFilesOption,
          label: 'Also delete downloaded files',
          subtitle:
              'What SABnzbd already fetched for these jobs. This cannot be '
              'undone.',
        ),
      ],
    );
    if (!result.confirmed || !context.mounted) return;
    final deleteFiles = result.option(_deleteFilesOption);

    final acted = await runSabnzbdBulkAction(
      context,
      ref,
      action: (c) => c.deleteJobs(ids, deleteFiles: deleteFiles),
      requestedIds: ids,
      successMessage: 'Removed',
      partialMessage: (done, total) => 'Removed $done of $total jobs',
      failureMessage: 'Could not remove the jobs',
      invalidate: _sabnzbdInvalidateAfterAction,
    );
    if (acted.isNotEmpty) _removeFromSabnzbdSelection(ref, acted.toSet());
  }
}

/// The selected ids, cleared.
void clearSabnzbdSelection(WidgetRef ref) {
  ref
          .read(
            selectedSabnzbdIdsProvider(
              ref.read(activeInstanceProvider(ServiceKey.sabnzbd))?.id ?? '',
            ).notifier,
          )
          .state =
      const {};
}

/// Clears only the jobs a bulk action acted on, keeping the rest selected:
/// a partial outcome must not silently drop the jobs it never reached.
void _removeFromSabnzbdSelection(WidgetRef ref, Set<String> actedIds) {
  final provider = selectedSabnzbdIdsProvider(
    ref.read(activeInstanceProvider(ServiceKey.sabnzbd))?.id ?? '',
  );
  final notifier = ref.read(provider.notifier);
  notifier.state = notifier.state.difference(actedIds);
}

/// Adds or removes one job from the selection, as NZBGet's rows do.
void _toggleSelection(WidgetRef ref, String nzoId) {
  final notifier = ref.read(
    selectedSabnzbdIdsProvider(
      ref.read(activeInstanceProvider(ServiceKey.sabnzbd))?.id ?? '',
    ).notifier,
  );
  final current = Set<String>.from(notifier.state);
  if (current.contains(nzoId)) {
    current.remove(nzoId);
  } else {
    current.add(nzoId);
  }
  notifier.state = current;
}

class _QueueTile extends ConsumerWidget {
  const _QueueTile({
    required this.slot,
    required this.sampleAge,
    required this.selected,
    required this.managingSelection,
    required this.onToggleSelection,
    this.reason,
  });

  final SabnzbdQueueSlot slot;

  /// How old the slot's figures are, while the queue is shown under a fault
  /// band; null when they are current.
  final Duration? sampleAge;
  final String? reason;

  /// Whether this row is in the selection.
  final bool selected;

  /// Whether a selection is being made at all. A row's own menu is hidden
  /// then, because the bar acts on the selection and a menu would act on one
  /// job.
  final bool managingSelection;

  final VoidCallback onToggleSelection;

  bool get _paused => slot.status.toLowerCase() == 'paused';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A failed job is a fault whatever the client gave as its reason: the
    // tone rule's amber, labelled `Failed`.
    final failed = slot.status.trim().toLowerCase() == 'failed';
    return DownloadQueueTile.inGroup(
      statusLabel: reason ?? (failed ? StateWord.failed.label : null),
      statusTone: reason == null && !failed
          ? StatusTone.neutral
          : StatusTone.warning,
      title: slot.filename,
      // The app's word for the state, never SABnzbd's raw `Paused`.
      subtitleLead: slot.status.trim().isEmpty
          ? null
          : capitalizeFirst(sabnzbdStatusLabel(slot.status)),
      // `1.2 GB left of 3.4 GB`, not the bare remainder this row used to
      // print. Remaining alone reads identically at 30% and at 95%, which is
      // the one thing a queue row is looked at to tell apart, and the bare
      // figure did not even say it was a remainder. The clause is dropped
      // whole when the slot carried no total; see
      // `SabnzbdQueueSlot.sizeProgressLabel`.
      subtitle: <String>[
        // SABnzbd's `0:12:00`, as every span in the app reads: `12 min`.
        ?sabnzbdEtaLabel(sabnzbdParseTimeLeft(slot.timeLeft)),
        slot.sizeProgressLabel,
      ].join(dotSeparator),
      progress: slot.hasReportedPercentage ? slot.progress : null,
      percentage: slot.hasReportedPercentage ? slot.percentage : null,
      accent: ServiceKey.sabnzbd.accent,
      sampleAge: sampleAge,
      selected: selected,
      onTap: managingSelection ? onToggleSelection : null,
      onLongPress: onToggleSelection,
      actions: managingSelection
          ? null
          : DownloadQueueActionsMenu(
              paused: _paused,
              subject: slot.filename,
              onCommand: (command) => _run(context, ref, command),
            ),
    );
  }

  void _run(BuildContext context, WidgetRef ref, DownloadQueueCommand command) {
    switch (command) {
      case DownloadQueueCommand.pause:
        runSabnzbdAction(
          context,
          ref,
          action: (c) => c.pauseJob(slot.nzoId),
          successMessage: 'Job stopped',
          failureMessage: 'Could not stop the job',
          invalidate: _sabnzbdInvalidateAfterAction,
        );
      case DownloadQueueCommand.resume:
        runSabnzbdAction(
          context,
          ref,
          action: (c) => c.resumeJob(slot.nzoId),
          successMessage: 'Job resumed',
          failureMessage: 'Could not resume the job',
          invalidate: _sabnzbdInvalidateAfterAction,
        );
      case DownloadQueueCommand.remove:
        _confirmDelete(context, ref);
    }
  }

  /// Asks before a job leaves the queue.
  ///
  /// It used to go on the tap, toast "Job removed", and that was the only
  /// word about it: on a menu row one slip of the finger from Pause. The
  /// files question is SABnzbd's own: it keeps what it downloaded unless told
  /// otherwise, so the box starts unticked, and ticking it is the one way here
  /// to lose them.
  ///
  /// The verb is the lexicon's *Remove download*, as on the other three
  /// clients and on Activity: one act, one word. The option that erases the
  /// files keeps its own words (*Delete files*), because that is the part that
  /// cannot be undone.
  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final result = await showAppConfirmDialog(
      context: context,
      icon: Symbols.delete_rounded,
      title: 'Remove this job?',
      message:
          '${slot.filename} leaves the SABnzbd queue and stops downloading.',
      confirmLabel: 'Remove job',
      confirmLabelFor: (checked) =>
          checked(_deleteFilesOption) ? 'Remove job and files' : 'Remove job',
      options: const [
        AppConfirmOption(
          key: _deleteFilesOption,
          label: 'Also delete downloaded files',
          subtitle:
              'What SABnzbd already fetched for this job. This cannot be '
              'undone.',
        ),
      ],
    );
    if (!result.confirmed || !context.mounted) return;
    final deleteFiles = result.option(_deleteFilesOption);

    await runSabnzbdAction(
      context,
      ref,
      action: (c) => c.deleteJob(slot.nzoId, deleteFiles: deleteFiles),
      successMessage: deleteFiles ? 'Removed and files deleted' : 'Removed',
      failureMessage: 'Could not remove the job',
      invalidate: _sabnzbdInvalidateAfterAction,
    );
  }
}

const _deleteFilesOption = 'deleteFiles';
