/// The media page's lead: the one action that leads, the ones beside it, the
/// title's downloads and the state line. Split from `media_page.dart`.
library;

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/media/domain/media_reading.dart';
import 'package:cupola/features/media/domain/media_copies.dart';
import 'package:cupola/core/status/media_action.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/title_light.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/media/presentation/open_media.dart';
import 'package:cupola/features/discover/domain/seerr_request_gate.dart';
import 'package:cupola/features/discover/presentation/seerr_request_words.dart';
import 'package:cupola/features/home/presentation/widgets/downloads_module.dart';
import 'package:cupola/core/capability/role_gate.dart';
import 'package:cupola/features/media/domain/media_lead.dart';
import 'package:cupola/features/media/domain/media_rows.dart';
import 'package:cupola/features/media/domain/media_series.dart';
import 'package:cupola/features/media/presentation/media_parts.dart';
import 'package:cupola/features/services/domain/in_flight.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The queue's downloads of the title: those the arrs hold it under, on one
/// of the page's connections (a Radarr movie or a Sonarr series of [rows]),
/// in the queue's own order.
List<ServiceQueueItem> mediaPageTitleDownloads(
  List<MediaRow> rows,
  List<ServiceQueueItem> queue,
) {
  final held = <(ServiceKey, String, int)>{};
  for (final row in rows) {
    if (row case MediaConnectionRow(
      :final connection,
      reading: MediaReadingAnswered(:final answer),
    )) {
      switch (answer.value) {
        case MediaRadarrCopy(movie: final movie?):
          held.add((ServiceKey.radarr, connection.id, movie.id));
        case MediaSonarrCopy(series: final series?):
          held.add((ServiceKey.sonarr, connection.id, series.id));
        default:
      }
    }
  }
  return [
    for (final item in queue)
      // A finished download the arr will not import is no download any more,
      // as on the Home: the copy's row says so, with Review the imports.
      if (item.fault != InFlightFault.needsImport)
        if (item.mediaId case final id?
            when held.contains((item.service, item.instanceId, id)))
          item,
  ];
}

/// Which of [downloads], all of the copy whose panel leads, is the one the
/// panel is about: the row of [record], by the client's id or by the queue's.
/// Without a record, the only one there is; null when nothing tells them apart.
ServiceQueueItem? mediaPanelDownload(
  List<ServiceQueueItem> downloads,
  Map<String, dynamic>? record,
) {
  if (record == null) return downloads.length == 1 ? downloads.single : null;
  String? key(Object? id) => stringOrNull(id)?.trim().toLowerCase();
  final transfer = key(record['downloadId']);
  return downloads
      .where(
        (item) => transfer != null && item.downloadId != null
            ? key(item.downloadId) == transfer
            : item.id == '${record['id']}',
      )
      .firstOrNull;
}

/// The title's downloads under its lead: each one a Home download row, three
/// at most, then how many more are in Activity. A row opens the download's own
/// page beside or over the title, never by switching to Activity.
class MediaPageTitleDownloads extends StatelessWidget {
  const MediaPageTitleDownloads({super.key, required this.items});

  final List<ServiceQueueItem> items;

  /// Rows drawn before the rest is counted.
  static const _limit = 3;

  @override
  Widget build(BuildContext context) {
    final more = items.length - _limit;
    return MediaGroup(
      children: [
        for (final item in items.take(_limit))
          DownloadRow(
            key: ValueKey('${item.service}-${item.instanceId}-${item.id}'),
            item: item,
            onOpen: () => context.openDownload(item),
          ),
        if (more > 0)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => context.go(ServiceRoutes.activity),
              child: Text('$more more in Activity'),
            ),
          ),
      ],
    );
  }
}

/// The one action that leads, and the three beside it: Trailer, Watchlist,
/// Manage.
class MediaPageLeadBar extends StatelessWidget {
  const MediaPageLeadBar({
    super.key,
    required this.lead,
    required this.onPlay,
    required this.onTrailer,
    required this.onManage,
    this.watchlist,
    this.request,
    this.onRequest,
    this.onWatch,
    required this.onWatchAt,
    this.onAdd,
    this.light,
    this.primary,
    required this.hasTrailer,
    required this.showManage,
    required this.serverName,
  });

  final MediaLead lead;

  /// The title's light: the lead takes its tinted fill. Null, the ink.
  final TitleLight? light;
  final void Function(MediaLeadPlay lead) onPlay;
  final VoidCallback? onTrailer;
  final VoidCallback onManage;

  /// Whether the title is on the watchlist, and the toggle; null without a
  /// Seerr that has answered.
  final ({bool on, VoidCallback onTap})? watchlist;

  /// What Request says and may do, when it leads.
  final MediaPageRequest? request;

  /// Opens the request sheet, when a request can be made.
  final VoidCallback? onRequest;

  /// Opens Seerr's link to the title, when Seerr has it on the server.
  final VoidCallback? onWatch;

