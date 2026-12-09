import 'package:cupola/features/services/domain/download_client_faults.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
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

    return ClientQueueBrowser<SabnzbdQueueSlot>(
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

/// Global controls: add an NZB by URL and pause/resume the whole queue.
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
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        FilledButton(
          onPressed: () => _showAddNzbDialog(context, ref),
          child: const Text('Add NZB'),
        ),
        PopupMenuButton<bool>(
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
        ),
      ],
    );
  }
}

/// Prompts for an NZB URL (and optional category) and enqueues it.
Future<void> _showAddNzbDialog(BuildContext context, WidgetRef ref) async {
  final result = await showDialog<_AddNzbRequest>(
    context: context,
    builder: (context) => const _AddNzbDialog(),
  );

  if (result == null || !context.mounted) return;

  await runSabnzbdAction(
    context,
    ref,
    action: (c) => c.addUrl(result.url, category: result.category),
    successMessage: 'NZB added',
    failureMessage: 'Could not add the NZB',
    invalidate: _sabnzbdInvalidateAfterAction,
  );
}

/// What the add dialog hands back once the user commits.
class _AddNzbRequest {
  const _AddNzbRequest({required this.url, this.category});

  final String url;
  final String? category;
}

/// The add-NZB form.
///
/// A `ConsumerStatefulWidget` that **watches** the categories rather than
/// reading them once. `ref.read(sabnzbdCategoriesProvider).asData?.value` was
/// the previous shape, and nothing else in the app watches that provider, so
/// on first open it was cold, the read returned `AsyncLoading` with no value,
/// the dropdown was hidden entirely and the NZB went in with no category at
/// all. The captured local was never re-read either, so the dropdown stayed
/// hidden even after the fetch landed while the dialog was still open.
class _AddNzbDialog extends ConsumerStatefulWidget {
  const _AddNzbDialog();

  @override
  ConsumerState<_AddNzbDialog> createState() => _AddNzbDialogState();
}

class _AddNzbDialogState extends ConsumerState<_AddNzbDialog> {
  final _urlController = TextEditingController();
  String? _category;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  void _submit() {
    final url = _urlController.text.trim();
    if (url.isEmpty) return;
    Navigator.of(context).pop(_AddNzbRequest(url: url, category: _category));
  }

  @override
  Widget build(BuildContext context) {
    final categoriesAsync = ref.watch(sabnzbdCategoriesProvider);

    return AlertDialog(
      title: const Text('Add NZB by URL'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _urlController,
            autofocus: true,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'NZB URL',
              hintText: 'https://…/download.nzb',
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          categoriesAsync.when(
            data: (categories) => categories.isEmpty
                ? const SizedBox.shrink()
                : DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: categories
                        .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                        .toList(),
                    onChanged: (v) => setState(() => _category = v),
                  ),
            // Plain text rather than a spinner: it says the same thing, and an
            // indeterminate indicator inside a dialog is a frame the eye has to
            // keep discarding.
            loading: () => const Align(
              alignment: Alignment.centerLeft,
              child: Text('Loading categories…'),
            ),
            // A category is optional; SABnzbd applies its default. Failing to
            // list them is not a reason to block adding the NZB.
            error: (_, _) => const SizedBox.shrink(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add')),
      ],
    );
  }
}

class _QueueTile extends ConsumerWidget {
  const _QueueTile({required this.slot, required this.sampleAge, this.reason});

  final SabnzbdQueueSlot slot;

  /// How old the slot's figures are, while the queue is shown under a fault
  /// band; null when they are current.
  final Duration? sampleAge;
  final String? reason;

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
      actions: DownloadQueueActionsMenu(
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
      icon: Icons.delete_outline_rounded,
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
