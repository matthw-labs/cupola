import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';

/// A reusable popup menu for media search options.
///
/// Shows the mechanisms a row can offer: `Automatic search` (the service looks
/// by itself) and `Choose a release` (the sheet where the person picks one).
/// Used in Series and Music detail screens for season/album search menus, and
/// at the end of a Wanted row.
///
/// A mechanism the service does not have is left out rather than drawn dead:
/// Readarr has no interactive release search, so its Wanted rows offer the
/// automatic one alone. One mechanism is a button, not a menu of one: the tap
/// runs it, and its name is the tooltip and what a screen reader says. With
/// neither mechanism there is nothing to offer, and the menu draws nothing
/// rather than an icon that opens an empty popup.
class MediaSearchPopupMenu extends StatelessWidget {
  /// Callback when "Automatic search" is selected.
  final VoidCallback? onAutoSearch;

  /// Callback when "Choose a release" is selected.
  final VoidCallback? onInteractiveSearch;

  /// Whether to show a loading indicator instead of the menu.
  final bool isLoading;

  /// Optional custom icon. Defaults to [Symbols.search_rounded].
  final IconData icon;

  /// Optional icon size. Defaults to 20.
  final double iconSize;

  /// Optional tooltip. Defaults to "Search options".
  final String tooltip;

  const MediaSearchPopupMenu({
    super.key,
    this.onAutoSearch,
    this.onInteractiveSearch,
    this.isLoading = false,
    this.icon = Symbols.search_rounded,
    this.iconSize = DesignTokens.sizeIcon,
    this.tooltip = 'Search options',
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return SizedBox(
        width: iconSize,
        height: iconSize,
        child: const CircularProgressIndicator(strokeWidth: 2),
      );
    }

    final auto = onAutoSearch;
    final interactive = onInteractiveSearch;
    if (auto == null && interactive == null) return const SizedBox.shrink();
    if ((auto == null) != (interactive == null)) {
      return IconButton(
        icon: Icon(icon, size: iconSize),
        tooltip: auto != null ? 'Automatic search' : 'Choose a release',
        onPressed: auto ?? interactive,
      );
    }

    return PopupMenuButton<String>(
      icon: Icon(icon, size: iconSize),
      tooltip: tooltip,
      onSelected: (value) {
        if (value == 'auto') onAutoSearch?.call();
        if (value == 'interactive') onInteractiveSearch?.call();
      },
      itemBuilder: (context) => [
        if (onAutoSearch != null)
          const PopupMenuItem(value: 'auto', child: Text('Automatic search')),
        if (onInteractiveSearch != null)
          const PopupMenuItem(
            value: 'interactive',
            child: Text('Choose a release'),
          ),
      ],
    );
  }
}
