import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_identity.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/first_line_mark.dart';

/// Shows a release's notes in the app's own bottom sheet: the Home's
/// once-per-release offer and Settings › About both open it.
Future<void> showWhatsNewSheet(BuildContext context, List<String> lines) {
  return AppBottomSheet.show<void>(
    context: context,
    title: "What's new in $kAppRelease",
    icon: Symbols.auto_awesome_rounded,
    builder: (_) => WhatsNewBody(lines: lines),
  );
}

/// The lines and the Done button, inside the sheet. Public for the catalog.
class WhatsNewBody extends StatelessWidget {
  const WhatsNewBody({super.key, required this.lines});

  final List<String> lines;

  /// The smallest bullet, in logical pixels: at the default size, the dot.
  static const double _minDot = 5;

  /// Finds a line's bullet in tests.
  static const bulletKey = ValueKey<String>('whats-new-bullet');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
      color: colorScheme.onSurface,
    );
    // The dot follows the reading size: about a third of the scaled font,
    // never under [_minDot].
    final scaledFont = MediaQuery.textScalerOf(
      context,
    ).scale(style.fontSize ?? 14);
    final dot = scaledFont * 0.3 > _minDot ? scaledFont * 0.3 : _minDot;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Its own column, so the mark never takes the row's width. The
                // mark centres on the first line's letters (`FirstLineMark`).
                SizedBox(
                  width: dot,
                  child: FirstLineMark(
                    style: style,
                    child: DecoratedBox(
                      key: bulletKey,
                      decoration: BoxDecoration(
                        color: colorScheme.onSurfaceVariant,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox(width: dot, height: dot),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.m),
                Expanded(child: Text(line, style: style)),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.l),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
