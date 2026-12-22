import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/network/pinned_image_cache.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/artwork_decode.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';

/// A way into the catalogue: one of the atrium's six doors, or a tile of an
/// index (a genre, a network, a studio, a mood, a language, a decade).
///
/// Lit by artwork when there is some: a poster decoded a couple of dozen
/// pixels wide and laid over the whole door, which is a blur that costs
/// nothing to draw, with one or two posters leaning out of its corner. A door
/// with no artwork is the room's door fill, and its name carries it. The
/// door grows with the reading size up to the compact ceiling; it never
/// clips its words.
class DiscoverDoor extends StatelessWidget {
  /// One of the atrium's six: the name and a line under it, with posters,
  /// names or nothing in the corner.
  const DiscoverDoor.lobby({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.lightUrl,
    this.posterUrls = const [],
    this.names = const [],
    this.faceUrls = const [],
  }) : _index = false;

  /// A tile of an index: the name alone, in the display face, at the foot
  /// of a lit tile or at the head of a plain one.
  const DiscoverDoor.index({
    super.key,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.lightUrl,
    this.posterUrls = const [],
  }) : names = const [],
       faceUrls = const [],
       _index = true;

  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  /// The artwork the door is lit by, decoded tiny.
  final String? lightUrl;

  /// Up to two posters leaning out of the corner.
  final List<String> posterUrls;

  /// A few names stacked in the corner, fading: the genres, networks or
  /// studios a door leads to.
  final List<String> names;

  /// Up to three faces overlapping in the corner: the people a door leads
  /// to.
  final List<String> faceUrls;

  final bool _index;

  /// The reading size past which a door drops its corner (the posters, the
  /// names) and the atrium lays its doors two to a row.
  static const double largeTextScale = 1.3;

  /// The lit door's height at the reading size the user chose (to the
  /// compact ceiling).
  static const double _litHeight = 104;

  /// A plain index tile's.
  static const double _plainHeight = 92;

  static const double _posterWidth = 38;

  /// A face in the People door's corner, and how far the next one sits over
  /// it.
  static const double _faceSize = 34;
  static const double _faceOverlap = 12;

  /// How far the light's picture is blurred, in logical pixels.
  static const double _blur = 18;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final scaler = TextScaleMetrics.clampedScalerOf(context);
    final lit = lightUrl != null;
    final minHeight = lit || !_index ? _litHeight : _plainHeight;
    // At a large reading size the words take the door: the posters and the
    // stacked names are decoration, and they would sit on the name.
    final decorated = scaler.scale(1) <= largeTextScale;

