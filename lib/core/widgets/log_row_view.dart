import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/core/widgets/status_badge.dart';

/// One row of a container's log: a day heading, or a line with its time.
///
/// The log reads the same on every server that sends one: TrueNAS's app logs
/// and the four container managers draw their rows with this.
class LogRowView extends StatelessWidget {
  const LogRowView(this.row, {super.key});

  final LogRow row;

  @override
  Widget build(BuildContext context) => switch (row) {
    LogDayRow(:final label) => _DayHeading(label: label),
    LogLineRow(:final line) => _Line(line: line),
  };
}

/// A day heading in the log: dim, small, above the lines of that day.
class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.m, bottom: AppSpacing.xs),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: CupolaThemeColors.of(context).dimText,
        ),
      ),
    );
  }
}

/// `21:15:33 text`, the time dim and the text in amber when the line says it
/// is a warning or an error.
class _Line extends StatelessWidget {
  const _Line({required this.line});

  final LogLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.labelSmall!.mono;
    final timestamp = line.timestamp;
    final text = line.flagged
        ? statusToneColor(theme.colorScheme, StatusTone.warning)
        : theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2s),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: timestamp == null
                  ? '—'
                  : formatClockTimeWithSeconds(timestamp),
              style: small.copyWith(
                color: CupolaThemeColors.of(context).dimText,
              ),
            ),
            const TextSpan(text: ' '),
            TextSpan(
              text: line.text,
              style: small.weight(FontWeight.w400).copyWith(color: text),
            ),
          ],
        ),
      ),
    );
  }
}
