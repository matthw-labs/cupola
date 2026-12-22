import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';

/// The one back control of a page with a bar: a bare chevron in the bar's
/// leading slot, on every platform. A page without a bar (a full-bleed room)
/// draws its back as a plate instead (`MediaBackPlate`, `MediaDetailBackButton`).
///
/// Pops the route unless [onPressed] says otherwise. [tooltip] is what a screen
/// reader hears: `Back`, or `Back to <place>` where the destination is known.
class CupolaBackButton extends StatelessWidget {
  const CupolaBackButton({super.key, this.tooltip = 'Back', this.onPressed});

  /// What it does, for a screen reader.
  final String tooltip;

  /// Overrides the default `Navigator.maybePop`.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: const Icon(
      Symbols.chevron_left_rounded,
      opticalSize: DesignTokens.sizeIconL,
      size: DesignTokens.sizeIconL,
    ),
    onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
    style: IconButton.styleFrom(
      minimumSize: const Size.square(44),
      visualDensity: VisualDensity.standard,
    ),
  );
}
