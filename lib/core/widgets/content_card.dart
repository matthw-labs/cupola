import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_elevation.dart';
import 'package:cupola/core/app_gradients.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/focus_ring.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/network/pinned_image_cache.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/side_pane_route.dart';
import 'package:cupola/core/widgets/artwork_decode.dart';
import 'package:cupola/core/widgets/poster_glow.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';

/// A card widget for displaying media content with cached images.
///
/// Designed to work seamlessly with Hero transitions and follows
/// Material Design 3 styling guidelines with Seerr-inspired colors.
class ContentCard extends StatelessWidget {
  /// URL of the image to display
  final String? imageUrl;

  /// Optional headers used when fetching protected images.
  final Map<String, String>? httpHeaders;

  /// Optional badge widget to display in the corner (e.g., status badge).
  final Widget? badge;

  /// Optional callback for tap gesture
  final VoidCallback? onTap;

  /// The name of what the card opens, spoken when the card itself is the
  /// button. Required with [onTap]. A card inside a tile that names it takes
  /// neither.
  final String? semanticLabel;

  /// The hero tag of the tile this poster belongs to: on a tablet, the poster
  /// whose title the pane shows wears a ring.
  final String? paneTag;

  /// The glyph on the plate when there is no artwork: what kind of thing the
  /// tile stands for. The film's clapper by default; a series, an album or a
  /// person passes its own, or it reads as a movie that lost its poster.
  final IconData fallbackIcon;

  const ContentCard({
    super.key,
    required this.imageUrl,
    this.httpHeaders,
    this.badge,
    this.onTap,
    this.semanticLabel,
    this.paneTag,
    this.fallbackIcon = Symbols.movie_rounded,
  }) : assert(
         onTap == null || semanticLabel != null,
         'A card that is tapped says what it opens: onTap comes with semanticLabel',
       ),
       _lit = false;

  /// A rail's poster: it glows with its own light once its picture is drawn
  /// ([PosterGlow]). For a rail's few, never a grid's hundreds.
  const ContentCard.lit({
    super.key,
    required this.imageUrl,
    this.httpHeaders,
    this.badge,
    this.onTap,
    this.semanticLabel,
    this.paneTag,
    this.fallbackIcon = Symbols.movie_rounded,
  }) : assert(
         onTap == null || semanticLabel != null,
         'A card that is tapped says what it opens: onTap comes with semanticLabel',
       ),
       _lit = true;

  final bool _lit;

  /// Reach of the badge's shadow radial, as a fraction of the card's shorter
  /// side (its width). Half the width is about the reach the old badge-sized
  /// box had on a phone grid tile, and below 1.0 the radial reaches zero before
  /// it meets any edge of the card, so it can never be cut off.
  static const double badgeGlowRadius = 0.5;

  @override
  Widget build(BuildContext context) {
    final public = _lit && httpHeaders == null && (imageUrl ?? '').isNotEmpty;
    if (!public) return _card(context, null, null);
    return PosterGlow(url: imageUrl, builder: _card);
  }

