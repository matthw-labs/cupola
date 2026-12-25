import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/core/widgets/media_search_popup_menu.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_download_row.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_formatters.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_section.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_tab_helpers.dart';
import 'package:cupola/features/activity/presentation/widgets/detail_sheets.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_parts.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

class SonarrWantedHierarchy extends StatelessWidget {
  final List<dynamic> items;
  final SonarrService service;
  final bool isCutoff;

  /// The art of a series, read from a record of it (an episode embeds its
  /// series). Null, or an empty answer, draws the series icon alone.
  final String Function(Map<String, dynamic> record)? posterUrlOf;

  const SonarrWantedHierarchy({
    super.key,
    required this.items,
    required this.service,
    this.isCutoff = false,
    this.posterUrlOf,
  });

  @override
  Widget build(BuildContext context) {
    final grouped = _groupEpisodesBySeriesAndSeason(items);

    final sortedSeries = grouped.keys.toList()
      ..sort((a, b) {
        final byTitle = a.title.compareTo(b.title);
        return byTitle != 0 ? byTitle : (a.id ?? 0).compareTo(b.id ?? 0);
      });

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.m, bottom: AppSpacing.x2l),
      child: Padding(
        padding: activitySlabGutter,
        child: ActivitySlab(
          children: [
            for (final (index, series) in sortedSeries.indexed)
              _SeriesBlock(
                seriesTitle: series.title,
                seasons: grouped[series]!,
                posterUrl: _posterOf(grouped[series]!),
                service: service,
                isCutoff: isCutoff,
                initiallyExpanded: sortedSeries.length == 1,
                divided: index > 0,
              ),
          ],
        ),
      ),
    );
  }

  String? _posterOf(Map<int, List<Map<String, dynamic>>> seasons) {
    final read = posterUrlOf;
    final record = seasons.values.expand((episodes) => episodes).firstOrNull;
    if (read == null || record == null) return null;
    final url = read(record);
    return url.isEmpty ? null : url;
  }
}

/// A series of the list: two can share their title, and then they are two.
typedef _Series = ({int? id, String title});

Map<_Series, Map<int, List<Map<String, dynamic>>>>
_groupEpisodesBySeriesAndSeason(List<dynamic> items) {
  final grouped = <_Series, Map<int, List<Map<String, dynamic>>>>{};

  for (final item in items.whereType<Map<String, dynamic>>()) {
    final seriesTitle =
        stringOrNull(
          asActivityMap(item['series'])?['title'] ?? item['seriesTitle'],
        ) ??
        'Unknown series';
    final seasonNumber = intOrNull(item['seasonNumber']) ?? 0;

    grouped
        .putIfAbsent((
          id: intOrNull(item['seriesId']),
          title: seriesTitle,
        ), () => <int, List<Map<String, dynamic>>>{})
        .putIfAbsent(seasonNumber, () => <Map<String, dynamic>>[])
        .add(item);
  }

  return grouped;
}

/// One series of the slab: its row (poster, title, `12 episodes · 2 seasons`)
/// and, when open, its seasons under it. A tap opens or closes it.
class _SeriesBlock extends StatefulWidget {
  final String seriesTitle;
  final Map<int, List<Map<String, dynamic>>> seasons;
  final String? posterUrl;
  final SonarrService service;
  final bool isCutoff;
  final bool initiallyExpanded;

  /// Whether a hairline separates it from the series above.
  final bool divided;

  const _SeriesBlock({
    required this.seriesTitle,
    required this.seasons,
    required this.posterUrl,
    required this.service,
    required this.isCutoff,
    required this.initiallyExpanded,
    required this.divided,
  });

  @override
  State<_SeriesBlock> createState() => _SeriesBlockState();
}

