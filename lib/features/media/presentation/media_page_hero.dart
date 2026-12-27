/// The media page's head: the artwork, the title and its mark, the
/// collection band and the scores. Split from `media_page.dart`, which
/// composes them.
library;

import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_elevation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/network/pinned_image_cache.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/title_light.dart';
import 'package:cupola/core/utils/image_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/media/presentation/open_media.dart';
import 'package:cupola/features/discover/domain/models/discover_detail_model.dart';
import 'package:cupola/features/media/domain/media_collection.dart';
import 'package:cupola/features/media/domain/media_key.dart';
import 'package:cupola/features/media/presentation/media_parts.dart';
import 'package:cupola/features/media/presentation/media_identity.dart';
import 'package:cupola/features/media/presentation/media_page.dart';

/// Artwork, poster and title: the backdrop in a slab, the poster rising out
/// of its foot, the title beside the poster, then the meta line.
class MediaPageHero extends StatelessWidget {
  const MediaPageHero({
    super.key,
    required this.identity,
    required this.kind,
    required this.waiting,
    required this.marks,
    required this.onArtDrawn,
    required this.backdropHeight,
    this.heroTag,
    this.posterUrl,
    this.light,
  });

  /// See [MediaPage.heroTag] and [MediaPage.posterUrl].
  final String? heroTag;
  final String? posterUrl;

  /// The slab's height: 214 on the phone, growing with the page's width.
  final double backdropHeight;

  /// Told when the backdrop or the poster has been drawn.
  final ValueChanged<String> onArtDrawn;

  final MediaIdentity? identity;
  final MediaKind kind;

  /// Nobody has said who the title is yet: the artwork shimmers rather than
  /// standing in.
  final bool waiting;

  final List<String> marks;

  /// The title's light, or null for the lamp.
  final TitleLight? light;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final scheme = Theme.of(context).colorScheme;
    final identity = this.identity;
    // The poster grows with the slab, up to half again its phone size.
    final scale = (backdropHeight / 214).clamp(1.0, 1.5);
    final posterWidth = 88.0 * scale;
    final posterHeight = 132.0 * scale;
    final rise = 52.0 * scale;

