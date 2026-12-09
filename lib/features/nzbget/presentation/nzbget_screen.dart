import 'package:cupola/features/services/domain/download_client_faults.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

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

    return ClientQueueBrowser<NzbgetGroup>(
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

/// Global controls: add an NZB by URL and pause/resume the whole queue.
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
            runNzbgetAction(
              context,
              ref,
              action: (c) => paused ? c.resumeDownload() : c.pauseDownload(),
              successMessage: paused
                  ? 'Downloads resumed'
                  : 'Downloads stopped',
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
        ),
      ],
    );
  }
}

/// Prompts for an NZB URL and enqueues it via `append`.
Future<void> _showAddNzbDialog(BuildContext context, WidgetRef ref) async {
  final url = (await showDialog<String>(
    context: context,
    builder: (context) => const _AddNzbDialog(),
  ))?.trim();
  if (url == null || url.isEmpty || !context.mounted) return;

  // NZBGet fetches the URL server-side; the filename is only a display label.
  final name = url.split('/').last.split('?').first;
  await runNzbgetAction(
    context,
    ref,
    action: (c) => c.append(name.isEmpty ? 'cupola.nzb' : name, url),
    successMessage: 'NZB added',
    failureMessage: 'Could not add the NZB',
    invalidate: _nzbgetInvalidateAfterAction,
  );
}

/// The URL field of the add flow. Pops with the text on Add, null on Cancel.
///
/// A widget of its own so the field's controller lives exactly as long as the
/// field. It used to be disposed the moment `showDialog` returned, which is
/// when the route *starts* its exit animation, with the field still on screen
/// and still listening to it: the dialog failed while closing, on Add, Cancel
/// and a tap outside alike.
class _AddNzbDialog extends StatefulWidget {
  const _AddNzbDialog();

  @override
  State<_AddNzbDialog> createState() => _AddNzbDialogState();
}

class _AddNzbDialogState extends State<_AddNzbDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add NZB by URL'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          labelText: 'NZB URL',
          hintText: 'https://…/download.nzb',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}

class _QueueTile extends ConsumerWidget {
  const _QueueTile({
    required this.group,
    required this.sampleAge,
    required this.showSize,
    this.reason,
  });

  final NzbgetGroup group;

  /// How old the group's figures are, while the queue is shown under a fault
  /// band; null when they are current.
  final Duration? sampleAge;
  final String? reason;
  final bool showSize;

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
      actions: DownloadQueueActionsMenu(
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
      icon: Icons.delete_outline_rounded,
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