  Widget _card(BuildContext context, Color? light, VoidCallback? drawn) {
    final colorScheme = Theme.of(context).colorScheme;

    final face = _PosterPress(
      builder: (context, lifted, animate) => AnimatedContainer(
        duration: animate ? AppAnimation.hover : Duration.zero,
        curve: AppAnimation.standardCurve,
        // A poster glows with its light (brand book, `shadow.poster`; the lamp
        // until the light is derived). It cast the older `level2` shadow ink.
        // Under the pointer the light strengthens as the poster rises.
        decoration: ShapeDecoration(
          shadows: AppElevation.poster(
            colorScheme,
            light: light,
            lifted: lifted,
          ),
          shape: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: _face(context, colorScheme, drawn),
      ),
    );

    final tile = onTap == null
        ? face
        : PressableScale(
            onTap: onTap,
            semanticLabel: semanticLabel,
            child: face,
          );
    if (paneTag == null) return tile;
    return _PaneRing(tag: paneTag, radius: AppRadius.control, child: tile);
  }

  Widget _face(
    BuildContext context,
    ColorScheme colorScheme,
    VoidCallback? drawn,
  ) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Image
        _buildImage(drawn),

        // Shadow ink behind the badge, so it stays legible over bright
        // artwork. Painted across the whole card and fading to nothing
        // well inside it, never in a box the size of the badge: that box
        // clipped the radial while it was still a third of its strength,
        // which drew a hard-edged grey rectangle around the badge wherever
        // the ground was not dark artwork (a placeholder, a light poster).
        if (badge != null) ...[
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                key: const ValueKey('content-card-badge-glow'),
                decoration: BoxDecoration(
                  gradient: AppGradients.serviceGlow(
                    colorScheme.shadow,
                    radius: badgeGlowRadius,
                  ),
                ),
              ),
            ),
          ),
          // Held to the card's width, at its top right: a badge whose
          // word is longer than the poster is wide wraps inside it rather
          // than running off the card's other edge.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.m),
                child: badge!,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildImage(VoidCallback? drawn) {
    if (imageUrl == null || imageUrl!.isEmpty) {
      return _buildPlaceholder();
    }

    // Decoded at the size of the tile, not the server's: see
    // [ArtworkCacheSize]. The tile is the box the card fills, which is also
    // the Hero it flies from, so the detail poster's flight starts on the
    // picture already decoded here.
    return ArtworkDecodeBox(
      builder: (context, decode) => CachedNetworkImage(
        imageUrl: imageUrl!,
        httpHeaders: httpHeaders,
        cacheManager: pinnedImageCacheFor(imageUrl),
        memCacheWidth: decode.width,
        memCacheHeight: decode.height,
        fit: BoxFit.cover,
        imageBuilder: drawn == null
            ? null
            : (context, provider) {
                drawn();
                return Image(image: provider, fit: BoxFit.cover);
              },
        // The shared shimmer, not a local clone: it is the one that honours
        // Reduce Motion, and a poster grid is where an unstoppable sweep is
        // most visible.
        placeholder: (context, url) =>
            const ShimmerPlaceholder(height: double.infinity),
        errorWidget: (context, url, error) => _buildErrorPlaceholder(),
      ),
    );
  }

  // The plate, not the theme: the same well as MediaPosterCard's fallback.
  // This rectangle stands in for artwork, and a grid tile is the source of the
  // Hero flight into a detail page whose poster is a MediaPosterCard: painted
  // `surfaceContainer` it was a white tile in light theme that turned into a
  // dark well mid-flight. See `AppColors.plateSurface`.
  Widget _buildPlaceholder() {
    return Container(
      color: AppColors.plateSurface,
      child: Icon(
        fallbackIcon,
        opticalSize: DesignTokens.sizeIconXl,
        color: AppColors.plateDimInk,
        size: DesignTokens.sizeIconXl,
      ),
    );
  }

  Widget _buildErrorPlaceholder() {
    return Container(
      color: AppColors.plateSurface,
      child: const Icon(
        Symbols.broken_image_rounded,
        opticalSize: DesignTokens.sizeIconXl,
        color: AppColors.plateDimInk,
        size: DesignTokens.sizeIconXl,
      ),
    );
  }
}

/// The poster under a pointer and under the keyboard's focus: it rises
/// [AppAnimation.hoverLift] while a mouse is over the tile it belongs to
/// ([PressFeedback.hovered]), and while the tile holds the focus the ring is
/// drawn on the poster's corner rather than around the tile and its caption
/// ([PressFeedback.claimRing]). Outside a [PressableScale] it is the poster at
/// rest.
class _PosterPress extends StatefulWidget {
  const _PosterPress({required this.builder});

  /// The poster, [lifted] or at rest; [animate] is false under Reduce Motion.
  final Widget Function(BuildContext context, bool lifted, bool animate)
  builder;

  @override
  State<_PosterPress> createState() => _PosterPressState();
}

class _PosterPressState extends State<_PosterPress> {
  PressFeedback? _press;
  VoidCallback? _release;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final press = PressFeedback.maybeOf(context);
    // The claim belongs to the control, not to one frame's feedback: claim
    // again only when the poster moved under another control.
    if (press == null) {
      _release?.call();
      _release = null;
    } else if (_release == null || !press.sameControlAs(_press)) {
      _release?.call();
      _release = press.claimRing();
    }
    _press = press;
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final press = _press;
    final lifted = press?.hovered ?? false;
    final focused = press?.focused ?? false;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final menu = press?.menu;
    final poster = widget.builder(context, lifted, animate);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: lifted ? -AppAnimation.hoverLift : 0),
      duration: animate ? AppAnimation.hover : Duration.zero,
      curve: AppAnimation.standardCurve,
      builder: (context, dy, child) =>
          Transform.translate(offset: Offset(0, dy), child: child),
      child: CustomPaint(
        foregroundPainter: focused
            ? _FocusRing(color: CupolaRoom.of(context).focus)
            : null,
        // The ⋯ of a tile that offers a menu, while the pointer is over it
        // or it holds the focus: on the poster's corner, never on its badge.
        child: menu == null || !(lifted || focused)
            ? poster
            : Stack(
                fit: StackFit.passthrough,
                children: [
                  poster,
                  Positioned(
                    right: AppSpacing.xs,
                    bottom: AppSpacing.xs,
                    child: _MoreButton(onMenu: menu),
                  ),
                ],
              ),
      ),
    );
  }
}

