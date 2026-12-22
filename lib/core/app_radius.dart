import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';

/// Corner radii: the radius names the object.
///
/// [thumb] · [chip] · [poster] · [control] · [button] · [field] · [door] ·
/// [group] · [slab] · [sheet] · [pill], and for small objects [hair], [xs]
/// and [plate]. The older ladder (`sm`, `md`, `lg`, `xl`, `full`) was retired:
/// each of its steps stood for one of these objects. Corners are drawn
/// continuous (`RoundedSuperellipseBorder`) wherever a shape takes an
/// `OutlinedBorder`.
class AppRadius {
  AppRadius._();

  /// 0dp - No rounding (full-bleed backdrops).
  static const double none = DesignTokens.radiusNone;

  /// 3dp - Small-object geometry: a 3dp tag.
  static const double hair = DesignTokens.radiusHair;

  /// 4dp - Subtle curves; progress tracks.
  static const double xs = DesignTokens.radiusXs;

  /// 8dp - A row thumbnail (36×54), a checkbox, a small badge.
  static const double thumb = DesignTokens.radiusThumb;

  /// 10dp - Small-object geometry: an inner plate, a row's leading tile.
  static const double plate = DesignTokens.radiusPlate;

  /// 12dp - A chip's plate, a badge, a tile, a fault chip, a stale band.
  static const double chip = DesignTokens.radiusChip;

  /// 14dp - A poster.
  static const double poster = DesignTokens.radiusPoster;

  /// 14dp - A medium button, a card, a segmented track, a stepper, an icon
  /// button, a list tile.
  static const double control = DesignTokens.radiusControl;

  /// 16dp - A large button, a banner, a toast.
  static const double button = DesignTokens.radiusButton;

  /// 16dp - A text field and the search field.
  static const double field = DesignTokens.radiusField;

  /// 20dp - A door: Discover's entrances, tiles.
  static const double door = DesignTokens.radiusDoor;

  /// 22dp - Grouped rows (settings, record lists).
  static const double group = DesignTokens.radiusGroup;

  /// 18dp - A message in an issue thread (its speaker's corner is [xs]).
  static const double bubble = DesignTokens.radiusBubble;

  /// 26dp - A slab (a section) and a dialog.
  static const double slab = DesignTokens.radiusSlab;

  /// 30dp - A bottom sheet's top corners and the floating bar.
  static const double sheet = DesignTokens.radiusSheet;

  /// Fully rounded: chips, the selected tab, segment pills, metadata pills.
  /// Every pill is drawn at half its height, so this is larger than any pill
  /// it rounds.
  static const double pill = DesignTokens.radiusPill;

  // --- Pre-built BorderRadius ---

  /// BorderRadius for a progress track.
  static const BorderRadius borderRadiusXs = BorderRadius.all(
    Radius.circular(xs),
  );

  /// BorderRadius for a chip, a badge, a small object.
  static const BorderRadius borderRadiusChip = BorderRadius.all(
    Radius.circular(chip),
  );

  /// BorderRadius for a poster.
  static const BorderRadius borderRadiusPoster = BorderRadius.all(
    Radius.circular(poster),
  );

  /// BorderRadius for a control, a card, a list tile.
  static const BorderRadius borderRadiusControl = BorderRadius.all(
    Radius.circular(control),
  );

  /// BorderRadius for a large button, a banner.
  static const BorderRadius borderRadiusButton = BorderRadius.all(
    Radius.circular(button),
  );

  /// BorderRadius for a text field.
  static const BorderRadius borderRadiusField = BorderRadius.all(
    Radius.circular(field),
  );

  /// BorderRadius for a pill.
  static const BorderRadius borderRadiusPill = BorderRadius.all(
    Radius.circular(pill),
  );

  /// BorderRadius for a slab.
  static const BorderRadius borderRadiusSlab = BorderRadius.all(
    Radius.circular(slab),
  );
}
