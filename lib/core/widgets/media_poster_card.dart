import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_elevation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/network/pinned_image_cache.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/artwork_decode.dart';
import 'package:cupola/core/widgets/poster_glow.dart';
import 'package:cupola/core/app_animation.dart';

/// A reusable poster card for media detail screens.
///
/// Consolidates the previously duplicated poster card widgets
/// (`_MoviePosterCard`, `_SeriesPosterCard`, `_MusicPosterCard`,
/// `_DiscoverPosterCard`) into a single shared component.
///
/// The card fills its parent constraints. Wrap in a [SizedBox] to
/// control dimensions externally (e.g. from [MediaDetailPosterRow]).
class MediaPosterCard extends StatelessWidget {
  final String heroTag;
  final String? imageUrl;
  final Map<String, String>? imageHeaders;
  final IconData fallbackIcon;
  final BorderRadius? borderRadius;

  /// Private because the public name is taken by the [MediaPosterCard.circular]
  /// constructor.
  final bool _circular;

  /// The rectangular poster: rounded corners on [borderRadius].
  const MediaPosterCard({
    super.key,
    required this.heroTag,
    this.imageUrl,
    this.imageHeaders,
    this.fallbackIcon = Symbols.movie_rounded,
    this.borderRadius,
  }) : _circular = false;

  /// The circular artist/person treatment.
  ///
  /// Takes no [borderRadius]: a [ClipOval] has no corners to round, so the
  /// rectangular constructor's parameter would be silently discarded here.
  const MediaPosterCard.circular({
    super.key,
    required this.heroTag,
    this.imageUrl,
    this.imageHeaders,
    this.fallbackIcon = Symbols.movie_rounded,
  }) : borderRadius = null,
       _circular = true;

  /// Whether poster Heroes also fly during the interactive swipe-back
  /// gesture (iOS Photos behaviour). Shared by every Hero source that flies
  /// into a detail page, so the whole flight family toggles in one place:
  /// flip to false if the interactive flight proves flaky on device.
  static const bool flightOnUserGestures = true;

  static const _fallbackIconSize = DesignTokens.sizeIconXxl;

  @override
  Widget build(BuildContext context) {
    final hasImage = imageUrl != null && imageUrl!.isNotEmpty;
    // A public picture glows with its own light once drawn; a picture behind
    // a key, or none, with the lamp.
    if (!hasImage || imageHeaders != null) return _poster(context, null, null);
    return PosterGlow(url: imageUrl, builder: _poster);
  }

  Widget _poster(BuildContext context, Color? light, VoidCallback? drawn) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasImage = imageUrl != null && imageUrl!.isNotEmpty;
    final effectiveBorderRadius = borderRadius ?? AppRadius.borderRadiusControl;
    // The plate, not the theme. This rectangle stands in for artwork, and
    // artwork is not palette: a missing poster painted `surfaceContainer`
    // renders as a white hole in a light-theme grid, and then flips to a dark
    // photograph the moment the real image lands. Pinned to the plate tokens it
    // is the same well in both themes and the arriving image replaces like with
    // like. See `AppColors.plateSurface`.
    Widget fallback() => Container(
      color: AppColors.plateSurface,
      child: Center(
        child: Icon(
          fallbackIcon,
          size: _fallbackIconSize,
          color: AppColors.plateDimInk,
        ),
      ),
    );

    // Decoded at the size of the box it fills ([ArtworkCacheSize]), or of
    // [decodeBox] when the box is a flight's and keeps changing.
    Widget image({Size? decodeBox}) => hasImage
        ? ArtworkDecodeBox(
            box: decodeBox,
            builder: (context, decode) => CachedNetworkImage(
              imageUrl: imageUrl!,
              httpHeaders: imageHeaders,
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
              // No cross-fade: keeps the Hero flight crisp when the poster is
              // already cached from the source grid/carousel.
              fadeInDuration: Duration.zero,
              fadeOutDuration: Duration.zero,
              placeholderFadeInDuration: Duration.zero,
              errorWidget: (context, url, error) => fallback(),
            ),
          )
        : fallback();
    Widget clippedImage({Size? decodeBox}) => _circular
        ? ClipOval(child: image(decodeBox: decodeBox))
        : ClipRSuperellipse(
            borderRadius: effectiveBorderRadius,
            child: image(decodeBox: decodeBox),
          );

    Widget content(List<BoxShadow> shadow, {Size? decodeBox}) {
      Widget child = DecoratedBox(
        decoration: _circular
            ? BoxDecoration(shape: BoxShape.circle, boxShadow: shadow)
            : ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: effectiveBorderRadius,
                ),
                shadows: shadow,
              ),
        child: clippedImage(decodeBox: decodeBox),
      );
      if (hasImage) {
        child = Stack(
          fit: StackFit.expand,
          children: [
            child,
            Opacity(opacity: 0, child: fallback()),
          ],
        );
      }
      return child;
    }

    // A poster glows with its light (brand book, `shadow.poster`; the lamp
    // until the light is derived), as ContentCard does, so the shared-element
    // flight does not "pop" a different shadow mid-transition. It cast the
    // older `level2` shadow ink.
    final heroChild = content(AppElevation.poster(colorScheme, light: light));

    return Hero(
      tag: heroTag,
      transitionOnUserGestures: flightOnUserGestures,
      flightShuttleBuilder:
          (flightContext, animation, direction, fromContext, toContext) {
            // The picture is decoded at the size it is drawn at, so the hero
            // a flight leaves and the one it lands on hold two decodes of it.
            // The shuttle draws the one already on screen, at the size of the
            // hero it leaves, so it never waits on a decode; the one it lands
            // on is decoded while it flies, so the landing does not either.
            final fromBox = _laidOutSize(fromContext);
            _decodeAhead(flightContext, _laidOutSize(toContext));
            if (MediaQuery.disableAnimationsOf(flightContext)) {
              return Material(
                type: MaterialType.transparency,
                child: content(
                  AppElevation.poster(colorScheme, light: light),
                  decodeBox: fromBox,
                ),
              );
            }
            // "Pick up / set down": the shadow deepens to level3 mid-flight
            // and settles back to the glow, so the poster reads as physically
            // lifted off one surface and placed on the other. Symmetric, so
            // push and pop flights both work.
            return AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                final lift = 1 - (2 * animation.value - 1).abs();
                final scheme = Theme.of(flightContext).colorScheme;
                final shadow = BoxShadow.lerpList(
                  AppElevation.poster(scheme, light: light),
                  AppElevation.level3(scheme),
                  AppAnimation.standardCurve.transform(lift),
                )!;
                return Material(
                  type: MaterialType.transparency,
                  child: content(shadow, decodeBox: fromBox),
                );
              },
            );
          },
      child: Material(type: MaterialType.transparency, child: heroChild),
    );
  }

  /// The size [context]'s hero was laid out at, or null before it was.
  static Size? _laidOutSize(BuildContext context) {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : null;
  }

  /// Starts decoding this card's picture for [box], so a hero that lands on
  /// it finds it ready. A picture that does not load is the landing card's
  /// to say so, in its fallback; nothing is reported here.
  void _decodeAhead(BuildContext context, Size? box) {
    final url = imageUrl;
    if (box == null || url == null || url.isEmpty) return;
    final decode = artworkCacheSize(
      box,
      MediaQuery.devicePixelRatioOf(context),
    );
    precacheImage(
      decode.resize(
        CachedNetworkImageProvider(
          url,
          headers: imageHeaders,
          cacheManager: pinnedImageCacheFor(url),
        ),
      ),
      context,
      onError: (_, _) {},
    );
  }
}