    final stacked = mediaStacked(context);
    final backdrop = Container(
      height: backdropHeight,
      decoration: ShapeDecoration(
        color: room.raised,
        shadows: AppElevation.hero(scheme, light: light?.light),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.slab),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: switch ((identity?.backdropUrl, identity?.posterUrl)) {
        _ when waiting => const ShimmerPlaceholder(height: double.infinity),
        (final String backdrop, _) when backdrop.isNotEmpty => _Artwork(
          url: backdrop,
          onDrawn: onArtDrawn,
          fallback: _Plate(kind: kind, well: true),
        ),
        // No backdrop: the poster, veiled, so the slab is still the title's.
        // Decoded once, at the poster's box.
        (_, final String poster) when poster.isNotEmpty => _Artwork.veiled(
          url: poster,
          headers: identity?.artHeaders,
          decodeBox: Size(posterWidth, posterHeight),
          onDrawn: onArtDrawn,
          fallback: _Plate(kind: kind, well: true),
        ),
        _ => _Plate(kind: kind, well: true),
      },
    );
    // The tile's poster stands in until the title's own is known.
    final ownPoster = (identity?.posterUrl ?? '').isNotEmpty;
    final posterArt = ownPoster ? identity!.posterUrl : posterUrl;
    Widget poster = Container(
      width: posterWidth,
      height: posterHeight,
      decoration: ShapeDecoration(
        color: room.raised,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.poster),
          // Artwork is not palette: the plate's line in both rooms.
          side: BorderSide(color: AppColors.plateOutline),
        ),
        shadows: AppElevation.poster(scheme, light: light?.light),
      ),
      clipBehavior: Clip.antiAlias,
      child: waiting && (posterArt ?? '').isEmpty
          ? const ShimmerPlaceholder(height: double.infinity)
          : _Artwork(
              url: posterArt,
              headers: ownPoster ? identity!.artHeaders : null,
              decodeBox: Size(posterWidth, posterHeight),
              onDrawn: onArtDrawn,
              fallback: _Plate(kind: kind),
            ),
    );
    if (heroTag case final tag?) {
      poster = Hero(
        tag: tag,
        transitionOnUserGestures: MediaPosterCard.flightOnUserGestures,
        child: poster,
      );
    }
    final title = Semantics(
      header: true,
      child: Text(
        identity?.title ?? '',
        maxLines: stacked ? 3 : 2,
        overflow: TextOverflow.ellipsis,
        textScaler: TextScaleMetrics.displayScalerOf(context),
        style: AppType.media.copyWith(color: room.ink),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The poster rises [rise] into the artwork, and the title beside it
        // sizes the hero: a title on two lines pushes the meta line down
        // rather than running over it.
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: backdropHeight,
              child: backdrop,
            ),
            Padding(
              padding: EdgeInsets.only(top: backdropHeight - rise),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  poster,
                  if (!stacked) ...[
                    const SizedBox(width: AppSpacing.slabY),
                    Expanded(
                      child: Padding(
                        // Clear of the artwork: the title starts under it.
                        padding: EdgeInsets.only(top: rise + AppSpacing.l),
                        child: title,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        // At a large reading size the title takes the whole width.
        if (stacked) ...[const SizedBox(height: AppSpacing.l), title],
        const SizedBox(height: AppSpacing.l),
        Wrap(
          spacing: AppSpacing.s,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              identity?.metaLine ?? '',
              style: AppType.label
                  .weight(FontWeight.w400)
                  .copyWith(color: room.inkSecondary),
            ),
            for (final mark in marks) _Mark(mark),
          ],
        ),
      ],
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s,
        vertical: AppSpacing.x2s,
      ),
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.xs),
          side: BorderSide(color: room.inkTertiary),
        ),
      ),
      child: Text(
        text,
        style: AppType.micro.copyWith(color: room.inkSecondary),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.url,
    required this.fallback,
    this.headers,
    this.decodeBox,
    this.onDrawn,
  }) : veiled = false,
       opacity = 1;

  /// [url] blurred and dimmed over the plate's well: a poster standing in
  /// for a backdrop.
  const _Artwork.veiled({
    required this.url,
    required this.fallback,
    this.headers,
    this.decodeBox,
    this.onDrawn,
    this.opacity = 0.72,
  }) : veiled = true;

  final String? url;

  /// Sent with the request: a media server's credential for its own poster.
  final Map<String, String>? headers;

  /// What stands in when there is no picture, or it cannot be fetched.
  final Widget fallback;

  /// The box the picture is decoded for, when it is not the one it fills.
  final Size? decodeBox;

  final bool veiled;

  /// How much of the veiled picture shows over the well: less under words.
  final double opacity;

  /// Told once the picture is drawn, with its address.
  final ValueChanged<String>? onDrawn;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    if (url == null || url.isEmpty) return fallback;
    final picture = ArtworkDecodeBox(
      box: decodeBox,
      builder: (context, decode) => CachedNetworkImage(
        imageUrl: url,
        httpHeaders: headers,
        cacheManager: pinnedImageCacheFor(url),
        memCacheWidth: decode.width,
        memCacheHeight: decode.height,
        fit: BoxFit.cover,
        imageBuilder: (context, image) {
          onDrawn?.call(url);
          return Image(image: image, fit: BoxFit.cover);
        },
        placeholder: (context, url) =>
            const ShimmerPlaceholder(height: double.infinity),
        errorWidget: (context, url, error) => fallback,
      ),
    );
    if (!veiled) return picture;
    return ColoredBox(
      color: AppColors.plateWell,
      child: Opacity(
        opacity: opacity,
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: 24,
            sigmaY: 24,
            tileMode: TileMode.clamp,
          ),
          child: SizedBox.expand(child: picture),
        ),
      ),
    );
  }
}

/// The side track's width when the page takes two: the servers and Manage,
/// drawn for the phone's column and a little more.
const double mediaPageSideTrack = 380;

/// The collection the title belongs to, in one slab over its own artwork,
/// veiled: its name, and how much of it the household holds. Taps
/// into the collection.
class MediaPageCollectionBand extends StatelessWidget {
  const MediaPageCollectionBand({
    super.key,
    required this.collection,
    required this.held,
  });

  final CollectionInfo collection;

  /// Null until Seerr has counted it, and when it could not: then the band
  /// names what it is and states no figure.
  final MediaCollectionHeld? held;

