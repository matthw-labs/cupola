import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/update_badge.dart';

/// The one command a row carries: a picture, and the words that name it.
@immutable
class ContainerRowCommand {
  const ContainerRowCommand({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.starts = false,
  });

  final IconData icon;

  /// `Stop immich`: the verb and the thing, because the button is read on its
  /// own.
  final String tooltip;

  final VoidCallback onPressed;

  /// A start wears the green its result will have; the rest interrupt
  /// something and stay in ink.
  final bool starts;
}

/// A stack or a container in a list: its state as a tinted picture, its name,
/// one line of what it is doing, and the command that changes it.
///
/// The row of Unraid's containers, shared by the four managers' two lists and
/// by the stack's page. It speaks one sentence and the button another.
class ContainerRecordTile extends StatelessWidget {
  const ContainerRecordTile({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    required this.detail,
    required this.hint,
    required this.onTap,
    this.updateAvailable = false,
    this.command,
    this.underway,
  });

  final IconData icon;
  final StatusTone tone;
  final String title;
  final String detail;

  /// Where the tap leads, said after the sentence.
  final String hint;
  final VoidCallback onTap;

  final bool updateAvailable;

  final ContainerRowCommand? command;

  /// The command under way (`Stopping`): it takes the place of the state, in
  /// the blue of something on its way, and the button waits for it.
  final String? underway;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final underway = this.underway;
    final shownTone = underway == null ? tone : StatusTone.info;
    final line = underway ?? detail;
    final color = statusToneColor(
      colorScheme,
      shownTone,
      surface: colorScheme.surface,
    );
    final command = this.command;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      button: true,
      label: [title, line, if (updateAvailable) 'update available'].join(', '),
      hint: hint,
      onTap: onTap,
      child: _Plate(
        onTap: onTap,
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 34,
                height: 34,
                decoration: ShapeDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: RoundedSuperellipseBorder(
                    borderRadius: AppRadius.borderRadiusChip,
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: DesignTokens.sizeIcon, color: color),
              ),
            ),
            const SizedBox(width: AppSpacing.row),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: theme.textTheme.bodyMedium!.weight(
                              FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (updateAvailable) ...[
                          const SizedBox(width: AppSpacing.s),
                          const UpdateBadge(),
                        ],
                      ],
                    ),
                    Text(
                      line,
                      // A stop somebody chose says so in the ordinary voice;
                      // the rest wear their tone, as Unraid's rows do.
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: shownTone == StatusTone.neutral
                            ? colorScheme.onSurfaceVariant
                            : color,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
            if (command != null)
              IconButton(
                tooltip: command.tooltip,
                visualDensity: VisualDensity.standard,
                onPressed: underway == null ? command.onPressed : null,
                icon: Icon(
                  command.icon,
                  size: DesignTokens.sizeIcon,
                  fill: command.starts ? 1 : 0,
                  color: command.starts && underway == null
                      ? statusToneColor(colorScheme, StatusTone.success)
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The outlined plate Unraid's and Dockge's rows sit on.
///
/// Not `AppCard`: its tap brings a semantics node of its own, and this row's
/// node is the one above, which leaves the button beside it readable.
class _Plate extends StatelessWidget {
  const _Plate({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final shape = RoundedSuperellipseBorder(
      borderRadius: AppRadius.borderRadiusControl,
      side: BorderSide(color: colorScheme.outlineVariant),
    );
    return Material(
      color: colorScheme.surface,
      shape: shape,
      child: InkWell(
        customBorder: shape,
        excludeFromSemantics: true,
        onTap: onTap,
        // The height of a row with its button, so the ones without line up.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.l,
              vertical: AppSpacing.m,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
