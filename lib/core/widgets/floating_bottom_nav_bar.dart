import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_elevation.dart';
import 'package:cupola/core/app_breakpoints.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/front_room.dart';
import 'package:cupola/core/widgets/status_badge.dart' show statusToneColor;

/// A destination for the [FloatingBottomNavBar].
class FloatingNavDestination {
  /// The icon to display when this destination is not selected.
  final IconData icon;

  /// The icon to display when this destination is selected.
  final IconData selectedIcon;

  /// The desktop rail's glyph, where it differs from [icon]. Null elsewhere.
  final IconData? railIcon;

  /// The label for this destination.
  final String label;

  /// Count of things waiting on this destination, or zero for none.
  ///
  /// Painted in its [badgeTone] (`W-counts`): amber when something needs the
  /// person, blue when only answers and finished work wait; a destination
  /// with nothing waiting has no mark at all, so the colour only ever says
  /// what the number counts. Without a tone it is the ink disc.
  final int badgeCount;

  /// The count's tone: [StatusTone.warning] or [StatusTone.info]; null for
  /// the ink disc.
  final StatusTone? badgeTone;

  /// The count is the least there is: it prints `5+`.
  final bool badgeFloor;

  /// Spoken alongside the label, because a number drawn on an icon is invisible
  /// to a screen reader.
  final String? badgeSemanticLabel;

  /// Actions a screen reader offers on this destination beside activating it.
  ///
  /// The accessible door to something the bar otherwise reaches only by a
  /// gesture: the shell hangs the Portal here, since a drag is exactly what a
  /// screen reader cannot perform. Null for none. Only the bar reads it: the
  /// rails have no gesture to stand in for.
  final Map<CustomSemanticsAction, VoidCallback>? customSemanticsActions;

  const FloatingNavDestination({
    required this.icon,
    required this.selectedIcon,
    this.railIcon,
    required this.label,
    this.badgeCount = 0,
    this.badgeTone,
    this.badgeFloor = false,
    this.badgeSemanticLabel,
    this.customSemanticsActions,
  });

  /// What the badge prints: the count, `5+` when that is the least there is,
  /// or `9+` past nine.
  ///
  /// One rule for every surface that draws [badgeCount]: the phone's bar and
  /// the desktop rail, because both badges sit on a 20pt glyph, and a third
  /// digit is wider than the glyph it annotates.
  String get badgeLabel => badgeCount > 9
      ? '9+'
      : badgeFloor
      ? '$badgeCount+'
      : '$badgeCount';
}

/// Constants for FloatingBottomNavBar dimensions.
///
/// Use [FloatingNavBarMetrics.getScrollViewBottomPadding] to calculate content
/// padding: the bar grows with the reading size, so a fixed constant would leave
/// the last row of a list under the bar at large text scales.
class FloatingNavBarMetrics {
  FloatingNavBarMetrics._();

  /// Height of the nav bar at the default reading size: `size.tabbar`.
  static const double barHeight = DesignTokens.sizeTabbar;

  /// Top padding above the nav bar.
  static const double topPadding = AppSpacing.m; // 8dp

  /// Bottom padding below the nav bar (excluding safe area).
  static const double bottomPadding = AppSpacing.xs;

  /// Inset between the glass surface edge and the pill.
  static const double surfacePadding = 5.0;

  /// Total height at the default reading size, excluding safe area.
  ///
  /// Prefer [totalHeightFor], which accounts for the user's text scale.
  static const double totalHeight = barHeight + topPadding + bottomPadding;

  /// Upper bound applied to the user's text scale inside the bar.
  ///
  /// The nav bar is compact chrome sitting over content: letting its label grow
  /// without limit pushes the bar over half the screen, and ignoring the
  /// preference outright is hostile. Growing up to this factor keeps the label
  /// legible while the bar stays a bar: the same compromise the system tab bar
  /// makes.
  static const double maxTextScaleFactor = 1.3;

  /// The text scale actually used to lay the bar out.
  static TextScaler effectiveTextScaler(BuildContext context) =>
      _clamp(MediaQuery.textScalerOf(context));

  static TextScaler _clamp(TextScaler scaler) =>
      scaler.clamp(maxScaleFactor: maxTextScaleFactor);