  /// Opens Seerr's link for a Watch that leads.
  final void Function(Uri url) onWatchAt;

  /// Opens the add sheet, for an Add that leads.
  final void Function(MediaLeadAdd lead)? onAdd;

  /// What stands in the lead's place when something else answers first:
  /// a request that waits on the operator. The buttons under it stay.
  final Widget? primary;
  final bool hasTrailer;
  final bool showManage;
  final String Function(MediaLeadPlay lead) serverName;

  @override
  Widget build(BuildContext context) {
    final label = switch (lead) {
      // A series plays the episode: `Resume S2 E3`, `Play S2 E4`.
      MediaLeadPlay(:final resume, episode: final episode?) =>
        '${resume ? 'Resume' : 'Play'} '
            '${formatArrEpisodeCode(episode.seasonNumber, episode.episodeNumber)}',
      MediaLeadPlay(:final resume) =>
        '${resume ? 'Resume' : 'Play'} on ${serverName(lead as MediaLeadPlay)}',
      MediaLeadAdd(:final arr) => 'Add to ${arr.title}',
      MediaLeadWatch(:final server) => 'Watch on ${server.title}',
      MediaLeadRequest() =>
        request?.watch?.label ?? request?.words.label ?? 'Request',
      MediaLeadCopy(:final status, :final connection) => resolveMediaAction(
        status,
        const MediaActionCapabilities(
          canSearch: true,
          canInteractiveSearch: true,
          canOpenQueue: true,
        ),
        serviceName: connection.service.title,
      ).label,
      MediaLeadTrailer() || MediaLeadNone() || MediaLeadWaiting() => null,
    };
    // Under an episode's Play, which one and how far: `The Second Cycle · 5
    // min left`, `Episode 4 · on Jellyfin`.
    final subtitle = switch (lead) {
      MediaLeadPlay(:final resume, episode: final episode?) => [
        if (episode.title.isNotEmpty) episode.title,
        if (resume)
          ?mediaTimeLeft(episode)
        else
          'on ${serverName(lead as MediaLeadPlay)}',
      ].join(dotSeparator),
      _ => null,
    };
    final trailerLeads = primary == null && lead is MediaLeadTrailer;
    final leadStyle = mediaLeadStyle(context, light);
    final watchlist = this.watchlist;
    final secondaries = <_Secondary>[
      if (hasTrailer && !trailerLeads)
        (
          text: 'Trailer',
          icon: Symbols.smart_display_rounded,
          filled: false,
          onPressed: onTrailer,
          spoken: null,
        ),
      // The watchlist of the user the Seerr connection acts as
      // (F-seerr-actas): the glyph fills while the title is on it.
      if (watchlist != null)
        (
          text: 'Watchlist',
          icon: Symbols.bookmark_rounded,
          filled: watchlist.on,
          onPressed: watchlist.onTap,
          // Heard as a state, since the glyph alone shows it.
          spoken: watchlist.on ? 'On your watchlist' : null,
        ),
      if (showManage)
        (
          text: 'Manage',
          icon: Symbols.tune_rounded,
          filled: false,
          onPressed: onManage,
          spoken: null,
        ),
    ];
    final onLead = switch (lead) {
      final MediaLeadPlay play => () => onPlay(play),
      final MediaLeadAdd add when onAdd != null => () => onAdd!(add),
      final MediaLeadWatch watch => () => onWatchAt(watch.url),
      MediaLeadRequest() when request?.watch != null => onWatch,
      MediaLeadRequest() when request?.words.open ?? false => onRequest,
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (primary case final primary?)
          primary
        else if (lead is MediaLeadWaiting)
          const ShimmerPlaceholder(height: DesignTokens.sizeButtonL)
        else if (label != null && label.isNotEmpty)
          // An account that may not ask for this kind keeps Request, dimmed
          // and tappable, and is told why.
          if (lead is MediaLeadRequest &&
              (request?.words.open ?? false) &&
              onRequest != null)
            RoleGatedAction.builder(
              verdict: request!.verdict,
              onTap: onRequest!,
              builder: (context, onPressed, annotate) => FilledButton(
                onPressed: onPressed,
                style: leadStyle,
                child: Row(
                  children: [
                    Expanded(child: annotate(Text(label))),
                    const Icon(
                      Symbols.add_rounded,
                      size: DesignTokens.sizeIcon,
                    ),
                  ],
                ),
              ),
            )
          else
            FilledButton(
              onPressed: onLead,
              style: leadStyle,
              child: Row(
                children: [
                  Expanded(
                    child: subtitle == null || subtitle.isEmpty
                        ? Text(label)
                        : Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.m,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label),
                                Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.meta.weight(FontWeight.w500),
                                ),
                              ],
                            ),
                          ),
                  ),
                  Icon(switch (lead) {
                    MediaLeadPlay() => Symbols.play_arrow_rounded,
                    MediaLeadAdd() => Symbols.add_rounded,
                    MediaLeadWatch() => Symbols.open_in_new_rounded,
                    MediaLeadRequest() when request?.watch != null =>
                      Symbols.open_in_new_rounded,
                    MediaLeadRequest() when !(request?.words.open ?? true) =>
                      request!.words.icon,
                    MediaLeadRequest() => Symbols.add_rounded,
                    _ => Symbols.arrow_forward_rounded,
                  }, size: DesignTokens.sizeIcon),
                ],
              ),
            )
        else if (trailerLeads)
          FilledButton.icon(
            onPressed: onTrailer,
            style: leadStyle,
            icon: const Icon(
              Symbols.smart_display_rounded,
              size: DesignTokens.sizeIcon,
            ),
            label: const Text('Trailer'),
          ),
        const SizedBox(height: AppSpacing.row),
        _SecondaryActions(secondaries),
      ],
    );
  }
}

