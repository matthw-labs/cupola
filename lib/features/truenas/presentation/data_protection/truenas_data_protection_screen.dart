import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/features/truenas/domain/models/data_protection.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/truenas_protection.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';

final truenasProtectionTasksProvider = FutureProvider.autoDispose
    .family<List<TrueNasProtectionTask>, TrueNasTaskKind>((ref, kind) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasDataProtectionApiProvider).getTasks(kind);
    }, retry: noProviderRetry);

/// Joins two reads into one, for a group that shows two kinds of task. A
/// failed read carries its failure; a read still loading holds the group.
AsyncValue<R> _join<A, B, R>(
  AsyncValue<A> a,
  AsyncValue<B> b,
  R Function(A, B) combine,
) {
  if (a.hasError) return AsyncValue.error(a.error!, a.stackTrace!);
  if (b.hasError) return AsyncValue.error(b.error!, b.stackTrace!);
  if (a.hasValue && b.hasValue) {
    return AsyncValue.data(combine(a.requireValue, b.requireValue));
  }
  return const AsyncValue.loading();
}

/// The dim line's ink, the way every secondary word on this page reads.
Color _dim(BuildContext context) => CupolaThemeColors.of(context).dimText;

/// Runs a task now, with the scrub's own confirmation.
Future<void> _runTask(
  BuildContext context,
  WidgetRef ref,
  TrueNasProtectionTask task,
) async {
  if (task.kind == TrueNasTaskKind.scrub) {
    final result = await showAppConfirmDialog(
      context: context,
      title: 'Start scrub?',
      message:
          'Scrubbing "${task.poolName}" reads the whole pool and can take '
          'hours.',
      confirmLabel: 'Start scrub',
      enterConfirms: true,
    );
    if (!result.confirmed || !context.mounted) return;
  }
  await runTrueNasAction(
    context,
    ref,
    action: () => ref.read(truenasDataProtectionApiProvider).run(task),
    successMessage: 'Started ${task.title}',
    failureMessage: 'Could not run task',
    invalidate: [truenasProtectionTasksProvider(task.kind)],
  );
}

/// Starts a pool's scrub now, with the same confirmation as a scrub task.
Future<void> _startScrub(
  BuildContext context,
  WidgetRef ref,
  String poolName,
) async {
  final result = await showAppConfirmDialog(
    context: context,
    title: 'Start scrub?',
    message: 'Scrubbing "$poolName" reads the whole pool and can take hours.',
    confirmLabel: 'Start scrub',
    enterConfirms: true,
  );
  if (!result.confirmed || !context.mounted) return;
  await runTrueNasAction(
    context,
    ref,
    action: () => ref.read(truenasStorageApiProvider).startScrub(poolName),
    successMessage: 'Started scrub of $poolName',
    failureMessage: 'Could not start scrub',
    invalidate: [
      truenasPoolsProvider,
      truenasProtectionTasksProvider(TrueNasTaskKind.scrub),
    ],
  );
}

class TrueNasDataProtectionScreen extends ConsumerWidget {
  const TrueNasDataProtectionScreen({super.key});

  void _refreshAll(WidgetRef ref) {
    for (final kind in TrueNasTaskKind.values) {
      ref.invalidate(truenasProtectionTasksProvider(kind));
    }
    ref.invalidate(truenasPoolsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TrueNasSectionScaffold(
      title: 'Data protection',
      capabilityAreas: trueNasDataProtectionAreas,
      body: RefreshIndicator(
        onRefresh: () async => _refreshAll(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg + ServiceTabWell.insetOf(context),
            AppSpacing.md,
            AppSpacing.lg + ServiceTabWell.insetOf(context),
            FloatingNavBarMetrics.getScrollViewBottomPadding(context),
          ),
          children: const [
            _Summary(),
            _TaskGroup(kind: TrueNasTaskKind.replication, title: 'Replication'),
            _TaskGroup(kind: TrueNasTaskKind.snapshot, title: 'Snapshots'),
            _ScrubGroup(),
            _CloudAndRsyncGroup(),
          ],
        ),
      ),
    );
  }
}