  /// Height of the bar at the current reading size.
  ///
  /// Derived from what is inside it (a glyph over its name, with air above
  /// and below inside the pill), so a column can never overflow the surface.
  static double barHeightFor(BuildContext context) {
    final content = _NavBarItem.contentHeightFor(
      effectiveTextScaler(context),
      _NavBarItem.labelStyleOf(context),
    );
    final needed = content + (AppSpacing.xs + surfacePadding) * 2;
    return needed > barHeight ? needed : barHeight;
  }

  /// Total height at the current reading size, excluding safe area.
  static double totalHeightFor(BuildContext context) =>
      barHeightFor(context) + topPadding + bottomPadding;

  /// The bottom padding a page's scroll view needs to end above the bar,
  /// with [AppSpacing.gutter] of air between its last row and the glass.
  ///
  /// The shell lays every page under the bar with `Scaffold(extendBody:
  /// true)`, and that Scaffold already hands its body the bar's height and the
  /// home indicator in `MediaQuery.padding.bottom`: the bar is in it once, and
  /// adding [totalHeightFor] again left every page a bar's height short of it
  /// (74pt, measured on a phone, 11/10). A page pushed over the shell has no
  /// bar, and the same reading gives it the home indicator alone.
  /// `test/core/widgets/bar_clearance_sweep_test.dart` reads the pages.
  static double getScrollViewBottomPadding(BuildContext context) {
    // No bar, no clearance. A desktop window navigates from the rail and the
    // deck, so reserving room at the foot of every scroll view would leave one
    // dead strip along the bottom of all 73 screens, and this one helper is
    // where all of them ask, which is why the answer belongs here rather than
    // in 50 build methods.
    if (AppBreakpoints.isDesktopShell(context)) return 0;

    // `paddingOf`, not `of`: this helper is called from ~50 `build` methods, and
    // an unscoped `MediaQuery.of` subscribes every one of them to *any*
    // MediaQueryData change, including `viewInsets`, which animates every frame
    // the soft keyboard opens or closes. The padding aspect changes only on a
    // real safe-area change (rotation, notch) and when the bar comes or goes.
    return MediaQuery.paddingOf(context).bottom + AppSpacing.gutter;
  }
}

/// A custom floating bottom navigation bar with rounded corners and glass styling.
///
/// Features:
/// - Floating design with margins on all sides
/// - As wide as the page up to [DesignTokens.sizeTabbarMax] (a large phone's
///   440), centred beyond it: a stadium, four columns of one width, each
///   destination its glyph over its name, the lit one a pill filling its
///   column, monochrome: the room's strong fill under the primary ink
/// - Elastic drag animation (rubber band effect)
/// - Glass surface: a semi-opaque tint, deliberately NOT a backdrop blur.
///   With `extendBody: true` every screen scrolls under this bar, so a
///   [BackdropFilter] here re-blurred the whole backdrop on every scroll
///   frame, measured on device at 15–25ms of raster per frame, half the
///   scroll budget gone. Same rule, same reason as [GlassAppBar].
///
/// Example usage:
/// ```dart
/// FloatingBottomNavBar(
///   selectedIndex: 0,
///   onDestinationSelected: (index) => print('Selected: $index'),
///   destinations: [
///     FloatingNavDestination(
///       icon: Symbols.home_rounded,
///       selectedIcon: Symbols.home_rounded,
///       label: 'Home',
///     ),
///   ],
/// )
/// ```
/// Contract through which the shell takes over the bar's VERTICAL drag (the
/// Portal trigger) while the bar keeps its horizontal rubber band to itself.
///
/// Lives here rather than in the shell feature so `core/widgets` never depends
/// on a feature: the bar knows this contract, never the Portal.
abstract class FloatingNavBarVerticalDragDelegate {
  /// Current lift to apply to the bar (pt, positive = raised).
  ValueListenable<double> get verticalLift;

  void onBarDragStart(double globalY);
  void onBarDragDelta(double dy);
  void onBarDragEnd(double velocityY);
}

class FloatingBottomNavBar extends StatefulWidget {
  /// The index of the currently selected destination.
  final int selectedIndex;

  /// Called when one of the destinations is selected.
  final ValueChanged<int> onDestinationSelected;

  /// The list of destinations to display.
  final List<FloatingNavDestination> destinations;

  /// When set, the vertical axis of the pan belongs to the delegate (the
  /// Portal) and the bar's own elastic runs horizontally only. With `null`
  /// the bar behaves exactly as it always has.
  final FloatingNavBarVerticalDragDelegate? verticalDragDelegate;

  const FloatingBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.destinations,
    this.verticalDragDelegate,
  });

  @override
  State<FloatingBottomNavBar> createState() => _FloatingBottomNavBarState();
}

