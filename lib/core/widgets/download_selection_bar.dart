import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';

/// The bar that stands up while download rows are selected.
///
/// One shape for every download client: the count and Cancel on one line, then
/// the things that can be done to the selection in equal cells, each a glyph
/// over its word. The words are the point: an icon-only action does not say
/// what it does, and at a large reading size a row of icons runs out of room.
///
/// On a wide frame the count, Cancel and every action share one row, on a
/// measure rather than on the platform ([_usesOneRow]): the width and the
/// reader's text size decide when it is roomy enough, and the action cells take
/// bounded widths there so a long word wraps instead of pushing the row out of
/// the window.
///
/// A caller supplies the count, the way out and the actions; it never passes a
/// flag. qBittorrent's own `TorrentSelectionBar` is the same arrangement with
/// its four torrent actions, and is kept beside this one until that feature's
/// screen is next touched (the four commands are torrent-only).
class DownloadSelectionBar extends StatelessWidget {
  const DownloadSelectionBar({
    super.key,
    required this.count,
    required this.onCancel,
    required this.actions,
  });

  /// How many rows the selection holds. Zero draws nothing at all.
  final int count;

  final VoidCallback onCancel;

  /// Two to four actions. The grid reflows to a count that divides evenly, so
  /// no row ever needs a placeholder cell.
  final List<DownloadSelectionAction> actions;

  /// The narrowest cell that keeps the longest action word whole at the default
  /// reading size. Scaled by the reader's text size in [_columnsFor].
  static const double _minActionCellWidth = 60;

  /// The width at which the one-row arrangement still leaves every label its
  /// air at the default reading size. Scaled by the reader's text size too.
  static const double _oneRowMinWidth = 560;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final buttons = [for (final action in actions) action];

    return Material(
      elevation: 8,
      color: colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          // Lift the bar above the floating bottom nav bar so its controls are
          // never covered by it; the bar grows with the reading size.
          padding: EdgeInsets.only(
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            top: AppSpacing.sm,
            bottom:
                AppSpacing.sm + FloatingNavBarMetrics.totalHeightFor(context),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (_usesOneRow(context, constraints.maxWidth)) {
                return _oneRow(context, buttons);
              }
              return _twoRows(context, buttons, constraints.maxWidth);
            },
          ),
        ),
      ),
    );
  }

  /// The phone's arrangement: what is selected on one row, what can be done to
  /// it under it, in equal cells. The cells drop to two (and then one) as the
  /// words grow, rather than shrinking a word until it cannot be read.
  Widget _twoRows(BuildContext context, List<Widget> buttons, double width) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$count selected',
                style: Theme.of(context).textTheme.bodySmall!.tabular,
              ),
            ),
            _cancelButton(context),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionGrid(buttons, _columnsFor(context, width, buttons.length)),
      ],
    );
  }

  /// The roomy arrangement: Cancel, the count and every action on one row.
  ///
  /// The action cells are flexible, so a label that no longer fits its share
  /// wraps instead of pushing the row past the window. Cancel and the count
  /// keep their own width, because each is a short fixed phrase and squeezing
  /// them would make the way out of the selection the first thing to break.
  Widget _oneRow(BuildContext context, List<Widget> buttons) {
    return Row(
      children: [
        _cancelButton(context),
        const SizedBox(width: AppSpacing.lg),
        Text(
          '$count selected',
          style: Theme.of(context).textTheme.bodySmall!.tabular,
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.xs),
                Flexible(child: buttons[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _cancelButton(BuildContext context) {
    return TextButton(
      key: const ValueKey('download-selection-cancel'),
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onCancel,
      child: const Text('Cancel'),
    );
  }

  /// The widest count of equal cells that fits, from a count that divides the
  /// actions evenly, down to one.
  ///
  /// Four actions divide by four and by two; three divide by three and by one.
  /// A label is never ellipsised: an action whose word is cut off no longer
  /// says what it does. Reflowing the grid is how the bar stays readable at an
  /// accessibility size on a 320pt phone.
  static int _columnsFor(BuildContext context, double width, int actions) {
    final cell = _minActionCellWidth * _textScale(context);
    for (var columns = actions.clamp(1, 4); columns > 1; columns--) {
      if (actions % columns != 0) continue;
      if (width >= cell * columns + AppSpacing.sm * (columns - 1)) {
        return columns;
      }
    }
    return 1;
  }

  /// Whether the one-row arrangement still has room for its fixed parts and
  /// workable action cells.
  ///
  /// A constraint, not the platform: a wide window whose reader has enlarged
  /// text reflows, and a narrow one always does. The cells themselves are
  /// bounded by the layout, so a word that outgrows its share wraps.
  static bool _usesOneRow(BuildContext context, double width) =>
      width >= _oneRowMinWidth * _textScale(context);

  static double _textScale(BuildContext context) {
    final fontSize = AppType.label.fontSize!;
    return MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
  }

  /// Equal cells, `columns` to a row.
  static Widget _actionGrid(List<Widget> actions, int columns) {
    assert(actions.length % columns == 0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var start = 0; start < actions.length; start += columns) ...[
          if (start > 0) const SizedBox(height: AppSpacing.sm),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < columns; column++) ...[
                  if (column > 0) const SizedBox(width: AppSpacing.sm),
                  Expanded(child: actions[start + column]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// One action of a selection bar: a glyph over the word that names it.
///
/// The word is also the button's accessible name, so an action is never a
/// glyph with a tooltip a screen reader has to discover.
class DownloadSelectionAction extends StatelessWidget {
  const DownloadSelectionAction({
    super.key,
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.semanticLabel,
    this.filled = false,
  });

  /// The key the tests and the layout address this action by: it sits on the
  /// button itself, so a box read is the tappable target and not a wrapper.
  final Key buttonKey;
  final IconData icon;
  final String label;
  final String? semanticLabel;

  /// A low-emphasis fill for the action that ends the selection (Remove), never
  /// a tone: the confirmation carries the weight, in words.
  final bool filled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return TextButton(
      key: buttonKey,
      style: TextButton.styleFrom(
        foregroundColor: colorScheme.onSurface,
        backgroundColor: filled ? colorScheme.surfaceContainerHighest : null,
        alignment: Alignment.topCenter,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onPressed,
      child: Semantics(
        label: semanticLabel ?? label,
        excludeSemantics: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: DesignTokens.sizeIcon),
            const SizedBox(height: AppSpacing.xxs),
            Text(label, style: AppType.label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