/// The sentence at the top: a bold lead in ink, the rest dim. Nothing while
/// any read is loading or has failed: each group shows its own failure.
class _Summary extends ConsumerWidget {
  const _Summary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tasks = {
      for (final kind in TrueNasTaskKind.values)
        kind: ref.watch(truenasProtectionTasksProvider(kind)).value,
    };
    final pools = ref.watch(truenasPoolsProvider).value;
    final summary = protectionSummary(
      tasks: tasks,
      pools: pools,
      now: DateTime.now(),
    );
    if (summary == null) return const SizedBox.shrink();
    final body = theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: summary.lead, style: body?.weight(FontWeight.w600)),
            TextSpan(
              text: summary.rest,
              style: body?.copyWith(color: _dim(context)),
            ),
          ],
        ),
      ),
    );
  }
}

/// A group: its heading over one card of rows, or the group's failure.
class _Group extends StatelessWidget {
  const _Group({required this.title, required this.body});

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader.flush(title: title, showChevron: false),
        const SizedBox(height: AppSpacing.sm),
        body,
        const SizedBox(height: AppSpacing.md),
      ],
    );
  }
}

/// The one row an empty group shows: not a button, and not a task.
class _NoneYet extends StatelessWidget {
  const _NoneYet();

  @override
  Widget build(BuildContext context) {
    return SettingsGroupCard.choices(
      children: const [
        _ProtectionRow(
          title: 'None yet',
          outcome: null,
          detail: 'Set up in TrueNAS for now',
        ),
      ],
    );
  }
}

class _TaskGroup extends ConsumerWidget {
  const _TaskGroup({required this.kind, required this.title});

  final TrueNasTaskKind kind;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(truenasProtectionTasksProvider(kind));
    return _Group(
      title: title,
      body: TrueNasAsyncBody.inline(
        value: tasks,
        onRetry: () => ref.invalidate(truenasProtectionTasksProvider(kind)),
        data: (list) => list.isEmpty
            ? const _NoneYet()
            : SettingsGroupCard.choices(
                children: [for (final task in list) _TaskRow(task: task)],
              ),
      ),
    );
  }
}

/// Cloud sync first, then rsync, in one group.
class _CloudAndRsyncGroup extends ConsumerWidget {
  const _CloudAndRsyncGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cloud = ref.watch(
      truenasProtectionTasksProvider(TrueNasTaskKind.cloudSync),
    );
    final rsync = ref.watch(
      truenasProtectionTasksProvider(TrueNasTaskKind.rsync),
    );
    return _Group(
      title: 'Cloud sync and rsync',
      body: TrueNasAsyncBody.inline(
        value: _join(cloud, rsync, (a, b) => [...a, ...b]),
        onRetry: () {
          ref.invalidate(
            truenasProtectionTasksProvider(TrueNasTaskKind.cloudSync),
          );
          ref.invalidate(truenasProtectionTasksProvider(TrueNasTaskKind.rsync));
        },
        data: (list) => list.isEmpty
            ? const _NoneYet()
            : SettingsGroupCard.choices(
                children: [for (final task in list) _TaskRow(task: task)],
              ),
      ),
    );
  }
}

/// One row per pool, joined with its scrub task by name. A scrub task whose
/// pool is not in the list still gets its own row.
class _ScrubGroup extends ConsumerWidget {
  const _ScrubGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pools = ref.watch(truenasPoolsProvider);
    final scrubs = ref.watch(
      truenasProtectionTasksProvider(TrueNasTaskKind.scrub),
    );
    return _Group(
      title: 'Scrub',
      body: TrueNasAsyncBody.inline(
        value: _join(pools, scrubs, (poolList, taskList) {
          final byPool = {
            for (final task in taskList)
              if (task.poolName != null) task.poolName!: task,
          };
          final names = {for (final pool in poolList) pool.name};
          return (
            rows: [
              for (final pool in poolList)
                (pool: pool, task: byPool[pool.name]),
              for (final task in taskList)
                if (task.poolName != null && !names.contains(task.poolName))
                  (
                    pool: TrueNasPool(
                      name: task.poolName!,
                      status: 'UNKNOWN',
                      healthy: false,
                    ),
                    task: task,
                  ),
            ],
          );
        }),
        onRetry: () {
          ref.invalidate(truenasPoolsProvider);
          ref.invalidate(truenasProtectionTasksProvider(TrueNasTaskKind.scrub));
        },
        data: (joined) => joined.rows.isEmpty
            ? const _NoneYet()
            : SettingsGroupCard.choices(
                children: [
                  for (final row in joined.rows)
                    _ScrubRow(pool: row.pool, task: row.task),
                ],
              ),
      ),
    );
  }
}

