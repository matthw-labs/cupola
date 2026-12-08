import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';

/// A compact label/value row for detail screens. [value] falls back to `—`.
class TrueNasInfoRow extends StatelessWidget {
  final String label;
  final String? value;
  final Color? valueColor;

  /// What a screen reader says for the value, when the figure alone does not
  /// say enough (a hot temperature names its limit). Null speaks the value.
  final String? valueSemanticsLabel;

  /// The value is a machine string (a user or group name, a path) and sets in
  /// the mono face, exactly as the server holds it. Figures never do.
  final bool machine;

  const TrueNasInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.valueSemanticsLabel,
    this.machine = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              value?.isNotEmpty == true ? value! : '—',
              semanticsLabel: valueSemanticsLabel,
              // This one row carries most of TrueNAS' readouts: capacity,
              // free, used %, uptime, temperatures, so the digits are locked
              // to a single advance width here rather than at each call site.
              style: machine
                  ? _machineValue(theme, valueColor)
                  : _figureValue(theme, valueColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// A machine string in the mono face: a name or a path as the server holds it.
TextStyle _machineValue(ThemeData theme, Color? color) {
  final base = theme.textTheme.bodyMedium!.weight(FontWeight.w600);
  return base.mono.copyWith(color: color);
}

/// A figure in the text face, its digits locked to one advance width.
TextStyle _figureValue(ThemeData theme, Color? color) {
  final base = theme.textTheme.bodyMedium!.weight(FontWeight.w600);
  return base.tabular.copyWith(color: color);
}
