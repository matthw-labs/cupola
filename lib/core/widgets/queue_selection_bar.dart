import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';

/// The bar that stands up while rows of a download queue are selected: the
/// count and Cancel, then the actions, each a glyph over the word that names it.
///
/// **One bar, both torrent clients.** It was qBittorrent's alone until
/// Transmission grew a selection, and a second copy is exactly how the two would
/// have drifted: the words, the reflow at a large reading size and the 44pt
/// targets below are one implementation.
///
/// On a phone it is two rows: the count on the left and Cancel on the right,
/// then the actions in equal cells. The words are the point: they used to be a
/// resume button and three icon-only buttons, so the bar only said what two of
/// its actions did, and at a large reading size the row ran out of room.
///
/// A wide frame keeps the one-row arrangement it had, on a measure rather than
/// on the platform ([_usesOneRow]): the width and the reader's text size decide
/// when it is roomy enough, and the action cells take bounded widths there so a
/// long word wraps instead of pushing the row out of the window.
class QueueSelectionBar extends StatelessWidget {
  const QueueSelectionBar({
    super.key,
    required this.count,
    required this.cancelKey,
    required this.onCancel,
    required this.actions,
  });

  /// How many rows are selected; the bar draws nothing at zero.
  final int count;

  /// The key the tests and the layout address Cancel by.
  final Key cancelKey;

  final VoidCallback onCancel;

  /// One [QueueSelectionAction] per thing that can be done to the selection.
  final List<Widget> actions;

  /// The narrowest cell that keeps the longest action word whole at the default
  /// reading size. Scaled by the reader's text size in [columnsFor].
  static const double _minActionCellWidth = 60;

  /// The width at which the one-row arrangement still leaves every label its
  /// air at the default reading size. Scaled by the reader's text size too.
  static const double _oneRowMinWidth = 560;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;

    return Material(
      elevation: 8,
      color: colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          // Lift the bar above the floating bottom nav bar so its controls are
          // never covered by it; the bar grows with the reading size.
          padding: EdgeInsets.only(
            left: AppSpacing.gutter,
            right: AppSpacing.gutter,
            top: AppSpacing.m,
            bottom:
                AppSpacing.m + FloatingNavBarMetrics.totalHeightFor(context),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (_usesOneRow(context, constraints.maxWidth)) {
                return _oneRow(context);
              }
              return _twoRows(context, constraints.maxWidth);
            },
          ),
        ),
      ),
    );
  }

  /// The phone's arrangement: what is selected on one row, what can be done to
  /// it under it, in equal cells. The cells drop to fewer (and then one) as the
  /// words grow, rather than shrinking a word until it cannot be read.
  Widget _twoRows(BuildContext context, double width) {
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
        const SizedBox(height: AppSpacing.m),
        _actionGrid(
          actions,
          columnsFor(actions.length, _cellOf(context), width),
        ),
      ],
    );
  }

  /// The roomy arrangement: Cancel, the count and the actions on one row.
  ///
  /// The action cells are flexible, so a label that no longer fits its share
  /// wraps instead of pushing the row past the window. Cancel and the count
  /// keep their own width, because each is a short fixed phrase and squeezing
  /// them would make the way out of the selection the first thing to break.
  Widget _oneRow(BuildContext context) {
    return Row(
      children: [
        _cancelButton(context),
        const SizedBox(width: AppSpacing.gutter),
        Text(
          '$count selected',
          style: Theme.of(context).textTheme.bodySmall!.tabular,
        ),
        const SizedBox(width: AppSpacing.l),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.xs),
                Flexible(child: actions[i]),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _cancelButton(BuildContext context) {
    return TextButton(
      key: cancelKey,
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.l,
          vertical: AppSpacing.xs,
        ),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onCancel,
      child: const Text('Cancel'),
    );
  }

  static double _cellOf(BuildContext context) =>
      _minActionCellWidth * _textScale(context);

  /// The widest arrangement that divides [count] evenly while the longest word
  /// still fits whole, then fewer cells, then one.
  ///
  /// A label is never ellipsised: an action whose word is cut off no longer says
  /// what it does. Every count this bar is given divides evenly by its result,
  /// so no row needs a placeholder cell to keep its widths.
  static int columnsFor(int count, double cell, double width) {
    for (var columns = math.min(count, 4); columns > 1; columns--) {
      if (count % columns != 0) continue;
      if (width >= cell * columns + AppSpacing.m * (columns - 1)) {
        return columns;
      }
    }
    return 1;
  }

  /// Whether the one-row arrangement still has room for its fixed parts and
  /// the action cells.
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
          if (start > 0) const SizedBox(height: AppSpacing.m),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var column = 0; column < columns; column++) ...[
                  if (column > 0) const SizedBox(width: AppSpacing.m),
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

/// One action of a [QueueSelectionBar]: a glyph over the word that names it.
///
/// The word is also the button's accessible name, so an action is never a
/// glyph with a tooltip a screen reader has to discover.
class QueueSelectionAction extends StatelessWidget {
  /// The key the tests and the layout address this action by: it sits on the
  /// button itself, so a box read is the tappable target and not a wrapper.
  final Key buttonKey;
  final IconData icon;
  final String label;
  final String? semanticLabel;
  final bool filled;
  final VoidCallback onPressed;

  const QueueSelectionAction({
    super.key,
    required this.buttonKey,
    required this.icon,
    required this.label,
    this.semanticLabel,
    this.filled = false,
    required this.onPressed,
  });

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
          horizontal: AppSpacing.m,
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
            const SizedBox(height: AppSpacing.x2s),
            Text(label, style: AppType.label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
