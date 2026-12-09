import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';

/// A compact label/value row for Unraid's pushed pages, the shape TrueNAS's
/// disk, pool and instance pages draw.
///
/// Feature-local, like `TrueNasInfoRow` and for the same reason: it is the
/// readout shape of one service's detail pages, not a widget the rest of the
/// app shares. [value] falls back to `—`: a figure Unraid did not send is not
/// a zero, and a blank would read as one that failed to load.
class UnraidInfoRow extends StatelessWidget {
  const UnraidInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.machine = false,
  });

  final String label;

  /// The figure, or null when Unraid did not send it.
  final String? value;

  /// A figure that carries a tone (a temperature over the threshold, a
  /// reported error count).
  final Color? valueColor;

  /// The value is a machine string (a device path, a serial number) and sets
  /// in the mono face, exactly as the server holds it. Figures never do.
  final bool machine;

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
              style: theme.textTheme.bodySmall!.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              value?.isNotEmpty == true ? value! : '—',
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

/// A machine string in the mono face: a name, a path, a serial number as the
/// server holds it.
TextStyle _machineValue(ThemeData theme, Color? color) {
  final base = theme.textTheme.bodyMedium!.weight(FontWeight.w600);
  return base.mono.copyWith(color: color);
}

/// A figure in the text face, its digits locked to one advance width.
TextStyle _figureValue(ThemeData theme, Color? color) {
  final base = theme.textTheme.bodyMedium!.weight(FontWeight.w600);
  return base.tabular.copyWith(color: color);
}
