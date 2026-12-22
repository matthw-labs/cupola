import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/features/release_search/domain/release_search_job.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/core/app_radius.dart';

/// One background release search, as an instrument.
///
/// **The service is its mark, monochrome.** This list can hold a Sonarr job
/// beside a Radarr one, and the room is monochrome: which service a job is for
/// is said by the glyph's shape and spoken in the card's label, health by the
/// closed tone vocabulary, and nothing else on the card carries a hue. (The
/// glyph used to take the service's colour, and had to drain it whenever the
/// grab window turned urgent, because Radarr's amber and the fault amber could
/// not be told apart beside each other. With no hue on the glyph there is no
/// clash to guard.)
class ReleaseSearchJobCard extends StatelessWidget {
  const ReleaseSearchJobCard({
    super.key,
    required this.job,
    required this.now,
    this.connection,
    this.queuePosition,
    this.onTap,
    this.onCancel,
    this.onSearchAgain,
    this.onDismiss,
    this.expandVerdict = false,
  });

  final ReleaseSearchJob job;

  /// Passed in rather than read from the clock so the whole list agrees, and so
  /// a test can place the job anywhere in its window.
  final DateTime now;

  /// Which connection the search runs on, `Radarr 4K`, once its service has
  /// two (`ReleaseSearchTarget.connectionIn`). Null prints nothing: with one
  /// Radarr, the glyph already says it all.
  final String? connection;

  /// 1-based position among queued jobs, when this one is waiting.
  final int? queuePosition;

  final VoidCallback? onTap;
  final VoidCallback? onCancel;
  final VoidCallback? onSearchAgain;
  final VoidCallback? onDismiss;

  /// Whether a failed job shows its full diagnosis rather than a summary.
  final bool expandVerdict;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tone = releaseSearchTone(job);
    final remaining = job.grabWindowRemaining(now);
    final windowIsUrgent =
        remaining != null && remaining <= const Duration(minutes: 5);

    return AppCard.filled(
      onTap: onTap,
      semanticLabel: _spokenSummary,
      excludeChildSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                job.target.service.icon,
                size: DesignTokens.sizeIcon,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.target.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      connection == null
                          ? _subtitle
                          : '$connection\u00A0· $_subtitle',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              _trailing(context, tone, remaining, windowIsUrgent),
            ],
          ),
          if (job.status == ReleaseSearchJobStatus.failed &&
              job.failure != null) ...[
            const SizedBox(height: AppSpacing.l),
            _Verdict(failure: job.failure!, expanded: expandVerdict),
          ],
          if (_actions(context).isNotEmpty) ...[
            const SizedBox(height: AppSpacing.l),
            Wrap(
              spacing: AppSpacing.m,
              runSpacing: AppSpacing.xs,
              children: _actions(context),
            ),
          ],
        ],
      ),
    );
  }

  String get _subtitle {
    return switch (job.status) {
      ReleaseSearchJobStatus.queued =>
        queuePosition == null
            ? 'Waiting for a slot'
            : '$queuePosition ahead\u00A0· starts when a slot frees',
      ReleaseSearchJobStatus.running => 'Searching your indexers',
      ReleaseSearchJobStatus.completed =>
        job.releaseCount == 0
            ? 'No releases found'
            : '${job.releaseCount} release${job.releaseCount == 1 ? '' : 's'}',
      ReleaseSearchJobStatus.failed => job.stoppedHeadline,
      ReleaseSearchJobStatus.expired =>
        '${job.releaseCount} release${job.releaseCount == 1 ? '' : 's'}\u00A0· expired',
    };
  }

  Widget _trailing(
    BuildContext context,
    StatusTone tone,
    Duration? remaining,
    bool urgent,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    // The elapsed clock lives in the sheet, not here: once a search is off
    // screen, a ticking figure answers nothing actionable, and sharing this slot
    // with the countdown made one position mean two opposite things.
    if (job.status == ReleaseSearchJobStatus.running) {
      return _Pill(
        label: 'Searching',
        tone: StatusTone.info,
        leading: SizedBox(
          width: 10,
          height: 10,
          child: CircularProgressIndicator(
            strokeWidth: 1.6,
            color: colors.primary,
          ),
        ),
      );
    }
    if (job.status == ReleaseSearchJobStatus.queued) {
      return const _Pill(label: 'Queued', tone: StatusTone.neutral);
    }
    if (remaining != null) {
      return _Pill(
        label: formatWindowRemaining(remaining),
        tone: urgent ? StatusTone.warning : StatusTone.info,
        icon: Symbols.schedule_rounded,
        tabular: true,
      );
    }
    return switch (job.status) {
      ReleaseSearchJobStatus.expired => const _Pill(
        label: 'Expired',
        tone: StatusTone.neutral,
      ),
      // Stopped unexpectedly: the fault arm, the same tone as the indicator.
      ReleaseSearchJobStatus.failed => const _Pill(
        label: 'Stopped',
        tone: StatusTone.warning,
      ),
      _ => const _Pill(label: 'Done', tone: StatusTone.neutral),
    };
  }

  List<Widget> _actions(BuildContext context) {
    return [
      if (job.isActive && onCancel != null)
        TextButton(onPressed: onCancel, child: const Text('Cancel')),
      if (!job.isActive && onSearchAgain != null)
        TextButton(onPressed: onSearchAgain, child: const Text('Search again')),
      if (!job.isActive && onDismiss != null)
        TextButton(onPressed: onDismiss, child: const Text('Dismiss')),
    ];
  }

  /// One spoken sentence for the card's summary. In-card controls keep their own
  /// nodes: a single merged node would swallow them from the tree.
  String get _spokenSummary {
    // The connection, once there are two: "Searching on Radarr 4K".
    final service = connection ?? job.target.service.title;
    final on = connection == null ? '' : ', on $connection';
    final remaining = job.grabWindowRemaining(now);
    return switch (job.status) {
      ReleaseSearchJobStatus.queued =>
        '${job.target.label}. Queued on $service, not started yet.',
      ReleaseSearchJobStatus.running =>
        '${job.target.label}. Searching on $service.',
      ReleaseSearchJobStatus.completed =>
        job.releaseCount == 0
            ? '${job.target.label}. No releases found on $service.'
            : '${job.target.label}. ${job.releaseCount} releases found on '
                  '$service, grabbable for '
                  '${formatWindowForSpeech(remaining ?? Duration.zero)}. '
                  'Double tap to pick one.',
      ReleaseSearchJobStatus.failed =>
        '${job.target.label}$on. ${job.stoppedHeadline}',
      ReleaseSearchJobStatus.expired =>
        '${job.target.label}$on. ${job.releaseCount} releases, no longer '
            'grabbable. Search again to use them.',
    };
  }
}

