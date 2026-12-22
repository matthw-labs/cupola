import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart' show formatClockTime;
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/domain/manual_import_status.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/import/presentation/manual_import_widgets.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Station 3 (Track): the running `ManualImport` command as an instrument
/// panel.
///
/// The \*arr command is aggregate: the services never report per-file
/// results, so this screen deliberately renders one command status as truth
/// and points at Activity → History for the per-file verdicts, instead of
/// painting a green check on every row the moment the command completes.
class ManualImportProgressScreen extends ConsumerStatefulWidget {
  final ServiceKey service;

  const ManualImportProgressScreen({super.key, required this.service});

  @override
  ConsumerState<ManualImportProgressScreen> createState() =>
      _ManualImportProgressScreenState();
}

class _ManualImportProgressScreenState
    extends ConsumerState<ManualImportProgressScreen> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(manualImportFlowProvider);
    final command = state.command;

    return VisibilityPoller(
      id: 'import.command',
      interval: const Duration(seconds: 2),
      // Two conditions, and the second is the one that used to be spelled as a
      // `cancel()` inside `build`: there is nothing to ask about once the
      // command has finished.
      enabled: command?.isActive ?? false,
      onTick: () => ref.read(manualImportFlowProvider.notifier).pollCommand(),
      child: ManualImportFrame(
        service: widget.service,
        // Station 3 is Track, and the page's title is the flow's, not the
        // station's: "Import Progress" named the same act as the button that
        // got here, and left this page (where the files are already moving),
        // without a name of its own.
        title: manualImportTitle,
        subtitle: manualImportStationSubtitle(
          state,
          widget.service,
          '${state.submittedItems.length} '
          '${state.submittedItems.length == 1 ? 'file' : 'files'} submitted',
        ),
        bottomBar: _TrackButtons(
          service: widget.service,
          command: command,
          submitting: state.isSubmitting,
          onRetry: () =>
              ref.read(manualImportFlowProvider.notifier).retryImport(),
          onDone: () => context.go('/activity'),
        ),
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            ImportStationBar(service: widget.service, activeIndex: 2),
            if (command == null)
              AppEmptyState(
                icon: Symbols.downloading_rounded,
                title: 'Import has not started',
                message: 'Go back and confirm selected files to begin.',
                accentColor: widget.service.accent,
              )
            else ...[
              _CommandCard(
                service: widget.service,
                command: command,
                fileCount: state.submittedItems.length,
              ),
              if (command.isCompleted) const _HistoryNote(),
              for (final item in state.submittedItems)
                _SubmittedFileRow(
                  service: widget.service,
                  item: item,
                  command: command,
                ),
              const SizedBox(height: AppSpacing.x2l),
            ],
          ],
        ),
      ),
    );
  }
}

/// The command as one signature instrument: status, timing, file count.
class _CommandCard extends StatelessWidget {
  final ServiceKey service;
  final ManualImportCommandStatus command;
  final int fileCount;