class _SeriesBlockState extends State<_SeriesBlock> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final sortedSeasons = widget.seasons.keys.toList()..sort();
    final totalEpisodes = widget.seasons.values.fold<int>(
      0,
      (sum, entries) => sum + entries.length,
    );
    final line = sonarrWantedSeriesLine(totalEpisodes, sortedSeasons.length);

    // The seasons are ExpansionTiles: their ink needs a Material of their own
    // between them and the slab's fill, or Flutter hides it.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ActivityRowFrame(
            divided: widget.divided,
            expanded: _expanded,
            label: widget.seriesTitle,
            value: line,
            onTap: () => setState(() => _expanded = !_expanded),
            art: HomeRowArt.large(
              posterUrl: widget.posterUrl,
              icon: ServiceKey.sonarr.icon,
            ),
            // A 44pt-tall box like the search control, so the frame lifts it
            // onto the title's first line the same way.
            trailing: SizedBox(
              width: 20,
              height: 44,
              child: Center(
                child: Icon(
                  _expanded
                      ? Symbols.expand_less_rounded
                      : Symbols.expand_more_rounded,
                  size: DesignTokens.sizeIcon,
                  color: room.inkSecondary,
                ),
              ),
            ),
            children: [
              Text(
                widget.seriesTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppType.row.copyWith(color: room.ink),
              ),
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.x2s),
                child: Text(
                  line,
                  style: AppType.meta.copyWith(color: room.inkSecondary),
                ),
              ),
            ],
          ),
          if (_expanded)
            for (final seasonNumber in sortedSeasons)
              _SeasonExpansionTile(
                seasonNumber: seasonNumber,
                episodes: widget.seasons[seasonNumber]!,
                service: widget.service,
                isCutoff: widget.isCutoff,
                initiallyExpanded: sortedSeasons.length == 1,
              ),
        ],
      ),
    );
  }
}

class _SeasonExpansionTile extends StatelessWidget {
  final int seasonNumber;
  final List<Map<String, dynamic>> episodes;
  final SonarrService service;
  final bool isCutoff;
  final bool initiallyExpanded;

  const _SeasonExpansionTile({
    required this.seasonNumber,
    required this.episodes,
    required this.service,
    required this.isCutoff,
    required this.initiallyExpanded,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final room = CupolaRoom.of(context);
    final textTheme = theme.textTheme;
    final colorScheme = theme.colorScheme;
    final seasonEpisodes = [...episodes]
      ..sort(
        (a, b) => (intOrNull(a['episodeNumber']) ?? 0).compareTo(
          intOrNull(b['episodeNumber']) ?? 0,
        ),
      );

    return ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      tilePadding: const EdgeInsets.only(
        left: AppSpacing.gutter,
        right: AppSpacing.l,
      ),
      // A season number states no status, so the badge is the measured
      // neutral pair (`onSurfaceVariant` on `surfaceContainerHighest`), not
      // the green role.
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: colorScheme.surfaceContainerHighest,
        child: Text(
          '$seasonNumber',
          style: textTheme.labelSmall
              ?.weight(FontWeight.w600)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
      ),
      title: Text(
        'Season $seasonNumber',
        style: AppType.row.copyWith(color: room.ink),
      ),
      subtitle: Text(
        '${seasonEpisodes.length} episode${seasonEpisodes.length == 1 ? '' : 's'}',
        style: AppType.meta.copyWith(color: room.inkSecondary),
      ),
      children: seasonEpisodes
          .map(
            (episode) => _EpisodeListTile(
              episode: episode,
              service: service,
              isCutoff: isCutoff,
            ),
          )
          .toList(growable: false),
    );
  }
}

class _EpisodeListTile extends ConsumerWidget {
  final Map<String, dynamic> episode;
  final SonarrService service;
  final bool isCutoff;

  const _EpisodeListTile({
    required this.episode,
    required this.service,
    required this.isCutoff,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final room = CupolaRoom.of(context);
    final episodeNumber = intOrNull(episode['episodeNumber']) ?? 0;
    final episodeTitle = stringOrNull(episode['title']) ?? 'Unknown episode';
    final isMonitored = episode['monitored'] != false;
    final episodeId = extractWantedItemId(ServiceType.series, episode);
    final title = '${formatEpisodeOrdinal(episodeNumber)}\u00A0· $episodeTitle';
    final subtitle = joinActivityParts([
      formatRelativeActivityDate(stringOrNull(episode['airDateUtc'])),
      if (!isMonitored) 'Unmonitored',
      if (isCutoff) formatCutoffSize(episode, ServiceType.series),
    ]);

    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(
        left: AppSpacing.x4l,
        right: AppSpacing.gutter,
      ),
      title: Text(title, style: AppType.row.copyWith(color: room.ink)),
      subtitle: Text(
        subtitle,
        style: AppType.meta.copyWith(color: room.inkSecondary),
      ),
      trailing: episodeId == null
          ? null
          : MediaSearchPopupMenu(
              iconSize: DesignTokens.sizeIcon,
              onAutoSearch: () {
                runWantedAutoSearch(
                  context,
                  service,
                  ServiceType.series,
                  episode,
                );
              },
              onInteractiveSearch: () {
                showWantedInteractiveSearch(
                  context,
                  ref,
                  ServiceType.series,
                  episode,
                  title: title,
                );
              },
            ),
      onTap: () =>
          DetailSheets.showWantedDetail(context, episode, ServiceType.series),
    );
  }
}