class _FloatingBottomNavBarState extends State<FloatingBottomNavBar>
    with TickerProviderStateMixin {
  /// Current drag offset from original position.
  Offset _dragOffset = Offset.zero;

  /// The spring-back, one controller per axis. Unbounded: a spring released
  /// with speed may carry past its rest point, and a bounded controller would
  /// clamp that overshoot away.
  late AnimationController _springX;
  late AnimationController _springY;

  /// Bumped by every release and every new drag. A spring that finishes
  /// without being superseded lands the bar at rest; one that was stopped by a
  /// new drag does not.
  int _releaseToken = 0;

  /// Whether a release spring is driving the offset: the drag transform then
  /// reads the controllers, and a drag reads [_dragOffset] instead.
  bool _springing = false;

  // === Elastic drag physics parameters ===

  /// Maximum allowed drag distance in any direction.
  static const double _maxDragDistance = 15.0;

  /// Base resistance factor (lower = more rigid).
  static const double _baseResistance = 0.15;

  /// Controls how quickly resistance increases with distance.
  static const double _resistanceFalloff = 30.0;

  @override
  void initState() {
    super.initState();
    _springX = AnimationController.unbounded(vsync: this);
    _springY = AnimationController.unbounded(vsync: this);
  }

  @override
  void dispose() {
    _springX.dispose();
    _springY.dispose();
    super.dispose();
  }

  /// The resistance a drag meets at [currentOffset]. Resistance increases as
  /// the offset grows, creating a "rubber band" feel.
  double _resistanceAt(double currentOffset) =>
      _baseResistance / (1 + (currentOffset.abs() / _resistanceFalloff));

  /// Applies elastic resistance to drag delta.
  double _applyElasticResistance(double delta, double currentOffset) =>
      delta * _resistanceAt(currentOffset);

  /// Stops any spring and makes its completion a no-op.
  ///
  /// `canceled: false`: a superseded spring completes normally and the token
  /// check in [_releaseSpring] does the guarding, instead of completing with
  /// a `TickerCanceled` nobody is listening for.
  void _stopSpring() {
    _releaseToken++;
    // The spring no longer ticks the offset, so a new drag (or release) takes
    // over from where the spring stood, not from where it started.
    if (_springing) _dragOffset = Offset(_springX.value, _springY.value);
    _springing = false;
    _springX.stop(canceled: false);
    _springY.stop(canceled: false);
  }

  /// Springs the bar back to rest from the speed it was let go at.
  ///
  /// The pointer's speed is turned into the bar's: while the drag was elastic
  /// the bar moved by the pointer's delta times the resistance at its offset,
  /// so the release carries that same ratio. Vertically the bar is the
  /// delegate's when one is attached, so its axis stays at rest.
  void _releaseSpring(Offset pointerVelocity) {
    _stopSpring();
    final token = _releaseToken;
    final start = _dragOffset;
    final vertical = widget.verticalDragDelegate == null;
    final velocityX = pointerVelocity.dx * _resistanceAt(start.dx);
    final velocityY = vertical
        ? pointerVelocity.dy * _resistanceAt(start.dy)
        : 0.0;
    _springing = true;
    _springX.value = start.dx;
    _springY.value = start.dy;
    Future.wait<void>([
          _springX.animateWith(
            SpringSimulation(
              AppAnimation.releaseSpring,
              start.dx,
              0,
              velocityX,
            ),
          ),
          _springY.animateWith(
            SpringSimulation(
              AppAnimation.releaseSpring,
              start.dy,
              0,
              velocityY,
            ),
          ),
        ])
        .then((_) {
          // A spring that finished on its own rests exactly at zero, not within
          // its tolerance of it.
          if (mounted && token == _releaseToken) {
            setState(() {
              _springing = false;
              _dragOffset = Offset.zero;
            });
          }
        })
        // A spring cut short by disposal still completes with an error, and
        // there is nobody left to answer it.
        .onError((_, _) {});
  }

  void _onPanStart(DragStartDetails details) {
    widget.verticalDragDelegate?.onBarDragStart(details.globalPosition.dy);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    // A new drag takes the bar back from any running spring.
    _stopSpring();

    final delegate = widget.verticalDragDelegate;
    setState(() {
      // Apply elastic resistance; the vertical axis is the delegate's when one
      // is attached (the Portal's prelude replaces the aesthetic dy elastic).
      final dx = _applyElasticResistance(details.delta.dx, _dragOffset.dx);
      final dy = delegate == null
          ? _applyElasticResistance(details.delta.dy, _dragOffset.dy)
          : 0.0;

      _dragOffset += Offset(dx, dy);

      // Clamp to maximum drag distance
      _dragOffset = Offset(
        _dragOffset.dx.clamp(-_maxDragDistance, _maxDragDistance),
        _dragOffset.dy.clamp(-_maxDragDistance, _maxDragDistance),
      );
    });
    delegate?.onBarDragDelta(details.delta.dy);
  }

  void _onPanEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond;
    if (MediaQuery.disableAnimationsOf(context)) {
      // Reduce Motion: back at rest at once, no spring.
      _stopSpring();
      setState(() => _dragOffset = Offset.zero);
    } else {
      _releaseSpring(velocity);
    }
    widget.verticalDragDelegate?.onBarDragEnd(velocity.dy);
  }

  void _handleDestinationTap(int index) {
    // No haptic here: the shell fires one selection click for every tap, and it
    // is the only call site that covers both this bar and the wide-window rail.
    // Firing here as well buzzed twice on a tab change.
    widget.onDestinationSelected(index);
  }

  /// The drag translate. Only this transform rebuilds while a spring or a
  /// delegate lift moves: the bar itself is the builder's cached child, so a
  /// spring tick does not rebuild the surface and its destinations. With a
  /// vertical delegate attached the lift comes from it; the offset is the
  /// spring's while one runs, the drag's otherwise.
  Widget _dragTransform({required Widget child}) {
    final delegate = widget.verticalDragDelegate;
    final listenable = delegate == null
        ? Listenable.merge([_springX, _springY])
        : Listenable.merge([delegate.verticalLift, _springX, _springY]);
    return ListenableBuilder(
      listenable: listenable,
      child: child,
      builder: (context, inner) {
        final base = _springing
            ? Offset(_springX.value, _springY.value)
            : _dragOffset;
        return Transform.translate(
          key: const ValueKey('floating-nav-drag-transform'),
          offset: Offset(
            base.dx,
            delegate == null ? base.dy : base.dy - delegate.verticalLift.value,
          ),
          child: inner!,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // Aspect-scoped for the same reason as
    // [FloatingNavBarMetrics.getScrollViewBottomPadding]: the bar is on screen
    // on every tab, so an unscoped subscription rebuilds it on every keyboard
    // frame.
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final count = widget.destinations.length;
    final selected = widget.selectedIndex >= 0 && widget.selectedIndex < count
        ? widget.selectedIndex
        : null;

    return GestureDetector(
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      // Only where the bar is drawn: the content scrolls under the slot
      // (`extendBody`), so an opaque slot ate every tap in its margins.
      behavior: HitTestBehavior.deferToChild,
      child: Padding(
        // Outer padding to make it float
        padding: EdgeInsets.only(
          left: AppSpacing.gutter,
          right: AppSpacing.gutter,
          bottom: bottomPadding + FloatingNavBarMetrics.bottomPadding,
          top: FloatingNavBarMetrics.topPadding,
        ),
        // Centred and capped: on a wider page the bar stops at a large
        // phone's width instead of stretching into a toolbar. `heightFactor`
        // keeps the centring from taking the whole slot's height.
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: DesignTokens.sizeTabbarMax,
            ),
            child: _dragTransform(
              child: FloatingBarSurface(
                surfaceKey: const ValueKey('floating-nav-surface'),
                builder: (context, pill) => LayoutBuilder(
                  builder: (context, constraints) {
                    // Four columns of one width: every destination says its
                    // name, and the lit one is the pill that fills its column.
                    final column = count == 0
                        ? 0.0
                        : constraints.maxWidth / count;
                    return Stack(
                      children: [
                        if (selected != null)
                          AnimatedPositioned(
                            duration: AppAnimation.durationSm,
                            curve: AppAnimation.emphasizedCurve,
                            left: column * selected,
                            top: 0,
                            width: column,
                            height: constraints.maxHeight,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                key: const ValueKey('floating-nav-indicator'),
                                // The room's strong fill, tinted by the light
                                // of the room in front, and no edge: the pill
                                // says "you are here" and nothing about which
                                // section "here" is.
                                decoration: ShapeDecoration(
                                  color: pill,
                                  shape: RoundedSuperellipseBorder(
                                    borderRadius: AppRadius.borderRadiusPill,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            for (var index = 0; index < count; index++)
                              Expanded(
                                child: _NavBarItem(
                                  destination: widget.destinations[index],
                                  isSelected: index == selected,
                                  index: index,
                                  destinationCount: count,
                                  onTap: () => _handleDestinationTap(index),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The glass the floating bars are made of: a stadium of the room's glass
/// with the light of the room in front on its top, [FloatingNavBarMetrics.barHeightFor]
/// tall, with [FloatingNavBarMetrics.surfacePadding] between its edge and what
/// it holds.
///
/// One surface for the navigation bar and the library's selection bar, so the
/// one that takes the other's place has its shape and its position, and a
/// change to the glass reaches both. [builder] is handed the pill's tint, the
/// light of the room in front ([RoomSheen]).
///
/// Glass is a semi-opaque tint, deliberately not a backdrop blur: see
/// [FloatingBottomNavBar].
class FloatingBarSurface extends StatelessWidget {
  const FloatingBarSurface({super.key, this.surfaceKey, required this.builder});

  /// The key of the surface itself, for a test to measure it.
  final Key? surfaceKey;

  final Widget Function(BuildContext context, Color pill) builder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final barHeight = FloatingNavBarMetrics.barHeightFor(context);
    final isDark = colorScheme.brightness == Brightness.dark;
    final glassColor =
        theme.extension<CupolaThemeColors>()?.glassSurface ??
        colorScheme.surfaceContainer.withValues(alpha: isDark ? 0.72 : 0.55);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : colorScheme.outline.withValues(alpha: 0.85);

    return DecoratedBox(
      decoration: ShapeDecoration(
        shadows: AppElevation.glass(colorScheme),
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusPill,
        ),
      ),
      child: ClipRSuperellipse(
        borderRadius: AppRadius.borderRadiusPill,
        // Lit enamel: a sheen of the room in front at its top, gone by
        // 70% of its height, and its pill tinted by the same light
        // ([RoomSheen]).
        child: RoomSheen(
          builder: (context, sheen, pill) => Container(
            key: surfaceKey,
            height: barHeight,
            decoration: ShapeDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  sheen.withValues(alpha: glassColor.a),
                  glassColor,
                ],
                stops: const [0, 0.7],
              ),
              shape: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusPill,
                side: BorderSide(color: borderColor),
              ),
            ),
            padding: const EdgeInsets.all(FloatingNavBarMetrics.surfacePadding),
            child: builder(context, pill),
          ),
        ),
      ),
    );
  }
}

class _NavBarItem extends StatelessWidget {
  /// The glyph, the rail's size: the two are one control on two devices.
  static const double iconSize = DesignTokens.sizeIcon;

  /// Between the glyph and its name.
  static const double labelGap = AppSpacing.x2s;

  /// How far a count badge reaches past the icon's right edge.
  static const double badgeOverhang = 6.0;

  final FloatingNavDestination destination;
  final bool isSelected;

  /// Zero-based position in the bar, announced as "Tab 2 of 4".
  final int index;
  final int destinationCount;

  final VoidCallback onTap;

  const _NavBarItem({
    required this.destination,
    required this.isSelected,
    required this.index,
    required this.destinationCount,
    required this.onTap,
  });

  /// A destination's name: `labelMedium`, a step heavier where lit, as the
  /// rail's names.
  static TextStyle labelStyleOf(BuildContext context, {bool lit = true}) =>
      Theme.of(
        context,
      ).textTheme.labelMedium!.weight(lit ? FontWeight.w600 : FontWeight.w500);

  /// Height of the glyph over its name at the current reading size.
  static double contentHeightFor(TextScaler scaler, TextStyle labelStyle) =>
      iconSize +
      labelGap +
      scaler.scale(labelStyle.fontSize ?? 12) * (labelStyle.height ?? 1.0);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final scaler = FloatingNavBarMetrics.effectiveTextScaler(context);

    // Monochrome: the selected icon and label are the primary ink on the
    // strong fill, the rest the secondary ink. Both are the room's own inks,
    // spaced for the surfaces they sit on, so there is no hue to walk and
    // nothing a section could make fail in daylight.
    final itemColor = isSelected
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant;

    // Rail parity: NavigationRail and NavigationBar both append this. '\n'
    // is the separator Flutter itself uses when merging labels, so the string
    // is byte-identical to Material's.
    final indexLabel = MaterialLocalizations.of(
      context,
    ).tabLabel(tabIndex: index + 1, tabCount: destinationCount);

    return Semantics(
      key: ValueKey('floating-nav-item-${destination.label.toLowerCase()}'),
      button: true,
      container: true,
      excludeSemantics: true,
      // The badge draws a number the screen reader cannot see, so the count
      // joins the spoken label rather than living only in the paint.
      label: destination.badgeSemanticLabel == null
          ? '${destination.label}\n$indexLabel'
          : '${destination.label}, ${destination.badgeSemanticLabel}\n$indexLabel',
      selected: isSelected,
      enabled: true,
      onTap: onTap,
      customSemanticsActions: destination.customSemanticsActions,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            NavBadgedIcon(
              count: destination.badgeCount,
              label: destination.badgeLabel,
              tone: destination.badgeTone,
              child: AnimatedSwitcher(
                duration: AppAnimation.durationSm,
                child: Icon(
                  isSelected ? destination.selectedIcon : destination.icon,
                  key: ValueKey(isSelected),
                  // The lit tab is the one filled glyph in the bar, a step
                  // heavier (brand book, Interface symbols).
                  fill: isSelected ? 1 : 0,
                  weight: isSelected ? 500 : 400,
                  color: itemColor,
                  size: iconSize,
                ),
              ),
            ),
            const SizedBox(height: labelGap),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.x2s),
              child: Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // Clamped scaler: the bar was measured with it.
                textScaler: scaler,
                style: labelStyleOf(
                  context,
                  lit: isSelected,
                ).copyWith(color: itemColor),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A count on a navigation icon: the phone's bar and the tablet's rail
/// draw the same one.
///
/// Deliberately ink rather than a status tone; see
/// [FloatingNavDestination.badgeCount]. Excluded from semantics because the
/// destination already speaks the count in its label; a second node would read
/// the number twice.
class NavBadgedIcon extends StatelessWidget {
  const NavBadgedIcon({
    super.key,
    required this.count,
    required this.label,
    required this.child,
    this.tone,
  });

  final int count;
  final String label;
  final Widget child;

  /// The disc's tone ([navBadgeColors]); null for the ink disc.
  final StatusTone? tone;

  /// The badge's height at the default reading size.
  static const double _minSize = 15.0;

  /// A collar in the bar's own ground, so the number stands off the glyph
  /// in either room.
  static const double _collarWidth = 2;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return child;
    final colorScheme = Theme.of(context).colorScheme;
    final colors = navBadgeColors(context, tone);
    return ExcludeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            top: -7,
            // Anchored by its left edge, so a wider count ("1+", "9+") grows
            // away from the glyph instead of over it: pinned by the right
            // edge it swallowed the whole pulse line of Activity.
            left:
                _NavBarItem.iconSize + _NavBarItem.badgeOverhang - _minSize + 5,
            child: Container(
              key: const ValueKey('floating-nav-badge'),
              // A floor, not a height: the numeral grows with the bar's own
              // clamped reading size, and a fixed 15pt box clipped it to an
              // unreadable sliver at 2x.
              constraints: const BoxConstraints(
                minWidth: _minSize,
                minHeight: _minSize,
              ),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: colors.fill,
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  side: BorderSide(
                    color: colorScheme.surface,
                    width: _collarWidth,
                  ),
                ),
              ),
              child: Text(
                label,
                // The label's clamp, so the count grows with the reading size
                // exactly as far as the bar around it does, and no further.
                textScaler: FloatingNavBarMetrics.effectiveTextScaler(context),
                style: Theme.of(context).textTheme.labelSmall
                    ?.weight(FontWeight.w600)
                    .tabular
                    .copyWith(color: colors.ink, height: 1),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The fill and the numeral of a destination's count in [tone]: amber is the
/// fault's own fill and ink (`tone.amber.fill`, the amber remedy's); blue is
/// the info tone under the on-ink numeral; no tone is the ink disc, the ink
/// button's fill and label.
({Color fill, Color ink}) navBadgeColors(
  BuildContext context,
  StatusTone? tone,
) {
  final colorScheme = Theme.of(context).colorScheme;
  final room = CupolaRoom.of(context);
  return switch (tone) {
    StatusTone.warning => (fill: room.toneAmberFill, ink: room.toneAmberInk),
    StatusTone.info => (
      fill: statusToneColor(colorScheme, StatusTone.info),
      ink: room.onInk,
    ),
    _ => (fill: colorScheme.primary, ink: colorScheme.onPrimary),
  };
}