  const _CommandCard({
    required this.service,
    required this.command,
    required this.fileCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final info = manualImportCommandStatus(command);
    final tone = statusToneColor(colorScheme, info.tone);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.gutter,
      ),
      child: AppCard.elevated(
        accentColor: service.accent,
        child: Semantics(
          container: true,
          liveRegion: true,
          label:
              'Manual import ${info.label}, $fileCount '
              '${fileCount == 1 ? 'file' : 'files'}',
          explicitChildNodes: true,
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Manual import',
                        style: theme.textTheme.titleMedium!.weight(
                          FontWeight.w600,
                        ),
                      ),
                    ),
                    StatusBadge(info: info),
                  ],
                ),
                const SizedBox(height: AppSpacing.gutter),
                Row(
                  children: [
                    Expanded(
                      child: _Metric(
                        label: 'Started',
                        value: _timeValue(command.started),
                      ),
                    ),
                    Expanded(
                      child: _Metric(
                        label: 'Duration',
                        value: command.duration ?? 'Running',
                      ),
                    ),
                    Expanded(
                      child: _Metric(label: 'Files', value: '$fileCount'),
                    ),
                  ],
                ),
                if (command.message?.isNotEmpty == true) ...[
                  const SizedBox(height: AppSpacing.l),
                  Text(
                    command.message!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (command.exception?.isNotEmpty == true) ...[
                  const SizedBox(height: AppSpacing.l),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(AppSpacing.l),
                    decoration: ShapeDecoration(
                      color: tone.withValues(alpha: 0.1),
                      shape: RoundedSuperellipseBorder(
                        borderRadius: AppRadius.borderRadiusChip,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Symbols.error_rounded,
                          size: DesignTokens.sizeIconXs,
                          color: tone,
                        ),
                        const SizedBox(width: AppSpacing.m),
                        Expanded(
                          child: Text(
                            command.exception!,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One eyebrow-labelled instrument value.
class _Metric extends StatelessWidget {
  final String label;
  final String value;

  const _Metric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTheme.chrome(
            context,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall!.weight(FontWeight.w600).tabular,
        ),
      ],
    );
  }
}

/// Where the real per-file verdicts live once the command finishes.
class _HistoryNote extends StatelessWidget {
  const _HistoryNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.gutter,
      ),
      child: Row(
        children: [
          Icon(
            Symbols.info_rounded,
            size: DesignTokens.sizeIconXs,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              'Per-file results appear in Activity → History.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SubmittedFileRow extends StatelessWidget {
  final ServiceKey service;
  final ManualImportItem item;
  final ManualImportCommandStatus command;

  const _SubmittedFileRow({
    required this.service,
    required this.item,
    required this.command,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final info = manualImportCommandStatus(command);
    final tone = statusToneColor(colorScheme, info.tone);
    final identity = manualImportIdentityFor(service, item);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.m,
      ),
      child: AppCard.filled(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.l,
          vertical: AppSpacing.l,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: tone.withValues(alpha: 0.14),
                  shape: RoundedSuperellipseBorder(
                    borderRadius: AppRadius.borderRadiusChip,
                  ),
                ),
                child: command.isActive
                    ? SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tone,
                        ),
                      )
                    : Icon(
                        command.isFailure
                            ? Symbols.close_rounded
                            : Symbols.check_rounded,
                        size: DesignTokens.sizeIcon,
                        color: tone,
                      ),
              ),
            ),
            const SizedBox(width: AppSpacing.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Same three-line contract as the Review rows: matched
                  // identity, then the raw file on its own, then the facts.
                  Text(
                    [
                      item.mediaTitle,
                      if (identity.code != null) identity.code!,
                      if (identity.title != null) identity.title!,
                    ].join(dotSeparator),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall!.weight(FontWeight.w600),
                  ),
                  MachineName.file(item.fileName),
                  Text(
                    '${item.qualityLabel}\u00A0· ${formatImportBytes(item.size)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The failed leaf is the only one with two decisions in it.
///
/// A completed command leaves one thing to do: go and look at what it did, so
/// it gets `Done` alone. A failed one leaves two, and they are not the same: the
/// files are still where they were, so the batch can be sent again as-is, or the
/// user can walk back to Review because it was the batch that was wrong. Both
/// are offered, and the accent goes to the one that acts on the failure.
class _TrackButtons extends StatelessWidget {
  final ServiceKey service;
  final ManualImportCommandStatus? command;
  final bool submitting;
  final VoidCallback onRetry;
  final VoidCallback onDone;

  const _TrackButtons({
    required this.service,
    required this.command,
    required this.submitting,
    required this.onRetry,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final failed = command?.isFailure == true;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xs,
        AppSpacing.gutter,
        AppSpacing.m,
      ),
      child: Row(
        children: [
          if (failed) ...[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: submitting ? null : () => context.pop(),
                icon: const Icon(
                  Symbols.chevron_left_rounded,
                  size: DesignTokens.sizeIcon,
                ),
                label: const Text('Back to review'),
                // Beside the primary, at its height.
                style: OutlinedButton.styleFrom(
                  foregroundColor: colorScheme.onSurface,
                  side: BorderSide(color: colorScheme.outlineVariant),
                  minimumSize: const Size.fromHeight(DesignTokens.sizeButtonL),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.m),
          ],
          Expanded(
            child: FilledButton.icon(
              onPressed: submitting ? null : (failed ? onRetry : onDone),
              icon: submitting
                  ? SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Icon(
                      failed ? Symbols.refresh_rounded : Symbols.done_rounded,
                      size: DesignTokens.sizeIcon,
                    ),
              label: Text(failed ? 'Retry' : 'Done'),
              // The station's one primary, `button-l`.
              style: FilledButton.styleFrom(
                disabledBackgroundColor: colorScheme.surfaceContainerHighest,
                disabledForegroundColor: colorScheme.onSurfaceVariant,
              ).merge(AppTheme.primaryButtonStyle(context)),
            ),
          ),
        ],
      ),
    );
  }
}

String _timeValue(String? isoValue) {
  if (isoValue == null || isoValue.isEmpty) return 'Not yet';
  final parsed = DateTime.tryParse(isoValue)?.toLocal();
  if (parsed == null) return isoValue;
  return formatClockTime(parsed);
}