/// The schedule and retention a task's row and sheet read, in words.
String _detailFor(TrueNasProtectionTask task) {
  final schedule = scheduleWords(task.schedule);
  switch (task.kind) {
    case TrueNasTaskKind.replication:
      if (schedule != null) return schedule;
      return task.auto && task.periodicSnapshotIds.isNotEmpty
          ? 'After each snapshot'
          : 'Run by hand';
    case TrueNasTaskKind.snapshot:
      final parts = [
        ?schedule,
        ?retentionWords(task.lifetimeValue, task.lifetimeUnit),
        if (task.recursive) 'with children',
      ];
      return parts.isEmpty ? 'No schedule' : parts.join('\u00A0· ');
    case TrueNasTaskKind.cloudSync:
    case TrueNasTaskKind.rsync:
    case TrueNasTaskKind.scrub:
      return schedule ?? 'No schedule';
  }
}

/// The row's sentence for a screen reader: name, outcome, schedule.
String _sentenceFor(String name, String outcome, String detail) =>
    [name, outcome, detail].where((s) => s.isNotEmpty).join(', ');

/// A task's row: the title, its outcome, its schedule, the run and the switch.
class _TaskRow extends ConsumerWidget {
  const _TaskRow({required this.task});

  final TrueNasProtectionTask task;

  /// A cloud sync's description is prose; a dataset, a path or a replication
  /// name is an identifier and reads in the mono role.
  bool get _monoTitle => task.kind != TrueNasTaskKind.cloudSync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outcome = protectionOutcome(task);
    final now = DateTime.now();
    final running =
        outcome.state == ProtectionState.running ||
        outcome.state == ProtectionState.waiting;
    final detail = _detailFor(task);
    final outcomeText = outcome.text(now: now);
    return _ProtectionRow(
      title: task.title,
      mono: _monoTitle,
      outcome: outcome,
      outcomeText: outcomeText,
      detail: detail,
      semanticLabel: _sentenceFor(task.title, outcomeText, detail),
      onOpen: () => _openSheet(context, task: task, pool: null),
      trailing: [
        if (!running)
          trueNasGatedIcon(
            ref: ref,
            area: task.runArea.key,
            verbPhrase: 'run ${task.kind.label.toLowerCase()}',
            icon: const Icon(
              Icons.play_arrow_rounded,
              size: DesignTokens.sizeIcon,
            ),
            tooltip: 'Run now',
            onTap: () => _runTask(context, ref, task),
          ),
        trueNasGatedToggle(
          ref: ref,
          area: task.writeArea.key,
          verbPhrase: 'enable or disable ${task.kind.label.toLowerCase()}',
          label: task.title,
          value: task.enabled,
          onChanged: (value) => runTrueNasAction(
            context,
            ref,
            action: () => ref
                .read(truenasDataProtectionApiProvider)
                .setEnabled(task.kind, task.id, value),
            successMessage: value ? 'Enabled' : 'Disabled',
            failureMessage: 'Could not update task',
            invalidate: [truenasProtectionTasksProvider(task.kind)],
          ),
        ),
      ],
    );
  }
}

/// A pool's scrub row. The pool without a scrub task is not a button, and
/// has no switch: a scrub can still be started now.
class _ScrubRow extends ConsumerWidget {
  const _ScrubRow({required this.pool, required this.task});

  final TrueNasPool pool;
  final TrueNasProtectionTask? task;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final outcome = scrubOutcome(pool, now: now, task: task);
    final scrubbing = outcome.state == ProtectionState.scrubbing;
    final detail = task == null
        ? 'No schedule'
        : !task!.enabled
        ? 'Schedule ${StateWord.paused.label.toLowerCase()}'
        : scheduleWords(task!.schedule) ?? 'No schedule';
    final outcomeText = outcome.text(now: now);
    // The area a scrub's run is gated on, read from the pool's own task or a
    // placeholder naming the pool.
    final areaTask =
        task ??
        TrueNasProtectionTask.fromJson(TrueNasTaskKind.scrub, {
          'id': 0,
          'pool_name': pool.name,
          'enabled': false,
        });
    return _ProtectionRow(
      title: pool.name,
      mono: true,
      outcome: outcome,
      outcomeText: outcomeText,
      detail: detail,
      semanticLabel: _sentenceFor(pool.name, outcomeText, detail),
      onOpen: task == null
          ? null
          : () => _openSheet(context, task: task!, pool: pool),
      trailing: [
        if (!scrubbing)
          trueNasGatedIcon(
            ref: ref,
            area: areaTask.runArea.key,
            verbPhrase: 'run scrub',
            icon: const Icon(
              Icons.play_arrow_rounded,
              size: DesignTokens.sizeIcon,
            ),
            tooltip: 'Run now',
            onTap: () => _startScrub(context, ref, pool.name),
          ),
        if (task != null)
          trueNasGatedToggle(
            ref: ref,
            area: areaTask.writeArea.key,
            verbPhrase: 'enable or disable scrub',
            label: pool.name,
            value: task!.enabled,
            onChanged: (value) => runTrueNasAction(
              context,
              ref,
              action: () => ref
                  .read(truenasDataProtectionApiProvider)
                  .setEnabled(TrueNasTaskKind.scrub, task!.id, value),
              successMessage: value ? 'Enabled' : 'Disabled',
              failureMessage: 'Could not update task',
              invalidate: [
                truenasProtectionTasksProvider(TrueNasTaskKind.scrub),
              ],
            ),
          ),
      ],
    );
  }
}

