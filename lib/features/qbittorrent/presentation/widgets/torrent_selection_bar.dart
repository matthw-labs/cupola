// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_actions.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_delete_dialog.dart';

/// The bar that stands up while torrents are selected.
///
/// On a phone it is two rows: the count on the left and Cancel on the right,
/// then the four things that can be done to the selection in equal cells, each
/// a glyph over its word. The words are the point: the actions used to be a
/// resume button and three icon-only buttons, so the bar only said what two of
/// its four actions did, and at a large reading size the row ran out of room.
///
/// A wide frame keeps the one-row arrangement it had, on a measure rather than
/// on the platform ([_usesOneRow]): the width and the reader's text size decide
/// when it is roomy enough, and the action cells take bounded widths there so a
/// long word wraps instead of pushing the row out of the window.
class TorrentSelectionBar extends ConsumerWidget {
  final VoidCallback onConfirmDelete;

  const TorrentSelectionBar({super.key, required this.onConfirmDelete});

  /// The narrowest cell that keeps the longest action word whole at the default
  /// reading size. Scaled by the reader's text size in [_columnsFor].
  static const double _minActionCellWidth = 60;

  /// The width at which the one-row arrangement still leaves every label its
  /// air at the default reading size. Scaled by the reader's text size too.
  static const double _oneRowMinWidth = 560;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedHashes = ref.watch(selectedTorrentHashesProvider);
    if (selectedHashes.isEmpty) return const SizedBox.shrink();