    final words = MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scaler),
      child: _words(context),
    );

    return PressableScale(
      onTap: onTap,
      semanticLabel: subtitle == null ? title : '$title, $subtitle',
      excludeChildSemantics: true,
      child: Container(
        constraints: BoxConstraints(minHeight: minHeight),
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: room.door,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(AppRadius.door),
            side: BorderSide(color: room.hair),
          ),
        ),
        child: Stack(
          // A lit tile of an index sets its name at the foot, under the
          // leaning poster; everything else at the head, where the eye
          // starts. The words are the one child in the flow, so the door is
          // as tall as they need and never less than [minHeight].
          alignment: lit && _index
              ? AlignmentDirectional.bottomStart
              : AlignmentDirectional.topStart,
          children: [
            if (lit)
              Positioned.fill(
                child: Opacity(
                  opacity: _index ? 0.6 : 0.55,
                  // Decoded at the smallest rung on purpose and blurred:
                  // the light of the picture, not the picture.
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: _blur,
                      sigmaY: _blur,
                      tileMode: TileMode.clamp,
                    ),
                    child: ArtworkDecodeBox(
                      box: const Size.square(1),
                      builder: (context, decode) => CachedNetworkImage(
                        imageUrl: lightUrl!,
                        cacheManager: pinnedImageCacheFor(lightUrl),
                        memCacheWidth: decode.width,
                        memCacheHeight: decode.height,
                        fit: BoxFit.cover,
                        fadeInDuration: Duration.zero,
                        errorWidget: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
            // A light picture under a name in ink: the foot of a lit index
            // tile darkens toward the door's own fill, so the name reads on
            // any backdrop.
            if (lit && _index)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        room.door.withValues(alpha: 0),
                        room.door.withValues(alpha: 0.72),
                      ],
                      stops: const [0.35, 1],
                    ),
                  ),
                ),
              ),
            if (decorated) ..._corner(context),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.l,
                // Room above a lit tile's name for the poster leaning in.
                lit && _index ? AppSpacing.x3l : AppSpacing.l,
                AppSpacing.l,
                AppSpacing.l,
              ),
              child: words,
            ),
          ],
        ),
      ),
    );
  }

  Widget _words(BuildContext context) {
    final dim = CupolaThemeColors.of(context).dimText;
    final ink = CupolaRoom.of(context).ink;
    if (_index) {
      final name = Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: AppType.section.copyWith(color: ink),
      );
      final line = subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.caption.copyWith(color: dim),
            );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [name, ?line],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.row.copyWith(color: ink),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.caption.copyWith(color: dim),
          ),
      ],
    );
  }

  List<Widget> _corner(BuildContext context) {
    final room = CupolaRoom.of(context);
    if (names.isNotEmpty) {
      final scaler = TextScaleMetrics.clampedScalerOf(context);
      // The names stack up from the foot and stop under the words: as many
      // as fit, never on the line under the name ("Prime Video" on "Series"
      // in a door a third of a phone wide).
      final wordsFoot =
          AppSpacing.l +
          _lineHeight(AppType.row, scaler) +
          (subtitle == null ? 0 : _lineHeight(AppType.caption, scaler));
      final nameLine = _lineHeight(AppType.label, scaler);
      return [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final space = box.maxHeight - wordsFoot - AppSpacing.m;
              final fit = math.min(
                math.min(names.length, 3),
                math.max(0, space ~/ nameLine),
              );
              return Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.only(
                    right: AppSpacing.l,
                    bottom: AppSpacing.m,
                  ),
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < fit; i++)
                          Opacity(
                            opacity: 1 - i * 0.28,
                            child: Text(
                              names[i],
                              maxLines: 1,
                              textScaler: scaler,
                              style: AppType.label.copyWith(
                                color: room.inkSecondary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ];
    }
    if (faceUrls.isNotEmpty) {
      // Overlapping from the right, the first on top: a row of people, not
      // a stack of posters, so upright.
      final faces = faceUrls.take(3).toList(growable: false);
      return [
        for (var i = faces.length - 1; i >= 0; i--)
          Positioned(
            right: AppSpacing.l + i * (_faceSize - _faceOverlap),
            bottom: AppSpacing.l,
            child: _Face(url: faces[i]),
          ),
      ];
    }
    if (posterUrls.isEmpty) return const [];
    if (_index) {
      return [
        Positioned(
          right: AppSpacing.l,
          top: -AppSpacing.l,
          child: _LeaningPoster(url: posterUrls.first, turns: 8),
        ),
      ];
    }
    return [
      if (posterUrls.length > 1)
        Positioned(
          right: 30,
          bottom: -AppSpacing.l,
          child: _LeaningPoster(url: posterUrls[1], turns: -8),
        ),
      Positioned(
        right: AppSpacing.m,
        bottom: -AppSpacing.m,
        child: _LeaningPoster(url: posterUrls.first, turns: 6),
      ),
    ];
  }
}

/// The height of one line of [style] at [scaler], as a [Text] lays it out.
double _lineHeight(TextStyle style, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: 'Ag', style: style),
    textScaler: scaler,
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

/// A small poster leaning out of a door's corner, [turns] degrees off true.
class _LeaningPoster extends StatelessWidget {
  const _LeaningPoster({required this.url, required this.turns});

  final String url;
  final double turns;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Transform.rotate(
      angle: turns * math.pi / 180,
      child: Container(
        width: DiscoverDoor._posterWidth,
        height: DiscoverDoor._posterWidth * 3 / 2,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: AppColors.plateSurface,
          shadows: [
            BoxShadow(
              color: colorScheme.shadow.withValues(alpha: 0.6),
              blurRadius: 16,
              offset: const Offset(0, 8),
              spreadRadius: -6,
            ),
          ],
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(AppRadius.thumb),
          ),
        ),
        child: ArtworkDecodeBox(
          box: const Size(
            DiscoverDoor._posterWidth,
            DiscoverDoor._posterWidth * 3 / 2,
          ),
          builder: (context, decode) => CachedNetworkImage(
            imageUrl: url,
            cacheManager: pinnedImageCacheFor(url),
            memCacheWidth: decode.width,
            memCacheHeight: decode.height,
            fit: BoxFit.cover,
            errorWidget: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// One face in a door's corner: round, ringed in the door's own fill so the
/// faces it overlaps read apart.
class _Face extends StatelessWidget {
  const _Face({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: DiscoverDoor._faceSize,
      height: DiscoverDoor._faceSize,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.plateSurface,
        border: Border.all(color: room.door, width: 2),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withValues(alpha: 0.5),
            blurRadius: 12,
            offset: const Offset(0, 6),
            spreadRadius: -6,
          ),
        ],
      ),
      child: ArtworkDecodeBox(
        box: const Size.square(DiscoverDoor._faceSize),
        builder: (context, decode) => CachedNetworkImage(
          imageUrl: url,
          cacheManager: pinnedImageCacheFor(url),
          memCacheWidth: decode.width,
          memCacheHeight: decode.height,
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