/// One row's shape, shared by tasks, pools and the empty group: the title,
/// the outcome line (a dot in its tone and the words), the dim detail, and
/// the trailing controls. The text is the row's button; the controls are
/// their own.
class _ProtectionRow extends StatelessWidget {
  const _ProtectionRow({
    required this.title,
    required this.outcome,
    required this.detail,
    this.outcomeText,
    this.mono = false,
    this.onOpen,
    this.trailing = const [],
    this.semanticLabel,
  });

  final String title;
  final ProtectionOutcome? outcome;
  final String? outcomeText;
  final String detail;
  final bool mono;
  final VoidCallback? onOpen;
  final List<Widget> trailing;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tone = outcome?.tone;
    final toneInk = tone == null
        ? _dim(context)
        : statusToneColor(scheme, tone);
    final text = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: mono
                ? AppTheme.data(theme.brightness).weight(FontWeight.w600)
                : theme.textTheme.bodyMedium!.weight(FontWeight.w600),
          ),
          if (outcome != null)
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: toneInk,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    outcomeText ?? outcome!.label,
                    style: theme.textTheme.labelSmall!
                        .weight(FontWeight.w600)
                        .copyWith(color: toneInk),
                  ),
                ),
              ],
            ),
          Text(
            detail,
            style: theme.textTheme.labelSmall!.copyWith(color: _dim(context)),
          ),
        ],
      ),
    );

    final tappable = onOpen == null
        ? Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: text,
          )
        : Semantics(
            button: true,
            label: semanticLabel,
            excludeSemantics: true,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: text,
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Row(
        children: [
          Expanded(child: tappable),
          for (final control in trailing) control,
        ],
      ),
    );
  }
}

/// Opens a task's sheet: the outcome, the failure text in full, the facts,
/// and the actions. Deleting a task happens here, not in its row.
void _openSheet(
  BuildContext context, {
  required TrueNasProtectionTask task,
  required TrueNasPool? pool,
}) {
  AppBottomSheet.show<void>(
    context: context,
    title: task.title,
    builder: (_) => TrueNasTaskSheet(task: task, pool: pool),
  );
}

/// The body of a task's sheet, without its frame: the app opens it inside
/// [AppBottomSheet.show], and the catalog draws it inside [AppBottomSheet].
class TrueNasTaskSheet extends ConsumerWidget {
  const TrueNasTaskSheet({super.key, required this.task, required this.pool});

  final TrueNasProtectionTask task;
  final TrueNasPool? pool;