  @override
  Widget build(BuildContext context) {
    final count = held;
    final words = count == null
        ? 'Collection'
        : '${count.held} of ${count.total} on your server';
    final art = collection.backdropPath ?? collection.posterPath;
    return PressableScale(
      onTap: () => context.openCollection(
        collection.id,
        heroTag: 'collection_${collection.id}',
      ),
      semanticLabel: '${collection.name}, $words',
      excludeChildSemantics: true,
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(AppRadius.slab),
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(AppRadius.slab),
              side: BorderSide(color: AppColors.plateOutline),
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: _Artwork.veiled(
                  url: ImageUtils.buildTmdbPosterUrl(art, size: 'w300'),
                  fallback: const ColoredBox(color: AppColors.plateSurface),
                  // Blurred: a small decode carries it.
                  decodeBox: const Size(120, 68),
                  opacity: 0.56,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.gutter),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            collection.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textScaler: TextScaleMetrics.displayScalerOf(
                              context,
                            ),
                            style: AppType.feature.copyWith(
                              color: AppColors.plateInk,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.m),
                          Text(
                            words,
                            style: AppType.label
                                .weight(FontWeight.w600)
                                .copyWith(color: AppColors.plateInk),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.l),
                    const Icon(
                      Symbols.chevron_right_rounded,
                      opticalSize: DesignTokens.sizeIconL,
                      size: DesignTokens.sizeIconL,
                      color: AppColors.plateInk,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Missing artwork's stand-in: the plate, dark in both rooms (brand book,
/// *Plates*), with the kind of title it stands for.
class _Plate extends StatelessWidget {
  const _Plate({required this.kind, this.well = false});

  final MediaKind kind;

  /// The backdrop's letterboxed well rather than a poster's plate.
  final bool well;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ColoredBox(
        color: well ? AppColors.plateWell : AppColors.plateSurface,
        child: Center(
          child: Icon(
            kind == MediaKind.movie
                ? Symbols.movie_rounded
                : Symbols.tv_rounded,
            size: well ? DesignTokens.sizeIconXxl : DesignTokens.sizeIconXl,
            color: AppColors.plateDimInk,
          ),
        ),
      ),
    );
  }
}

/// The four scores in one slab, each with its source; a source with no
/// figure reads `—`.
class MediaPageScores extends StatelessWidget {
  const MediaPageScores({
    super.key,
    required this.scores,
    required this.showMetacritic,
    this.series = false,
  });

  final MediaScores scores;

  /// The requester never sees Metacritic: Seerr has none.
  final bool showMetacritic;

  /// A series has two: TMDB's, and Rotten Tomatoes' through Seerr. IMDb and
  /// Metacritic reach the app for movies alone.
  final bool series;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    String figure(num? value, {bool decimal = true, String unit = ''}) =>
        value == null
        ? '—'
        : decimal
        ? value.toStringAsFixed(1)
        : '$value$unit';
    Widget line(List<(String, String)> cells) => _ScoresLine(cells);
    final asked = [
      ('TMDB', figure(scores.tmdb)),
      if (!series) ('IMDb', figure(scores.imdb)),
      // The Tomatometer is a share of critics, and says so.
      (
        'Rotten Tomatoes',
        figure(scores.rottenTomatoes, decimal: false, unit: '%'),
      ),
      if (showMetacritic && !series)
        ('Metacritic', figure(scores.metacritic, decimal: false)),
    ];
    // A source with no score for the title gives up its column while two
    // others have one: a quarter of the slab spent on a dash pushed
    // `Rotten Tomatoes` onto two lines. With fewer, the dashes stay, so the
    // slab still says which sources were asked.
    final answered = [
      for (final cell in asked)
        if (cell.$2 != '—') cell,
    ];
    final cells = answered.length >= 2 ? answered : asked;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xs),
      decoration: ShapeDecoration(
        color: room.door,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.door),
          side: BorderSide(color: room.hair),
        ),
      ),
      child: mediaStacked(context) && cells.length > 2
          // At a large reading size, two to a line.
          ? Column(
              children: [
                line(cells.take(2).toList()),
                Divider(height: 1, color: room.hair),
                line(cells.skip(2).toList()),
              ],
            )
          : line(cells),
    );
  }
}

class _ScoresLine extends StatelessWidget {
  const _ScoresLine(this.cells);

  final List<(String, String)> cells;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return IntrinsicHeight(
      child: Row(
        children: [
          for (final (index, cell) in cells.indexed) ...[
            if (index > 0) VerticalDivider(width: 1, color: room.hair),
            Expanded(
              child: Semantics(
                label: cell.$2 == '—'
                    ? '${cell.$1}: no score'
                    : '${cell.$1}: ${spokenPercents(cell.$2)}',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.row),
                  // The figures share a line, so they compare at a glance;
                  // a label that needs two lines (`Rotten Tomatoes`) grows
                  // down, under its own figure.
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cell.$2,
                        style: AppType.figure.copyWith(color: room.ink),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        cell.$1,
                        style: AppType.micro
                            .weight(FontWeight.w400)
                            .copyWith(color: room.inkTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