    final colorScheme = Theme.of(context).colorScheme;
    final actions = _actions(context, ref, selectedHashes);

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
                return _oneRow(context, ref, selectedHashes, actions);
              }
              return _twoRows(
                context,
                ref,
                selectedHashes,
                actions,
                constraints.maxWidth,
              );
            },
          ),
        ),
      ),
    );
  }

  /// The phone's arrangement: what is selected on one row, what can be done to
  /// it under it, in equal cells. The cells drop to two (and then one) as the
  /// words grow, rather than shrinking a word until it cannot be read.
  Widget _twoRows(
    BuildContext context,
    WidgetRef ref,
    Set<String> selectedHashes,
    List<Widget> actions,
    double width,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${selectedHashes.length} selected',
                style: Theme.of(context).textTheme.bodySmall!.tabular,
              ),
            ),
            _cancelButton(context, ref),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        _actionGrid(actions, _columnsFor(context, width)),
      ],
    );
  }

  /// The roomy arrangement: Cancel, the count and the four actions on one row.
  ///
  /// The action cells are flexible, so a label that no longer fits its share
  /// wraps instead of pushing the row past the window. Cancel and the count
  /// keep their own width, because each is a short fixed phrase and squeezing
  /// them would make the way out of the selection the first thing to break.
  Widget _oneRow(
    BuildContext context,
    WidgetRef ref,
    Set<String> selectedHashes,
    List<Widget> actions,
  ) {
    return Row(
      children: [
        _cancelButton(context, ref),
        const SizedBox(width: AppSpacing.lg),
        Text(
          '${selectedHashes.length} selected',
          style: Theme.of(context).textTheme.bodySmall!.tabular,
        ),
        const SizedBox(width: AppSpacing.md),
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

  Widget _cancelButton(BuildContext context, WidgetRef ref) {
    return TextButton(
      key: const ValueKey('torrent-selection-cancel'),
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
      onPressed: () {
        ref.read(selectedTorrentHashesProvider.notifier).state = {};
      },
      child: const Text('Cancel'),
    );
  }

  List<Widget> _actions(
    BuildContext context,
    WidgetRef ref,
    Set<String> selectedHashes,
  ) {
    final hashes = selectedHashes.toList();
    return [
      _TorrentSelectionAction(
        buttonKey: const ValueKey('torrent-selection-resume'),
        icon: Icons.play_arrow_rounded,
        label: 'Resume',
        onPressed: () => runTorrentAction(
          context,
          ref,
          action: (service) => service.resumeTorrents(hashes),
          successMessage: 'Resumed',
          failureMessage: 'Could not resume',
          invalidate: [torrentsProvider, allTorrentsProvider],
        ),
      ),
      _TorrentSelectionAction(
        buttonKey: const ValueKey('torrent-selection-force-resume'),
        icon: Icons.flash_on_rounded,
        label: 'Force resume',
        onPressed: () => runTorrentAction(
          context,
          ref,
          action: (service) => service.setForceStart(hashes, true),
          successMessage: 'Force started',
          failureMessage: 'Could not force resume the torrents',
          invalidate: [torrentsProvider, allTorrentsProvider],
        ),
      ),
      _TorrentSelectionAction(
        buttonKey: const ValueKey('torrent-selection-stop'),
        // See the detail screen's Stop: an action, not a fault.
        icon: Icons.pause_rounded,
        label: 'Stop',
        onPressed: () => runTorrentAction(
          context,
          ref,
          action: (service) => service.pauseTorrents(hashes),
          failureMessage: 'Could not stop the torrents',
          invalidate: [torrentsProvider, allTorrentsProvider],
        ),
      ),
      _TorrentSelectionAction(
        buttonKey: const ValueKey('torrent-selection-delete'),
        // Neutral like its neighbours: the confirmation carries the weight, in
        // words. The fill is the low-emphasis one every quiet action uses, not
        // a tone: red means unreachable and nothing else.
        icon: Icons.delete_outline_rounded,
        label: 'Delete torrents',
        semanticLabel: 'Delete selected torrents',
        filled: true,
        onPressed: onConfirmDelete,
      ),
    ];
  }

  /// Four equal cells while the longest word fits whole, then two, then one.
  ///
  /// A label is never ellipsised: an action whose word is cut off no longer
  /// says what it does. Reflowing the grid is how the bar stays readable at
  /// an accessibility size on a 320pt phone.
  static int _columnsFor(BuildContext context, double width) {
    final scale = _textScale(context);
    final cell = _minActionCellWidth * scale;
    if (width >= cell * 4 + AppSpacing.sm * 3) return 4;
    if (width >= cell * 2 + AppSpacing.sm) return 2;
    return 1;
  }

  /// Whether the one-row arrangement still has room for its fixed parts and
  /// four workable action cells.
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
  ///
  /// The four actions divide evenly by every column count this bar returns, so
  /// no row needs a placeholder cell to keep its widths.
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

/// One action of the selection bar: a glyph over the word that names it.
///
/// The word is also the button's accessible name, so an action is never a
/// glyph with a tooltip a screen reader has to discover.
class _TorrentSelectionAction extends StatelessWidget {
  /// The key the tests and the layout address this action by: it sits on the
  /// button itself, so a box read is the tappable target and not a wrapper.
  final Key buttonKey;
  final IconData icon;
  final String label;
  final String? semanticLabel;
  final bool filled;
  final VoidCallback onPressed;

  const _TorrentSelectionAction({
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

Future<bool> confirmDeleteTorrents(
  BuildContext context,
  WidgetRef ref,
  Set<String> hashes,
) async {
  final count = hashes.length;
  final result = await showTorrentDeleteDialog(
    context: context,
    title: count > 1 ? 'Delete $count torrents?' : 'Delete this torrent?',
    message: count > 1 ? 'They leave qBittorrent.' : 'It leaves qBittorrent.',
    multi: count > 1,
  );
  if (!result.confirmed) return false;
  if (!context.mounted) return false;

  final plural = count > 1 ? 's' : '';
  final ok = await runTorrentAction(
    context,
    ref,
    action: (service) => service.deleteTorrents(
      hashes.toList(),
      deleteFiles: result.deleteFiles,
    ),
    successMessage: result.deleteFiles
        ? 'Deleted $count torrent$plural and files'
        : 'Deleted $count torrent$plural',
    failureMessage: 'Could not delete',
    invalidate: [torrentsProvider, allTorrentsProvider],
  );
  if (ok) {
    ref.read(selectedTorrentHashesProvider.notifier).state = {};
  }
  return ok;
}