/// One of them. [filled] is a glyph that shows a state: Symbols draws on and
/// off as one glyph, and the fill is the whole difference.
typedef _Secondary = ({
  String text,
  IconData icon,
  bool filled,
  VoidCallback? onPressed,
  String? spoken,
});

/// The quiet actions under the lead, side by side, each the same width.
///
/// They keep their glyphs while every label fits beside one; a phone too
/// narrow for `Watchlist` and its glyph drops the glyphs before it cuts a
/// word, and one too narrow even for the words (or a large reading size)
/// puts them one to a line.
class _SecondaryActions extends StatelessWidget {
  const _SecondaryActions(this.actions);

  final List<_Secondary> actions;

  static const double _glyph = DesignTokens.sizeIcon;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    Widget button(_Secondary action, {required bool glyph, bool clip = false}) {
      final (:text, :icon, :filled, :onPressed, :spoken) = action;
      final label = Text(
        text,
        semanticsLabel: spoken,
        maxLines: clip ? 1 : null,
        overflow: clip ? TextOverflow.ellipsis : null,
      );
      return glyph
          ? OutlinedButton.icon(
              onPressed: onPressed,
              icon: Icon(icon, size: _glyph, fill: filled ? 1 : 0),
              label: label,
            )
          : OutlinedButton(onPressed: onPressed, child: label);
    }

    Widget column() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, action) in actions.indexed) ...[
          if (index > 0) const SizedBox(height: AppSpacing.m),
          button(action, glyph: true),
        ],
      ],
    );

    if (mediaStacked(context)) return column();
    return LayoutBuilder(
      builder: (context, box) {
        final gaps = AppSpacing.row * (actions.length - 1);
        final each = (box.maxWidth - gaps) / actions.length;
        final style = OutlinedButtonTheme.of(context).style;
        final textStyle =
            style?.textStyle?.resolve(const {}) ??
            DefaultTextStyle.of(context).style;
        final padding =
            style?.padding?.resolve(const {})?.horizontal ??
            2 * AppSpacing.gutter;
        final scaler = MediaQuery.textScalerOf(context);
        final direction = Directionality.of(context);
        double widthOf(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: textStyle),
            textDirection: direction,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width;
        }

        final widest = actions
            .map((action) => widthOf(action.text))
            .reduce((a, b) => a > b ? a : b);
        // The glyph, and the gap Material keeps between it and the label.
        const glyphRoom = _glyph + AppSpacing.m;
        final glyph = widest + glyphRoom + padding <= each;
        if (!glyph && widest + padding > each) return column();
        return Row(
          children: [
            for (final (index, action) in actions.indexed) ...[
              if (index > 0) const SizedBox(width: AppSpacing.row),
              Expanded(child: button(action, glyph: glyph, clip: true)),
            ],
          ],
        );
      },
    );
  }
}

/// What Request says and may do on a page: the title's state in Seerr, the
/// control's words, and what the account may ask.
typedef MediaPageRequest = ({
  SeerrRequestGate gate,
  SeerrRequestWords words,
  GateVerdict verdict,
  ({String label, Uri url})? watch,
});

/// One line under the lead that says where a title stands: a 7 dot in its
/// tone, or the backlog's ring, then the sentence.
class MediaPageStateLine extends StatelessWidget {
  const MediaPageStateLine(this.text, {super.key, this.tone});

  final String text;

  /// The dot's tone; null draws the ring of something not there yet.
  final StatusTone? tone;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final tone = this.tone;
    final color = tone == null
        ? room.inkTertiary
        : statusToneColor(Theme.of(context).colorScheme, tone);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.s),
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tone == null ? null : color,
              border: tone == null
                  ? Border.all(color: color, width: 1.4)
                  : null,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.m),
        Expanded(
          child: Text(
            text,
            style: AppType.meta
                .weight(FontWeight.w400)
                .copyWith(color: room.inkSecondary),
          ),
        ),
      ],
    );
  }
}