  bool get _isScrub => task.kind == TrueNasTaskKind.scrub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final outcome = _isScrub
        ? scrubOutcome(
            pool ??
                TrueNasPool(
                  name: task.poolName ?? '',
                  status: 'UNKNOWN',
                  healthy: false,
                ),
            now: DateTime.now(),
            task: task,
          )
        : protectionOutcome(task);
    final running =
        outcome.state == ProtectionState.running ||
        outcome.state == ProtectionState.waiting ||
        outcome.state == ProtectionState.scrubbing;
    final failed = outcome.state == ProtectionState.failed;
    final facts = _facts(task);
    final tone = outcome.tone;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: tone == null
                    ? _dim(context)
                    : statusToneColor(theme.colorScheme, tone),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                outcome.text(now: DateTime.now()),
                style: theme.textTheme.bodyMedium!
                    .weight(FontWeight.w600)
                    .copyWith(
                      color: tone == null
                          ? _dim(context)
                          : statusToneColor(theme.colorScheme, tone),
                    ),
              ),
            ),
          ],
        ),
        if (failed && task.failure != null) ...[
          const SizedBox(height: AppSpacing.sm),
          SelectableText(
            task.failure!,
            style: theme.textTheme.bodySmall!.copyWith(color: _dim(context)),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        for (final fact in facts)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _Fact(label: fact.$1, value: fact.$2, mono: fact.$3),
          ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            if (!running)
              trueNasGatedButton(
                ref: ref,
                area: task.runArea.key,
                verbPhrase: 'run ${task.kind.label.toLowerCase()}',
                onTap: () => _isScrub && pool != null
                    ? _startScrub(context, ref, pool!.name)
                    : _runTask(context, ref, task),
                builder: (context, onPressed, annotate) => annotate(
                  FilledButton.tonal(
                    onPressed: onPressed,
                    child: const Text('Run now'),
                  ),
                ),
              ),
            trueNasGatedButton(
              ref: ref,
              area: task.writeArea.key,
              verbPhrase: 'delete ${task.kind.label.toLowerCase()}',
              onTap: () => _delete(context, ref),
              builder: (context, onPressed, annotate) => annotate(
                TextButton(
                  onPressed: onPressed,
                  child: const Text('Delete task…'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// The facts a sheet lists under the outcome, per kind.
  List<(String, String, bool)> _facts(TrueNasProtectionTask task) {
    final schedule = scheduleWords(task.schedule);
    final rows = <(String, String, bool)>[
      (
        'Schedule',
        task.kind == TrueNasTaskKind.scrub && task.enabled == false
            ? 'Schedule ${StateWord.paused.label.toLowerCase()}'
            : schedule ?? 'No schedule',
        false,
      ),
    ];
    switch (task.kind) {
      case TrueNasTaskKind.replication:
        final direction = task.direction == null
            ? null
            : directionWord(task.direction!);
        final transport = task.transport == null
            ? null
            : transportWord(task.transport!);
        if (direction != null) {
          rows.add((
            'Direction',
            transport == null ? direction : '$direction over $transport',
            false,
          ));
        }
        if (task.sourceDatasets.isNotEmpty) {
          rows.add(('From', task.sourceDatasets.join(', '), true));
        }
        if (task.targetDataset != null) {
          rows.add(('To', task.targetDataset!, true));
        }
      case TrueNasTaskKind.snapshot:
        rows.add(('Names', task.namingSchema ?? '—', true));
        final kept = retentionWords(task.lifetimeValue, task.lifetimeUnit);
        if (kept != null) rows.add(('Kept', kept, false));
        rows.add((
          'Children',
          task.recursive ? 'Included' : 'Not included',
          false,
        ));
      case TrueNasTaskKind.cloudSync:
        if (task.direction != null) {
          rows.add(('Direction', directionWord(task.direction!), false));
        }
        if (task.path != null) rows.add(('Path', task.path!, true));
      case TrueNasTaskKind.rsync:
        if (task.path != null) rows.add(('Path', task.path!, true));
        if (task.remoteHost != null) {
          rows.add(('Remote host', task.remoteHost!, true));
        }
        if (task.direction != null) {
          rows.add(('Direction', directionWord(task.direction!), false));
        }
      case TrueNasTaskKind.scrub:
        rows.add((
          'Runs when older than',
          '${task.threshold ?? defaultScrubThresholdDays} days',
          false,
        ));
    }
    return rows;
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final message = _isScrub
        ? '"${task.poolName}" will no longer be scrubbed on a schedule.'
        : '"${task.title}" will be removed. This cannot be undone.';
    final result = await showAppConfirmDialog(
      context: context,
      title: 'Delete task?',
      message: message,
      confirmLabel: 'Delete task',
    );
    if (!result.confirmed || !context.mounted) return;
    final kind = task.kind;
    final id = task.id;
    final deleted = await runTrueNasAction(
      context,
      ref,
      action: () => ref.read(truenasDataProtectionApiProvider).delete(kind, id),
      successMessage: 'Task deleted',
      failureMessage: 'Could not delete task',
      invalidate: [
        truenasProtectionTasksProvider(kind),
        if (kind == TrueNasTaskKind.scrub) truenasPoolsProvider,
      ],
    );
    if (deleted && context.mounted) Navigator.of(context).maybePop();
  }
}

/// One label over its value, the value in the mono role when it is an
/// identifier, a path or a dataset.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value, this.mono = false});

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall!.copyWith(color: _dim(context)),
        ),
        SelectableText(
          value,
          style: mono
              ? AppTheme.data(theme.brightness)
              : theme.textTheme.bodyMedium,
        ),
      ],
    );
  }
}