/// A resolved-tone pill. Renders a status; never derives one.
class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.tone,
    this.icon,
    this.leading,
    this.tabular = false,
  });

  final String label;
  final StatusTone tone;
  final IconData? icon;
  final Widget? leading;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final toneColor = statusToneColor(colors, tone);
    // The label sits on a tint of its own tone, so it is measured against the
    // composite rather than against the tone alone.
    final labelColor = tone == StatusTone.neutral
        ? colors.onSurfaceVariant
        : ServiceTheme.onTint(
            toneColor,
            surface: colors.surface,
            tintAlpha: 0.16,
          );
    final background = tone == StatusTone.neutral
        ? Colors.transparent
        : toneColor.withValues(alpha: 0.16);

    var style = theme.textTheme.labelSmall!.weight(FontWeight.w600);
    if (tabular) style = style.tabular;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.xs,
      ),
      decoration: ShapeDecoration(
        color: background,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.thumb),
          side: BorderSide(
            color: tone == StatusTone.neutral
                ? colors.outlineVariant
                : toneColor.withValues(alpha: 0.28),
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: AppSpacing.s),
          ],
          if (icon != null) ...[
            Icon(icon, size: DesignTokens.sizeIconXxs, color: labelColor),
            const SizedBox(width: AppSpacing.xs),
          ],
          Text(label, style: style.copyWith(color: labelColor)),
        ],
      ),
    );
  }
}

/// A classified failure, in three registers.
///
/// The split of labour mirrors `AppErrorState`: the headline names what happened
/// in plain words, the diagnosis explains it, and the raw exception is demoted to
/// dim mono: present, because a self-hoster can act on "502 · nginx", but never
/// the message.
class _Verdict extends StatelessWidget {
  const _Verdict({required this.failure, required this.expanded});

  final ReleaseSearchFailure failure;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // The rail takes the tone rule: red only for silence (the connection went
    // away), amber for every fault that answered or ran out of time, and no
    // tone for an OS ceiling or a deliberate cancellation, which are not faults
    // (the Quiet Alarm Rule applied to a job).
    final tone = switch (failure.kind) {
      ReleaseSearchFailureKind.cancelled ||
      ReleaseSearchFailureKind.interruptedByBackground => null,
      ReleaseSearchFailureKind.connectionLost => StatusTone.error,
      _ => StatusTone.warning,
    };

    return Container(
      padding: const EdgeInsets.only(left: AppSpacing.l),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            width: 2,
            color: tone == null
                ? colors.onSurfaceVariant
                : statusToneColor(
                    colors,
                    tone,
                    surface: colors.surfaceContainer,
                  ),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            failure.diagnosis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (expanded && failure.detail != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              failure.detail!,
              style: theme.textTheme.labelSmall?.mono.copyWith(
                color: colors.onSurfaceVariant.withValues(alpha: 0.75),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