/// The ⋯ on a poster under the pointer: the tile's menu, opened under it.
/// Silent: a screen reader reaches the menu as the tile's long press.
class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.onMenu});

  final void Function(Offset? at) onMenu;

  /// The disc; its target is 44 around it.
  static const double size = 28;

  @override
  Widget build(BuildContext context) {
    final colors = CupolaThemeColors.of(context);
    return ExcludeSemantics(
      child: GestureDetector(
        key: const ValueKey('content-card-more'),
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final box = context.findRenderObject()! as RenderBox;
          onMenu(box.localToGlobal(box.size.bottomLeft(Offset.zero)));
        },
        child: SizedBox.square(
          dimension: 44,
          child: Align(
            alignment: Alignment.bottomRight,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                // The badge's plate: legible on any artwork.
                color: colors.statusBadgeBackground,
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.statusBadgeForeground.withValues(alpha: 0.12),
                ),
              ),
              child: Icon(
                Symbols.more_horiz_rounded,
                size: size * 0.64,
                color: colors.statusBadgeForeground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FocusRing extends CustomPainter {
  const _FocusRing({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => paintFocusRing(
    canvas,
    Offset.zero & size,
    radius: AppRadius.borderRadiusControl,
    color: color,
  );

  @override
  bool shouldRepaint(_FocusRing oldDelegate) => color != oldDelegate.color;
}

/// Rings the poster whose title a tablet's pane is showing.
///
/// A title opened beside the list leaves the list on screen, so the list
/// says which of its tiles is open: a ring in ink a hair outside the tile,
/// never over its artwork, and the tile scrolled into view when the list
/// reflowed into the phone's column under it. [tag] is the tile's hero tag,
/// unique on its screen and carried by the title's location, so the ring
/// marks the tile that was tapped and not every tile of the same title.
class _PaneRing extends StatefulWidget {
  const _PaneRing({
    required this.tag,
    required this.radius,
    required this.child,
  });

  /// The tile's hero tag, or null for a tile that opens no title.
  final String? tag;

  /// The tile's corner radius, which the ring follows.
  final double radius;

  final Widget child;

  @override
  State<_PaneRing> createState() => _PaneRingState();
}

class _PaneRingState extends State<_PaneRing> {
  bool _selected = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _read();
  }

  @override
  void didUpdateWidget(_PaneRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tag != widget.tag) _read();
  }

  void _read() {
    final selected =
        widget.tag != null &&
        SidePaneScope.selectedTagOf(context) == widget.tag;
    if (selected && !_selected) {
      // After the frame the list reflows in: the tile may have left the
      // viewport as the columns closed up.
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
    }
    _selected = selected;
  }

  /// Scrolls the tile into view if any of it is out of view.
  void _reveal() {
    if (!mounted) return;
    final tile = context.findRenderObject();
    final view = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (tile is! RenderBox || view is! RenderBox || !tile.hasSize) return;
    final tileRect = tile.localToGlobal(Offset.zero) & tile.size;
    final viewRect = view.localToGlobal(Offset.zero) & view.size;
    if (viewRect.intersect(tileRect) == tileRect) return;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppAnimation.standard,
      curve: AppAnimation.standardCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    // One shape selected or not, so the tile under it keeps its state.
    return CustomPaint(
      foregroundPainter: _selected
          ? _Ring(
              color: Theme.of(context).colorScheme.onSurface,
              radius: widget.radius,
            )
          : null,
      child: widget.child,
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring({required this.color, required this.radius});

  final Color color;
  final double radius;

  /// How far outside the tile the ring's centre line runs.
  static const double _gap = 3.5;

  static const double _width = 2;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRSuperellipse(
      RSuperellipse.fromRectAndRadius(
        (Offset.zero & size).inflate(_gap),
        Radius.circular(radius + _gap),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _width
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_Ring oldDelegate) =>
      color != oldDelegate.color || radius != oldDelegate.radius;
}
