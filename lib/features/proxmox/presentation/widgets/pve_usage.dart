import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/status_badge.dart';

/// How much of something is taken: its name, the figure and a bar.
class PveUsage extends StatelessWidget {
  const PveUsage({
    super.key,
    required this.label,
    required this.words,
    this.share,
    this.tone,
    this.sayShare = true,
  });

  final String label;

  /// `2.1 of 4.0 GB`, or null when Proxmox did not say.
  final String? words;

  /// 0 to 1. Without it there is no bar: an empty one would say none is used.
  final double? share;

  /// The colour of a bar that says something is wrong.
  final StatusTone? tone;

  /// Whether the share is said after [words], which may be it already.
  final bool sayShare;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final share = this.share;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: AppSpacing.l,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  [
                    words ?? '—',
                    if (share != null && words != null && sayShare)
                      formatPercent(share * 100),
                  ].join(dotSeparator),
                  style: theme.textTheme.bodySmall!
                      .weight(FontWeight.w600)
                      .tabular,
                ),
              ],
            ),
            if (share != null) ...[
              const SizedBox(height: AppSpacing.s),
              ExcludeSemantics(
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(AppRadius.hair),
                  child: LinearProgressIndicator(
                    value: share.clamp(0, 1).toDouble(),
                    minHeight: 6,
                    color: tone == null
                        ? colorScheme.onSurfaceVariant
                        : statusToneColor(colorScheme, tone!),
                    backgroundColor: colorScheme.surfaceContainerHighest,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
