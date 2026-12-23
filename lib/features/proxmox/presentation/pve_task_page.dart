import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/widgets/list_rows_shimmer.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_task_words.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// A task and the lines of its log so far.
typedef PveTaskView = ({PveTask task, List<String> lines});

/// Follows one task: how it stands, and its log as it grows. Only the lines
/// that are new are read each time.
class PveTaskFollow extends AsyncNotifier<PveTaskView> {
  PveTaskFollow(this.upid);

  final String upid;

  static const _page = 1000;

  @override
  Future<PveTaskView> build() async {
    ref.watch(pveClientProvider);
    final task = PveTask.fromUpid(upid);
    if (task == null) throw ArgumentError.value(upid, 'upid');
    return _read((task: task, lines: const []));
  }

  Future<PveTaskView> _read(PveTaskView from) async {
    final client = ref.read(pveClientProvider);
    // How it stands is read before the log, so a task that has ended is never
    // shown without its last lines.
    final task = await client.getTask(from.task) ?? from.task;
    final lines = [...from.lines];
    while (true) {
      final more = await client.getTaskLog(
        task,
        start: lines.length,
        limit: _page,
      );
      // Proxmox writes a line of its own where there is none to give.
      if (more.length == 1 && more.single == 'no content') break;
      lines.addAll(more);
      if (more.length < _page) break;
    }
    return (task: task, lines: List<String>.unmodifiable(lines));
  }

  Future<void> tick() async {
    final now = state.value;
    if (now == null || state.isLoading || !now.task.isRunning) return;
    try {
      final next = await _read(now);
      if (!ref.mounted) return;
      state = AsyncData(next);
      // What it did is in the cluster now.
      if (!next.task.isRunning) {
        for (final provider in pveStale) {
          ref.invalidate(provider);
        }
      }
    } catch (error, trace) {
      if (ref.mounted) state = AsyncError<PveTaskView>(error, trace);
    }
  }
}

final pveTaskFollowProvider = AsyncNotifierProvider.autoDispose
    .family<PveTaskFollow, PveTaskView, String>(
      PveTaskFollow.new,
      retry: noProviderRetry,
    );

final _taskPollingProvider = Provider.autoDispose.family<void, String>(
  (ref, upid) => ref.gatedPoll(
    id: 'proxmox.task.$upid',
    interval: const Duration(seconds: 2),
    onTick: () =>
        unawaited(ref.read(pveTaskFollowProvider(upid).notifier).tick()),
  ),
);

const pveStopTask = PveCommand(
  label: 'Stop task',
  verb: 'DELETE',
  path: '/nodes/{node}/tasks/{upid}',
  care: PveCare.ask,
  warning:
      'What it did so far stays as it is, and what it was doing can be left '
      'halfway.',
  done: 'Task stopped',
);

/// One task: what it is, how it stands and everything it wrote.
class PveTaskPage extends ConsumerWidget {
  const PveTaskPage({super.key, required this.task});

  final PveTask task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pveTaskFollowProvider(task.upid);
    final followed = ref.watch(provider);
    final view = followed.value;
    final now = view?.task ?? task;
    if (now.isRunning) {
      ref.watchWhileLive(context, _taskPollingProvider(task.upid));
    }
    final reading = ref.watch(pveReadingProvider).value;
    final lines = view?.lines ?? const <String>[];
    final title = pveTaskWord(now.type);
    final subject = pveTaskSubject(now, reading);

    return PvePushedPage(
      title: title,
      summary: subject == null ? null : Text(subject),
      onRefresh: () async => ref.invalidate(provider),
      actions: [
        if (lines.isNotEmpty)
          IconButton(
            tooltip: 'Copy log',
            icon: const Icon(Symbols.content_copy_rounded),
            onPressed: () =>
                copyForPve(context, lines.join('\n'), said: 'Log copied'),
          ),
      ],
      children: (context) => [
        _TaskState(task: now),
        const SizedBox(height: AppSpacing.l),
        PveCard(
          children: [
            PveFact('Node', now.node),
            PveFact('By', now.user),
            PveFact(
              'Started',
              now.startedAt == null ? null : formatDateTimeStamp(now.startedAt),
            ),
            if (now.took case final took?)
              PveFact('Took', formatTimeSpan(took, seconds: true)),
          ],
        ),
        if (now.isRunning) ...[
          const SizedBox(height: AppSpacing.l),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => runPveCommand(
                context,
                ref,
                pveStopTask,
                scope: {'node': now.node, 'upid': now.upid},
                name: subject ?? title,
              ),
              child: const Text('Stop task'),
            ),
          ),
        ],
        const PveHeading('Log'),
        if (followed.hasError)
          PveFailure(
            error: followed.error,
            consequence: lines.isEmpty
                ? 'its log is not shown'
                : 'the log is from the last read',
            onRetry: () => ref.invalidate(provider),
          ),
        if (view == null && !followed.hasError)
          const ListRowsShimmer(count: 4)
        else if (lines.isEmpty && !followed.hasError)
          PveQuiet(
            now.isRunning
                ? 'It has not written anything yet.'
                : 'It wrote nothing.',
          )
        else if (lines.isNotEmpty)
          _LogLines(lines: lines),
      ],
    );
  }
}

/// How it stands, and the whole sentence when it did not go well.
class _TaskState extends StatelessWidget {
  const _TaskState({required this.task});

  final PveTask task;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = statusToneColor(theme.colorScheme, task.tone);
    final said = task.failed || task.hasWarnings ? task.outcome : null;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pveTaskState(task),
            style: theme.textTheme.titleMedium!
                .weight(FontWeight.w600)
                .copyWith(color: color),
          ),
          if (said != null) SelectableText(said),
        ],
      ),
    );
  }
}

/// The log, whole. Lines wrap: on a phone a sideways scroll hides the end of
/// every sentence.
class _LogLines extends StatelessWidget {
  const _LogLines({required this.lines});

  final List<String> lines;

  /// A backup of a big disk writes a line a second. The end is where the
  /// answer is, and the copy button has all of it.
  static const _shown = 400;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final from = lines.length > _shown ? lines.length - _shown : 0;
    final style = theme.textTheme.labelSmall!.mono.weight(FontWeight.w400);
    final flagged = statusToneColor(theme.colorScheme, StatusTone.warning);
    return PveCard(
      padded: true,
      children: [
        if (from > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: Text(
              'The last $_shown of ${lines.length} lines. Copy has them all.',
              style: theme.textTheme.bodySmall!.copyWith(
                color: CupolaThemeColors.of(context).dimText,
              ),
            ),
          ),
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in lines.skip(from))
                Text(
                  line,
                  style: pveLineIsFault(line)
                      ? style.copyWith(color: flagged)
                      : style,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Whether a line of a log says something went wrong.
bool pveLineIsFault(String line) => _fault.hasMatch(line);

final _fault = RegExp(
  r'^(\d+: )?(INFO: )?(TASK )?(ERROR|WARN(ING)?S?)\b',
  caseSensitive: true,
);

/// A task by its address: a notification and a link carry nothing but its id.
class PveTaskByIdPage extends StatelessWidget {
  const PveTaskByIdPage({super.key, required this.upid});

  final String upid;

  @override
  Widget build(BuildContext context) => switch (PveTask.fromUpid(upid)) {
    final task? => PveTaskPage(task: task),
    null => PvePushedPage(
      title: 'Task',
      children: (context) => const [
        Text('This link names no task Proxmox could know.'),
      ],
    ),
  };
}
