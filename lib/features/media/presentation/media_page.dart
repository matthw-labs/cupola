import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_breakpoints.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/capability/role_gate_provider.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/media/domain/media_copy_panel.dart';
import 'package:cupola/features/media/domain/media_reading.dart';
import 'package:cupola/features/media/domain/media_copies.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/title_light.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/bazarr/domain/models/bazarr_models.dart';
import 'package:cupola/features/discover/presentation/widgets/discover_videos_button.dart';
import 'package:cupola/features/media/presentation/media_episode_sheet.dart';
import 'package:cupola/features/media/presentation/media_report_row.dart';
import 'package:cupola/features/media/presentation/media_episodes_graph.dart';
import 'package:cupola/features/media/presentation/open_media.dart';
import 'package:cupola/features/emby/presentation/emby_provider.dart';
import 'package:cupola/features/plex/presentation/plex_provider.dart';
import 'package:cupola/features/release_search/domain/release_search_target.dart';
import 'package:cupola/features/release_search/presentation/release_search_entry.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/stream_web_url.dart';
import 'package:cupola/features/stream/presentation/play_with.dart';
import 'package:cupola/features/discover/presentation/widgets/discover_carousel.dart';
import 'package:cupola/features/discover/presentation/widgets/discover_cast_list.dart';
import 'package:cupola/features/discover/domain/seerr_request_gate.dart';
import 'package:cupola/features/discover/presentation/seerr_request_words.dart';
import 'package:cupola/features/discover/presentation/discover_detail_view_model.dart';
import 'package:cupola/features/discover/presentation/catalog_title_actions.dart'
    show seerrSendsToProvider;
import 'package:cupola/features/discover/presentation/widgets/request_bottom_sheet.dart';
import 'package:cupola/core/capability/role_gate.dart';
import 'package:cupola/features/discover/domain/seerr_grant.dart';
import 'package:cupola/features/discover/domain/seerr_server_facts.dart';
import 'package:cupola/features/media/domain/media_key.dart';
import 'package:cupola/features/media/domain/media_lead.dart';
import 'package:cupola/features/media/domain/operator_adds_via.dart';
import 'package:cupola/features/media/domain/media_row_view.dart';
import 'package:cupola/features/media/domain/media_rows.dart';
import 'package:cupola/features/media/domain/media_series.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/movies/domain/models/radarr_movie.dart';
import 'package:cupola/features/media/domain/media_removal.dart';
import 'package:cupola/features/media/presentation/media_parts.dart';
import 'package:cupola/features/media/presentation/media_watched_by.dart';
import 'package:cupola/features/media/presentation/media_series_manage.dart';
import 'package:cupola/features/media/presentation/media_series_sections.dart';
import 'package:cupola/features/media/presentation/media_add_sheet.dart';
import 'package:cupola/features/media/presentation/media_copy_panel_card.dart';
import 'package:cupola/features/media/presentation/media_decision_card.dart';
import 'package:cupola/features/media/presentation/media_facts_sections.dart';
import 'package:cupola/features/media/domain/media_facts.dart';
import 'package:cupola/features/import/presentation/manual_import_routes.dart';
import 'package:cupola/features/media/presentation/media_identity.dart';
import 'package:cupola/features/media/presentation/media_sources_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/discover/data/seerr_accounts.dart';
import 'package:cupola/features/discover/data/seerr_service.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/operator_adds_via_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/media/presentation/media_manage_parts.dart';
import 'package:cupola/features/media/presentation/media_manage_summaries.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/features/media/presentation/media_page_hero.dart';
import 'package:cupola/features/media/presentation/media_page_lead.dart';
import 'package:cupola/features/media/presentation/media_page_server.dart';

/// The canonical Media page: one title, the same page from every entry
/// point.
///
/// Four layers, top to bottom: who the title is (artwork, title, scores), the
/// one action that leads, what every connection holds ("On your server"),
/// and the operator's sections, closed. [focus] is the connection the page
/// was opened from: its copy leads when it needs something.
class MediaPage extends ConsumerStatefulWidget {
  const MediaPage({
    super.key,
    required this.mediaKey,
    this.focus,
    this.season,
    this.heroTag,
    this.posterUrl,
  });

  final MediaKey mediaKey;
  final String? focus;

  /// The season of a series the episodes open on, when the page was opened
  /// from a season or an episode (`?season=`; 0 is the specials). A season
  /// the series does not have asks for nothing.
  final int? season;

  /// The tag of the tile the page was opened from: its poster flies here.
  final String? heroTag;

  /// The poster that tile drew, standing in until the page has read who the
  /// title is, so the flight lands on a picture rather than a shimmer.
  final String? posterUrl;

  @override
  ConsumerState<MediaPage> createState() => _MediaPageState();
}

class _MediaPageState extends ConsumerState<MediaPage> {
  /// Where Manage scrolls to.
  final _manageKey = GlobalKey();

  /// Watchlist as the user just set it, and when: it stands until Seerr
  /// answers after that.
  ({bool on, DateTime at})? _watchlisted;

  /// The artwork the page has drawn: the title light is read from one of
  /// these only.
  final _drawn = <String>{};

  void _artDrawn(String url) {
    if (_drawn.contains(url)) return;
    // After the frame that drew it: a setState inside an image builder would
    // rebuild the tree that is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _drawn.add(url));
    });
  }

  MediaKey get mediaKey => widget.mediaKey;
  String? get focus => widget.focus;

  /// Plays [lead] at its item, in the app the viewer chooses for it.
  Future<void> _play(MediaLeadPlay lead) {
    final item = lead.episode ?? lead.item;
    return _playOn(lead.server, item.id, item.title);
  }

  /// Opens the item [itemId] on [server]: its own app when the viewer has
  /// several to choose from (`playWith`), its web client otherwise.
  Future<void> _playOn(
    ServiceInstance server,
    String itemId,
    String title,
  ) async {
    final machineId = switch (server.service) {
      ServiceKey.plex =>
        ref
            .read(plexCapabilitiesForProvider(server.id))
            .value
            ?.machineIdentifier,
      // Emby's link names the server too, and works when it does not answer.
      ServiceKey.emby => await _embyServerId(server.id),
      _ => null,
    };
    if (!mounted) return;
    // The web client at the address the server is reached at now.
    final target = streamItemWebUrl(
      service: server.service,
      baseUrl: ref.read(connectionReachProvider(server.id))?.url ?? '',
      itemId: itemId,
      serverId: machineId,
    );
    return playWith(
      context,
      ref,
      server: server,
      itemId: itemId,
      title: title,
      webUrl: target,
    );
  }

  Future<String?> _embyServerId(String instanceId) async {
    try {
      return await ref.read(embyServerIdProvider(instanceId).future);
    } catch (_) {
      return null;
    }
  }

  /// The Seerr "More like this" is read through: the first one set up, while
  /// the title has a TMDB id.
  String? _recommender(SettingsModel settings) {
    if (mediaKey.tmdbId == null) return null;
    return settings
        .instancesOf(ServiceKey.seerr)
        .where((instance) => instance.isConfigured)
        .firstOrNull
        ?.id;
  }

  /// Where [view]'s one way forward leads, for [row]: a setup form, the
  /// connection asked again, or its own form for the remedy a failure names.
  VoidCallback? _wayOf(
    MediaRow row,
    MediaRowView view, {
    required List<MediaRow> rows,
    required MediaIdentity? identity,
    required TitleLight? light,
  }) => switch (view.way) {
    null => null,
    MediaRowWay.addCopy => () => _add(
      MediaLeadAdd(row.service),
      [row],
      identity,
      light,
      retry: rows,
    ),
    MediaRowWay.setUp ||
    MediaRowWay.add => () => context.push(ServiceRoutes.setUp(row.service)),
    MediaRowWay.retry => () => retryMediaRow(ref, mediaKey, row),
    MediaRowWay.fix => () => context.push(
      ServiceRoutes.settingsForConnection(row.service, view.connectionId ?? ''),
    ),
    MediaRowWay.review => () async {
      await context.push(
        manualImportLocation(
          manualImportReviewPath,
          row.service,
          targetId: view.targetId,
          instanceId: view.connectionId,
        ),
      );
      if (mounted) retryMediaRow(ref, mediaKey, row);
    },
  };

  /// Adds the title to the Radarr or Sonarr chosen in the sheet, then reads
  /// each of them again: the row and the lead change with the answer.
  ///
  /// [rows] are the connections the sheet offers; [retry], the rows read
  /// again after, when they are more than those.
  Future<void> _add(
    MediaLeadAdd lead,
    List<MediaRow> rows,
    MediaIdentity? identity,
    TitleLight? light, {
    List<MediaRow>? retry,
    MediaPageRequest? requestInstead,
  }) async {
    final tmdbId = mediaKey.tmdbId;
    // Sonarr knows a series by TVDB's id; TMDB's stands in without it.
    final tvdbId = mediaKey.isMovie
        ? null
        : ref.read(mediaTvdbIdProvider(mediaKey)).value;
    final arrs = [
      for (final row in rows)
        if (row is MediaConnectionRow && row.service == lead.arr) row,
    ];
    if ((tmdbId ?? tvdbId) == null || arrs.isEmpty) return;
    final settings = ref.read(currentSettingsProvider);
    String name(ServiceInstance connection) =>
        settings.connectionTitle(connection.id, connection.service);
    final added = await showMediaAddSheet(
      context,
      arr: lead.arr,
      tmdbId: tmdbId,
      tvdbId: tvdbId,
      connections: [for (final row in arrs) row.connection],
      name: name,
      title: identity?.title ?? '',
      year: identity?.year,
      light: light,
      alternative: requestInstead == null
          ? null
          : (
              label: 'Request through Seerr instead',
              onTap: () =>
                  _request(requestInstead, identity, rows, light: light),
            ),
    );
    if (added == null || !mounted) return;
    SnackBarHelper.success(context, 'Added to ${name(added)}');
    for (final row in retry ?? arrs) {
      if (row is MediaConnectionRow && row.service == lead.arr) {
        retryMediaRow(ref, mediaKey, row);
      }
    }
  }

  /// What Request says and may do through [lead]'s Seerr: the title's state
  /// there, read as that Seerr numbers it, and what this account may ask.
  /// Null until that Seerr has answered.
  MediaPageRequest? _requestOf(MediaLeadRequest lead, List<MediaRow> rows) {
    final seerr = lead.seerr;
    MediaSeerrRecord? record;
    for (final row in rows) {
      if (row case MediaConnectionRow(
        :final connection,
        reading: MediaReadingAnswered(:final answer),
      ) when connection.id == seerr.id) {
        if (answer.value case final MediaSeerrRecord answered) {
          record = answered;
        }
      }
    }
    if (record == null) return null;
    final kind = mediaKey.isMovie ? SeerrMediaKind.movie : SeerrMediaKind.tv;
    final roleGate = ref.watch(roleGateProvider(seerr.id));
    // An account is offered 4K when it may ask for it; the key, when Seerr
    // has a 4K server for the kind.
    final has4k = roleGate.grant?.isApiKey == false
        ? roleGate.offers4k(kind)
        : record.arrServers?.any((server) => server.is4k) ?? false;
    final gate = seerrRequestGate(
      record.mediaInfo,
      isMovie: mediaKey.isMovie,
      seasons: mediaKey.isMovie
          ? const []
          : DiscoverDetailViewModel.of(record.details).seasons,
      numbering: ref.watch(mediaSeerrNumberingProvider(seerr.id)).value,
      has4kServer: has4k,
    );
    final arr = mediaKey.isMovie ? ServiceKey.radarr : ServiceKey.sonarr;
    final words = seerrRequestWords(
      gate,
      namesSeerr: roleGate.namesService(ServiceKey.seerr),
      namesArr: roleGate.namesService(arr),
      arrName: arr.title,
      arrTracks: _arrTracks(arr, rows),
    );
    // On the server by Seerr's word, with Seerr's link to it: watched there,
    // in the player Seerr is set up with.
    final link =
        stringOrNull(record.mediaInfo?['mediaUrl']) ??
        stringOrNull(record.mediaInfo?['mediaUrl4k']);
    final watchAt = gate.state == SeerrRequestState.available
        ? Uri.tryParse(link ?? '')
        : null;
    // The key's gate knows no server: its public settings name the player.
    final player = watchAt == null
        ? null
        : roleGate.server?.mediaServer ??
              ref.watch(seerrServerFactsProvider(seerr.id)).value?.mediaServer;
    return (
      gate: gate,
      words: words,
      verdict: words.open ? roleGate.requestAction(kind) : const Live(),
      // Seerr's field is server-controlled: `hasScheme` is true for
      // `intent:`, `file:` and `javascript:` too, and every other server URL
      // in the app goes through this allowlist before the OS sees it.
      watch: watchAt == null || !UrlUtils.isLaunchableWebUri(watchAt)
          ? null
          : (label: SeerrMediaServer.watchLabel(player), url: watchAt),
    );
  }

  /// Whether [arr] tracks the title, read from its own rows: true when any
  /// copy holds it, false when every copy answered without it, null while one
  /// has not answered.
  bool? _arrTracks(ServiceKey arr, List<MediaRow> rows) {
    var answered = false;
    for (final row in rows) {
      if (row is! MediaConnectionRow || row.service != arr) continue;
      if (row.reading case MediaReadingAnswered(:final answer)) {
        switch (answer.value) {
          case MediaRadarrCopy(movie: _?) || MediaSonarrCopy(series: _?):
            return true;
          case MediaRadarrCopy() || MediaSonarrCopy():
            answered = true;
          default:
            return null;
        }
      } else {
        return null;
      }
    }
    return answered ? false : null;
  }

  /// Opens Seerr's link to the title in its player.
  Future<void> _watch(Uri url) async {
    final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      SnackBarHelper.error(context, 'Could not open it');
    }
  }

  /// Opens the request sheet, then reads Seerr again.
  void _request(
    MediaPageRequest request,
    MediaIdentity? identity,
    List<MediaRow> rows, {
    TitleLight? light,
    ServiceKey? addInstead,
  }) {
    final tmdbId = mediaKey.tmdbId;
    if (tmdbId == null) return;
    AppBottomSheet.show<void>(
      context: context,
      title:
          'Request ${identity?.title ?? (mediaKey.isMovie ? 'movie' : 'series')}',
      subtitle: identity?.metaLine,
      // Closed as its sibling the add sheet is.
      showClose: true,
      builder: (_) => RequestBottomSheet(
        mediaId: tmdbId,
        mediaType: mediaKey.isMovie ? 'movie' : 'tv',
        copies: request.gate.copies,
        title: identity?.title,
        alternative: addInstead == null
            ? null
            : (
                label: 'Add to ${addInstead.title} instead',
                onTap: () =>
                    _add(MediaLeadAdd(addInstead), rows, identity, light),
              ),
        onRequestComplete: () {
          if (!mounted) return;
          SnackBarHelper.success(context, 'Request submitted');
          // Seerr passes an approved request on to the arr: its rows are
          // read again too, so the line under Requested and the arr's row say
          // the same thing.
          for (final row in rows) {
            if (row.service == ServiceKey.seerr ||
                row.service ==
                    (mediaKey.isMovie
                        ? ServiceKey.radarr
                        : ServiceKey.sonarr)) {
              retryMediaRow(ref, mediaKey, row);
            }
          }
        },
      ),
    );
  }

  /// Whether the title is on the watchlist of the user [seerrId] acts as,
  /// as that Seerr answered; null until it has.
  static ({bool on, DateTime at})? _onWatchlist(
    List<MediaRow> rows,
    String seerrId,
  ) {
    for (final row in rows) {
      if (row case MediaConnectionRow(
        :final connection,
        reading: MediaReadingAnswered(:final answer),
      ) when connection.id == seerrId) {
        if (answer.value case final MediaSeerrRecord record) {
          return (on: record.details['onUserWatchlist'] == true, at: answer.at);
        }
      }
    }
    return null;
  }

  /// Puts the title on that watchlist or takes it off: shown at once, then
  /// written, then Seerr read again; put back when the write failed.
  Future<void> _toggleWatchlist(
    String seerrId,
    bool on,
    MediaIdentity? identity,
    List<MediaRow> rows,
  ) async {
    final tmdbId = mediaKey.tmdbId;
    if (tmdbId == null) return;
    final mediaType = mediaKey.isMovie ? 'movie' : 'tv';
    setState(() => _watchlisted = (on: !on, at: DateTime.now()));
    final seerr = ref.read(seerrServiceForProvider(seerrId));
    try {
      if (on) {
        await seerr.removeFromWatchlist(tmdbId: tmdbId, mediaType: mediaType);
      } else {
        await seerr.addToWatchlist(
          tmdbId: tmdbId,
          mediaType: mediaType,
          title: identity?.title ?? '',
        );
      }
      if (!mounted) return;
      SnackBarHelper.success(
        context,
        on ? 'Taken off your watchlist' : 'On your watchlist',
      );
      for (final row in rows) {
        if (row.service == ServiceKey.seerr) retryMediaRow(ref, mediaKey, row);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _watchlisted = null);
      SnackBarHelper.error(
        context,
        on
            ? 'Could not take it off your watchlist'
            : 'Could not put it on your watchlist',
        detail: error,
      );
    }
  }

  /// The film [connectionId]'s Radarr holds, when it answered with one.
  static RadarrMovie? _radarrMovieOf(List<MediaRow> rows, String connectionId) {
    for (final row in rows) {
      if (row case MediaConnectionRow(
        :final connection,
        reading: MediaReadingAnswered(:final answer),
      ) when connection.id == connectionId) {
        if (answer.value case MediaRadarrCopy(:final movie?)) return movie;
      }
    }
    return null;
  }

  /// The pull: reads every row's connection again, and the queues a Radarr
  /// copy's download draws from. The spinner holds until those reads answer;
  /// each row shows its own failure.
  Future<void> _refreshTitle() async {
    final rows = ref.read(mediaRowsProvider(mediaKey));
    await Future.wait([
      for (final row in rows) retryMediaRow(ref, mediaKey, row),
      for (final row in rows)
        if (row is MediaConnectionRow && row.service == ServiceKey.radarr)
          if (_radarrMovieOf(rows, row.connection.id) case final movie?)
            readRadarrCopyQueueAgain(
              ref,
              connectionId: row.connection.id,
              movieId: movie.id,
            ),
    ]);
  }

  /// Reads every Radarr and Sonarr again, after something here changed what
  /// they hold.
  void _readArrsAgain(List<MediaRow> rows) {
    for (final row in rows) {
      if (row.service == ServiceKey.radarr ||
          row.service == ServiceKey.sonarr) {
        retryMediaRow(ref, mediaKey, row);
      }
    }
  }

  /// The episodes Bazarr follows for a series, and the Sonarr whose copy
  /// they are; null without them.
  ({String arr, List<BazarrEpisode> episodes})? _bazarrEpisodesOf(
    List<MediaRow> rows,
  ) {
    for (final row in rows) {
      if (row case MediaConnectionRow(
        reading: MediaReadingAnswered(:final answer),
      )) {
        if (answer.value case MediaBazarrCopy(
          :final arrConnectionId,
          :final episodes?,
        )) {
          return (arr: arrConnectionId, episodes: episodes);
        }
      }
    }
    return null;
  }

  /// One scroll step toward Manage while the list builds it: short and linear,
  /// so a long series reads as the page running down, not as a jump.
  static const Duration _manageStep = Duration(milliseconds: 120);

  /// Brings Manage into view.
  ///
  /// A long series builds its seasons first, and the list builds Manage only
  /// once it scrolls near it: until it has, the page runs down a screen at a
  /// time, then settles on the heading. A key with no context was a tap that
  /// did nothing (Manage on Grey's Anatomy, 11/10).
  Future<void> _toManage() async {
    final still = MediaQuery.disableAnimationsOf(context);
    final controller = PrimaryScrollController.maybeOf(context);
    for (var step = 0; _manageKey.currentContext == null && step < 60; step++) {
      // One list: the page's own (a pane beside a list keeps to itself).
      if (controller == null || controller.positions.length != 1) return;
      final position = controller.position;
      if (position.pixels >= position.maxScrollExtent) return;
      final next = math.min(
        position.pixels + position.viewportDimension,
        position.maxScrollExtent,
      );
      if (still) {
        position.jumpTo(next);
        await WidgetsBinding.instance.endOfFrame;
      } else {
        await position.animateTo(
          next,
          duration: _manageStep,
          curve: AppAnimation.linearCurve,
        );
      }
      if (!mounted) return;
    }
    final target = _manageKey.currentContext;
    if (target == null || !target.mounted) return;
    await Scrollable.ensureVisible(
      target,
      duration: still ? Duration.zero : AppAnimation.emphasized,
      curve: AppAnimation.standardCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = ref.watch(mediaRowsProvider(mediaKey));
    final audience = ref.watch(audienceProvider);
    final settings = ref.watch(currentSettingsProvider);
    final identity = MediaIdentity.of(rows);
    // The scores are Seerr's and the arrs': with neither set up, four dashes
    // would promise figures no source here can give.
    final scored = rows.any(
      (row) =>
          row is MediaConnectionRow &&
          const {
            ServiceKey.seerr,
            ServiceKey.radarr,
            ServiceKey.sonarr,
          }.contains(row.service),
    );
    // The operator's choice of how a title nobody holds is added, and whether
    // the Seerr that answered may take the request for it now. Read for the
    // operator only, and only once a Seerr has answered: until then the lead
    // has nothing to wait on that Seerr could change.
    final addsVia = audience == Audience.operator
        ? ref.watch(operatorAddsViaProvider)
        : OperatorAddsVia.seerr;
    final seerrRows = rows
        .whereType<MediaConnectionRow<MediaSeerrRecord>>()
        .toList(growable: false);
    final askable =
        audience == Audience.operator &&
        seerrRows.any((row) => row.reading is MediaReadingAnswered);
    final seerrKind = mediaKey.isMovie
        ? SeerrMediaKind.movie
        : SeerrMediaKind.tv;
    final seerrArr = mediaKey.isMovie ? ServiceKey.radarr : ServiceKey.sonarr;
    final sendsTo = askable ? ref.watch(seerrSendsToProvider(seerrArr)) : null;
    final mayAsk = {
      for (final row in seerrRows)
        row.connection.id:
            ref
                    .watch(roleGateProvider(row.connection.id))
                    .requestAction(seerrKind)
                is Live,
    };
    bool? Function(ServiceInstance seerr)? seerrMayRequest;
    if (askable) {
      seerrMayRequest = (seerr) {
        if (!(mayAsk[seerr.id] ?? false)) return false;
        return switch (sendsTo) {
          AsyncData(value: final sends) => sends,
          AsyncError() => false,
          _ => null,
        };
      };
    }
    final lead = resolveMediaLead(
      rows,
      audience: audience,
      focus: focus,
      addsVia: addsVia,
      seerrMayRequest: seerrMayRequest,
    );
    // The requester reads the players' rows only, and none that says how to
    // set one up.
    final shown = [
      for (final row in rows)
        if (audience == Audience.operator ||
            (row is MediaConnectionRow && row.service.isMediaServer))
          row,
    ];
    // The one image that lights the room: the backdrop, else the poster. Until
    // it is read, and for artwork with too little chroma, the lamp.
    // It is read once the page has drawn that picture: it comes from the same
    // cache then, and a picture that never arrives leaves the lamp on.
    final lightSource = identity?.backdropUrl ?? identity?.posterUrl;
    final lit = _drawn.contains(lightSource) ? lightSource : null;
    final light = lit == null ? null : ref.watch(titleLightProvider(lit)).value;
    final now = DateTime.now();
    // Each row with what it draws: a row with nothing to show (Bazarr's,
    // which Manage carries) is not counted among the services either.
    final drawn = [
      for (final row in shown)
        (
          row,
          mediaRowViews(
            row,
            title: (connection) =>
                settings.connectionTitle(connection.id, connection.service),
            now: now,
            rows: rows,
          ),
        ),
    ];
    final views = [
      for (final (row, rowViews) in drawn)
        for (final view in rowViews)
          MediaPageServerRow(
            view,
            onTap: _wayOf(
              row,
              view,
              rows: rows,
              identity: identity,
              light: light,
            ),
          ),
    ];
    // The title's downloads, read from the queue. Nothing while the queue has
    // not answered, and nothing once it failed. The copy panel that leads
    // already speaks for its own download, so that one is not listed twice:
    // its panel opens it instead.
    // The queue is the operator's: a requester reads none of the arrs, so it is
    // not even asked.
    final queueRead = audience == Audience.operator
        ? ref.watch(servicesQueueProvider)
        : null;
    final queued = queueRead == null || queueRead.hasError
        ? const <ServiceQueueItem>[]
        : queueRead.value?.items ?? const <ServiceQueueItem>[];
    final panelCopy = lead is MediaLeadCopy
        ? _radarrMovieOf(rows, lead.connection.id)
        : null;
    bool isPanelDownload(ServiceQueueItem item) =>
        panelCopy != null &&
        lead is MediaLeadCopy &&
        item.service == ServiceKey.radarr &&
        item.instanceId == lead.connection.id &&
        item.mediaId == panelCopy.id;
    // The panel is about one download of the copy, and opens that one; any
    // other of the same copy is listed.
    final panelDownload =
        lead is MediaLeadCopy &&
            panelCopy != null &&
            lead.status.pipeline != null
        ? mediaPanelDownload(
            queued.where(isPanelDownload).toList(),
            mediaCopyDownload(
              ref
                      .watch(
                        mediaRadarrQueueProvider((
                          connectionId: lead.connection.id,
                          movieId: panelCopy.id,
                        )),
                      )
                      .value ??
                  const [],
              lead.status,
            ).record,
          )
        : queued.where(isPanelDownload).firstOrNull;
    final titleDownloads = [
      for (final item in mediaPageTitleDownloads(rows, queued))
        if (!identical(item, panelDownload)) item,
    ];
    final request = lead is MediaLeadRequest ? _requestOf(lead, rows) : null;
    // The request the add sheet may offer instead, read here, where the page
    // watches Seerr.
    final addRequest = lead is MediaLeadAdd && lead.alternative != null
        ? _requestOf(MediaLeadRequest(lead.alternative!), rows)
        : null;
    // A series: its seasons and episodes, and the next one to air.
    final seasons = mediaKey.isMovie
        ? const <MediaSeason>[]
        : mediaSeasonsOf(rows, audience: audience, now: now, focus: focus);
    final nextAiring = mediaKey.isMovie
        ? null
        : mediaNextAiringOf(rows, now: now);
    // The graph reads TMDB's votes through the first Seerr that answered.
    final graphSource = mediaKey.isMovie ? null : _graphSource(rows);
    final region = ref.watch(regionProvider);
    // The requests that wait on the operator, answered from here: in the
    // lead's place while the title is on no server, under the lead otherwise.
    final decisions = audience == Audience.operator
        ? [
            for (final pending in mediaPendingRequests(rows))
              if (ref
                  .watch(roleGateProvider(pending.seerr.id))
                  .operatorAction(SeerrAbility.approve)
                  .isDrawn)
                pending,
          ]
        : const <MediaPendingRequest>[];
    final decisionLeads =
        decisions.isNotEmpty &&
        switch (lead) {
          MediaLeadAdd() ||
          MediaLeadRequest() ||
          MediaLeadTrailer() ||
          MediaLeadNone() => true,
          _ => false,
        };
    // Watchlist is Seerr's, kept for the user the connection acts as: no
    // Seerr, no Watchlist.
    final watchlistSeerr = _recommender(settings);
    final answeredWatchlist = watchlistSeerr == null
        ? null
        : _onWatchlist(rows, watchlistSeerr);
    final chosen = _watchlisted;
    final watchlisted =
        chosen != null &&
            (answeredWatchlist == null ||
                !answeredWatchlist.at.isAfter(chosen.at))
        ? chosen.on
        : answeredWatchlist?.on;
    // Under the buttons, what a request means now: why there is none to make,
    // what one would add, or for the requester, that the title is not there.
    final requestLine =
        request == null || request.watch != null || decisions.isNotEmpty
        ? null
        : request.words.reason ??
              request.verdict.reason ??
              request.words.adds ??
              (audience == Audience.requester
                  ? 'Not on the server yet.'
                  : null);
    // Manage is the operator's, and only when there is something to manage.
    final manage = audience == Audience.operator
        ? _manage(rows, settings)
        : const <Widget>[];
    final room = CupolaRoom.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final waiting = rows.any(
      (row) => row is MediaConnectionRow && row.reading is MediaReadingWaiting,
    );
    // Nobody can say who the title is while the Seerr that would did not
    // answer: a session that ended makes the page the way to sign in again,
    // as every Seerr page is; for the requester, who reads no rows, any
    // failure is the page, in her words.
    final silentSeerr = identity != null || waiting
        ? null
        : rows
              .whereType<MediaConnectionRow<MediaSeerrRecord>>()
              .where(
                (row) => switch (row.reading) {
                  MediaReadingFailed(:final failure) =>
                    failure == ServiceFailureReason.sessionEnded ||
                        audience == Audience.requester,
                  _ => false,
                },
              )
              .firstOrNull;
    final silence = switch (silentSeerr?.reading) {
      MediaReadingFailed(:final failure, :final gateway) => ClassifiedFailure(
        failure,
        gateway: gateway,
      ),
      _ => null,
    };

    final page = LayoutBuilder(
      builder: (context, box) {
        // The page's own width, not the window's: in a tablet's detail
        // pane it is a phone's column, full screen it takes two tracks.
        final column = (box.maxWidth - 2 * AppSpacing.gutter).clamp(
          0.0,
          AppBreakpoints.contentWell,
        );
        final gutter = (box.maxWidth - column) / 2;
        final head = <Widget>[
          // The back plate floats here, pinned (`MediaPinnedPlates`).
          const SizedBox(height: MediaPinnedPlates.reserve),
          const SizedBox(height: AppSpacing.l),
          MediaPageHero(
            onArtDrawn: _artDrawn,
            backdropHeight: (column / 2.6).clamp(214, 420),
            identity: identity,
            kind: mediaKey.kind,
            heroTag: widget.heroTag,
            posterUrl: widget.posterUrl,
            waiting: identity == null && waiting,
            marks: mediaFormatMarks(rows),
            light: light,
          ),
        ];
        final act = <Widget>[
          if (scored) ...[
            const SizedBox(height: AppSpacing.gutter),
            MediaPageScores(
              scores: mediaScoresOf(rows, identity),
              showMetacritic: audience == Audience.operator,
              series: !mediaKey.isMovie,
            ),
          ],
          const SizedBox(height: AppSpacing.slabY),
          // A Radarr copy that needs something says so where the lead
          // stands, and what can be done.
          if (lead case MediaLeadCopy(
            :final connection,
            :final status,
          ) when _radarrMovieOf(rows, connection.id) != null)
            MediaCopyPanelCard(
              connection: connection,
              name: settings.connectionTitle(connection.id, connection.service),
              movie: _radarrMovieOf(rows, connection.id)!,
              status: status,
              onChanged: () => _readArrsAgain(rows),
              onOpenDownload: panelDownload == null
                  ? null
                  : () => context.openDownload(panelDownload),
            )
          else
            MediaPageLeadBar(
              lead: lead,
              light: light,
              onPlay: _play,
              onTrailer: identity?.videos.isNotEmpty ?? false
                  ? () => DiscoverVideosButton.show(context, identity!.videos)
                  : null,
              onManage: _toManage,
              watchlist: watchlistSeerr == null || watchlisted == null
                  ? null
                  : (
                      on: watchlisted,
                      onTap: () => _toggleWatchlist(
                        watchlistSeerr,
                        watchlisted,
                        identity,
                        rows,
                      ),
                    ),
              request: request,
              onRequest: request == null
                  ? null
                  : () => _request(
                      request,
                      identity,
                      rows,
                      light: light,
                      addInstead: lead is MediaLeadRequest
                          ? lead.alternative
                          : null,
                    ),
              onWatch: request?.watch == null
                  ? null
                  : () => _watch(request!.watch!.url),
              onWatchAt: _watch,
              onAdd: (lead) =>
                  _add(lead, rows, identity, light, requestInstead: addRequest),
              hasTrailer: identity?.videos.isNotEmpty ?? false,
              showManage: manage.isNotEmpty,
              primary: decisionLeads
                  ? _decisionCards(
                      decisions,
                      title: identity?.title ?? '',
                      leads: true,
                      light: light,
                      rows: rows,
                    )
                  : null,
              serverName: (lead) =>
                  settings.connectionTitle(lead.server.id, lead.server.service),
            ),
          // A title that is downloading leads to its download's own page, right
          // under the lead.
          if (titleDownloads.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.l),
            MediaPageTitleDownloads(items: titleDownloads),
          ],
          if (decisions.isNotEmpty && !decisionLeads) ...[
            const SizedBox(height: AppSpacing.l),
            _decisionCards(
              decisions,
              title: identity?.title ?? '',
              leads: false,
              light: light,
              rows: rows,
            ),
          ],
          if (nextAiring != null) ...[
            const SizedBox(height: AppSpacing.l),
            MediaNextAiringCard(
              next: nextAiring,
              now: now,
              operator: audience == Audience.operator,
            ),
          ],
          if (requestLine != null) ...[
            const SizedBox(height: AppSpacing.l),
            MediaPageStateLine(
              requestLine,
              tone: switch (request?.gate.state) {
                SeerrRequestState.waitingForApproval ||
                SeerrRequestState.onItsWay => StatusTone.info,
                SeerrRequestState.failed => StatusTone.warning,
                SeerrRequestState.available => StatusTone.success,
                SeerrRequestState.blocklisted => StatusTone.neutral,
                // Not there yet: the backlog's ring.
                _ => null,
              },
            ),
          ],
          // The requester's way to report a problem, and her own latest
          // report: only where Seerr says the title is on the server.
          if (audience == Audience.requester)
            MediaReportSection.requester(scope: (key: mediaKey, focus: focus)),
        ];
        final serve = <Widget>[
          // The requester's line already says the title is not there, or
          // where her request stands: the players' rows would repeat it.
          if (views.isNotEmpty &&
              !(audience == Audience.requester && requestLine != null)) ...[
            MediaHeading(
              'On your server',
              trailing: _servicesCount([
                for (final (row, rowViews) in drawn)
                  if (rowViews.isNotEmpty) row,
              ]),
            ),
            MediaGroup(children: views),
          ],
          // The operator's reported problems and the way to report one.
          if (audience == Audience.operator)
            MediaReportSection.operator(scope: (key: mediaKey, focus: focus)),
          if (graphSource case (:final seerr, :final tvId, :final numbers))
            MediaEpisodesGraphPanel(
              connectionId: seerr,
              tvId: tvId,
              seasons: numbers,
              light: light,
              upcoming: switch (nextAiring) {
                final next? when next.premiere => (
                  season: next.season,
                  day: mediaAiringDay(next, now),
                ),
                _ => null,
              },
              onOpen: () => _openGraph(
                seerr: seerr,
                tvId: tvId,
                numbers: numbers,
                seasons: seasons,
                rows: rows,
                title: identity?.title ?? '',
                light: light,
                operator: audience == Audience.operator,
              ),
            ),
          if (seasons.isNotEmpty) ...[
            const MediaHeading('Episodes'),
            MediaEpisodes(
              key: ValueKey(('episodes', mediaKey)),
              seasons: seasons,
              initialSeason: _initialSeason(lead, seasons),
              onSearchMissing: audience == Audience.operator
                  ? (season) => _searchMissing(season, rows)
                  : null,
              onOpen: (episode) => _openEpisode(
                episode,
                seasons: seasons,
                rows: rows,
                title: identity?.title ?? '',
                light: light,
                operator: audience == Audience.operator,
              ),
            ),
          ],
          ...manage,
          // The operator's, and only where Tracearr answered.
          if (audience == Audience.operator) MediaWatchedBy(mediaKey: mediaKey),
          if (mediaWatchProvidersOf(rows, region) case final providers?) ...[
            MediaHeading('Where to watch', trailing: regionName(region)),
            MediaWatchProviders(providers: providers),
          ],
        ];
        final overview = identity?.overview ?? '';
        final credits = identity?.creditsLine ?? '';
        final reference = <Widget>[
          // The story and who made it open the reference layer under a
          // heading of their own: a paragraph with none read as a stray line
          // between Where to watch and Release dates.
          if (overview.isNotEmpty || credits.isNotEmpty)
            const MediaHeading('About'),
          if (overview.isNotEmpty)
            Text(overview, style: AppType.body.copyWith(color: room.ink)),
          if (credits.isNotEmpty) ...[
            if (overview.isNotEmpty) const SizedBox(height: AppSpacing.l),
            Text(
              credits,
              style: AppType.meta.copyWith(color: room.inkSecondary),
            ),
          ],
          if (mediaKey.isMovie)
            if (mediaReleasesOf(rows, region) case final releases?) ...[
              MediaHeading(
                'Release dates',
                trailing: switch (releases.region) {
                  final code? => regionName(code),
                  null => null,
                },
              ),
              MediaReleaseDates(releases: releases),
            ],
          if (identity?.cast.isNotEmpty ?? false) ...[
            const MediaHeading('Cast'),
            DiscoverCastList(cast: identity!.cast, padding: EdgeInsets.zero),
          ],
          if (identity?.collection case final collection?) ...[
            const SizedBox(height: AppSpacing.section),
            MediaPageCollectionBand(
              collection: collection,
              held: switch (_recommender(settings)) {
                final seerr? =>
                  ref
                      .watch(
                        mediaCollectionHeldProvider((
                          connectionId: seerr,
                          collectionId: collection.id,
                        )),
                      )
                      .value,
                null => null,
              },
            ),
          ],
        ];
        final recommendations = switch (_recommender(settings)) {
          final seerr? => ref.watch(
            mediaRecommendationsProvider((key: mediaKey, connectionId: seerr)),
          ),
          null => null,
        };
        final more = <Widget>[
          // A Seerr that did not answer says so once, on its row or as
          // the page: More like this steps aside rather than say it again.
          if (recommendations != null && !recommendations.hasError) ...[
            const SizedBox(height: AppSpacing.section),
            // Across the page, its first poster on the column's line.
            DiscoverCarousel(
              title: 'More like this',
              sectionId: 'media-more-like-this',
              inset: gutter,
              forcedMediaType: mediaKey.isMovie ? 'movie' : 'tv',
              items: recommendations,
            ),
          ],
        ];
        if ((silentSeerr, silence) case (final row?, final failure?)) {
          return MediaPinnedPlates(
            inset: gutter,
            child: CustomScrollView(
              primary: true,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    top + AppSpacing.l,
                    gutter,
                    0,
                  ),
                  sliver: SliverToBoxAdapter(child: head.first),
                ),
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: AppErrorState(
                    service: ServiceKey.seerr,
                    instanceId: row.connection.id,
                    error: failure,
                    onRetry: failureRetryHelps(failure.reason)
                        ? () => retryMediaRow(ref, mediaKey, row)
                        : null,
                  ),
                ),
              ],
            ),
          );
        }
        // Clear of the floating bar, which grows with the reading size;
        // where there is none, a margin.
        final bottom = math.max(
          AppSpacing.x4l,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        );
        // The route's primary list, on every platform: Manage and a tap on
        // the status bar both find it there.
        return MediaPinnedPlates(
          inset: gutter,
          child: RefreshIndicator(
            onRefresh: _refreshTitle,
            child: CustomScrollView(
              primary: true,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    top + AppSpacing.l,
                    gutter,
                    more.isEmpty ? bottom : 0,
                  ),
                  sliver: SliverList.list(
                    children: [
                      ...head,
                      if (box.maxWidth >= AppBreakpoints.touchRail)
                        // Two tracks: who the title is and what to do with it
                        // on the left, the servers and Manage beside it.
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [...act, ...reference],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.x2l),
                            SizedBox(
                              width: mediaPageSideTrack,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: serve,
                              ),
                            ),
                          ],
                        )
                      else ...[
                        ...act,
                        ...serve,
                        ...reference,
                      ],
                    ],
                  ),
                ),
                if (more.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.only(bottom: bottom),
                    sliver: SliverList.list(children: more),
                  ),
              ],
            ),
          ),
        );
      },
    );
    return MediaRoom(light: light, child: page);
  }

  /// The season the episodes open on: the one the page was asked for (a
  /// season or an episode opened it) when the series has it, else the one
  /// Play would continue, else the latest with an episode that has aired,
  /// else the first.
  int _initialSeason(MediaLead lead, List<MediaSeason> seasons) {
    final asked = widget.season;
    if (asked != null && seasons.any((season) => season.number == asked)) {
      return asked;
    }
    if (lead case MediaLeadPlay(
      episode: StreamItem(:final seasonNumber?),
    ) when seasons.any((season) => season.number == seasonNumber)) {
      return seasonNumber;
    }
    final aired = [
      for (final season in seasons)
        if (season.number > 0 &&
            season.episodes.any(
              (episode) => episode.state != StateWord.notAired.label,
            ))
          season.number,
    ];
    return aired.lastOrNull ?? seasons.first.number;
  }

  /// The Seerr whose record names the series' seasons, the series' TMDB id,
  /// and the seasons TMDB lists episodes for; null without one.
  ({String seerr, int tvId, List<int> numbers})? _graphSource(
    List<MediaRow> rows,
  ) {
    final tvId = mediaKey.tmdbId;
    if (tvId == null) return null;
    for (final row in rows) {
      if (row case MediaConnectionRow(
        :final connection,
        reading: MediaReadingAnswered(:final answer),
      ) when answer.value is MediaSeerrRecord) {
        final model = DiscoverDetailViewModel.of(
          (answer.value as MediaSeerrRecord).details,
        );
        final numbers = [
          for (final season in model.seasons)
            if (season.seasonNumber > 0 && season.episodeCount > 0)
              season.seasonNumber,
        ];
        return numbers.isEmpty
            ? null
            : (seerr: connection.id, tvId: tvId, numbers: numbers);
      }
    }
    return null;
  }

  /// Opens the episodes graph; its best episode opens that episode's sheet.
  void _openGraph({
    required String seerr,
    required int tvId,
    required List<int> numbers,
    required List<MediaSeason> seasons,
    required List<MediaRow> rows,
    required String title,
    required TitleLight? light,
    required bool operator,
  }) {
    AppBottomSheet.showScrollable<void>(
      context: context,
      title: 'Episodes graph',
      subtitle: [if (title.isNotEmpty) title, 'TMDB votes'].join(dotSeparator),
      showClose: true,
      initialSize: 0.92,
      minSize: 0.5,
      builder: (sheet, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        children: [
          MediaEpisodesGraphSheet(
            connectionId: seerr,
            tvId: tvId,
            seasonNumbers: numbers,
            seasons: seasons,
            light: light,
            onOpenEpisode: (season, number) {
              final episode = [
                for (final s in seasons)
                  for (final e in s.episodes)
                    if (e.season == season && e.number == number) e,
              ].firstOrNull;
              if (episode == null) return;
              Navigator.of(sheet).pop();
              _openEpisode(
                episode,
                seasons: seasons,
                rows: rows,
                title: title,
                light: light,
                operator: operator,
              );
            },
          ),
        ],
      ),
    );
  }

  /// Opens [episode]'s sheet, bound to the Sonarr, the Seerr and the media
  /// server the page reads.
  void _openEpisode(
    MediaEpisode episode, {
    required List<MediaSeason> seasons,
    required List<MediaRow> rows,
    required String title,
    required TitleLight? light,
    required bool operator,
  }) {
    final settings = ref.read(currentSettingsProvider);
    String name(ServiceInstance c) => settings.connectionTitle(c.id, c.service);
    MediaEpisodeSonarr? sonarr;
    String? seerr;
    MediaEpisodeServer? server;
    for (final row in rows) {
      if (row case MediaConnectionRow(
        :final connection,
        reading: MediaReadingAnswered(:final answer),
      )) {
        switch (answer.value) {
          case MediaSonarrCopy(:final series?)
              when sonarr == null || connection.id == focus:
            sonarr = (
              connection: connection,
              name: name(connection),
              seriesId: series.id,
              profileId: series.qualityProfileId,
            );
          case MediaSeerrRecord():
            seerr ??= connection.id;
          case MediaStreamCopy(episodes: _?)
              when server == null || connection.id == focus:
            server = (connection: connection, name: name(connection));
        }
      }
    }
    // Bazarr follows one Sonarr: its languages, when it is the one shown.
    final bazarr = _bazarrEpisodesOf(rows);
    final subtitles = bazarr == null || bazarr.arr != sonarr?.connection.id
        ? null
        : {for (final e in bazarr.episodes) e.sonarrEpisodeId: e};
    final tvId = mediaKey.tmdbId;
    AppBottomSheet.showScrollable<void>(
      context: context,
      initialSize: 0.92,
      minSize: 0.5,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        children: [
          MediaEpisodeSheet(
            seriesTitle: title,
            seasons: seasons,
            season: episode.season,
            number: episode.number,
            operator: operator,
            sonarr: sonarr,
            seerr: seerr == null || tvId == null
                ? null
                : (connectionId: seerr, tvId: tvId),
            report: (key: mediaKey, focus: focus),
            server: server,
            subtitles: subtitles,
            light: light,
            onPlay: (item) {
              final on = server;
              if (on != null) _playOn(on.connection, item.id, item.title);
            },
            onChanged: () {
              if (!mounted) return;
              for (final row in ref.read(mediaRowsProvider(mediaKey))) {
                if (row.service == ServiceKey.sonarr) {
                  retryMediaRow(ref, mediaKey, row);
                }
              }
            },
          ),
        ],
      ),
    );
  }

  /// Asks the Sonarr that tracks the series for [season]'s missing episodes.
  Future<void> _searchMissing(MediaSeason season, List<MediaRow> rows) async {
    final sonarr = [
      for (final row in rows)
        if (row
            case MediaConnectionRow(
              :final connection,
              reading: MediaReadingAnswered(:final answer),
            )
            when answer.value is MediaSonarrCopy &&
                (answer.value as MediaSonarrCopy).series != null)
          connection,
    ];
    final connection =
        sonarr.where((c) => c.id == focus).firstOrNull ?? sonarr.firstOrNull;
    if (connection == null) return;
    final name = ref
        .read(currentSettingsProvider)
        .connectionTitle(connection.id, connection.service);
    final missing = season.missing;
    try {
      await ref.read(sonarrServiceForProvider(connection.id)).searchEpisodes([
        for (final e in missing) ?e.sonarrId,
      ]);
      if (!mounted) return;
      SnackBarHelper.success(
        context,
        missing.length == 1
            ? '$name is searching for it'
            : '$name is searching for the ${missing.length}',
      );
    } catch (error) {
      if (mounted) {
        SnackBarHelper.error(
          context,
          'Could not ask $name to search',
          detail: error,
        );
      }
    }
  }

  /// The requests waiting on the operator, one card each; only the first
  /// may lead.
  Widget _decisionCards(
    List<MediaPendingRequest> decisions, {
    required String title,
    required bool leads,
    required TitleLight? light,
    required List<MediaRow> rows,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, pending) in decisions.indexed) ...[
        if (index > 0) const SizedBox(height: AppSpacing.l),
        MediaDecisionCard(
          pending: pending,
          title: title,
          leads: leads && index == 0,
          light: light,
          // An answer changes Seerr's record, and an approval the arr's.
          onDecided: () {
            if (!mounted) return;
            for (final row in ref.read(mediaRowsProvider(mediaKey))) {
              if (row.service == ServiceKey.seerr ||
                  row.service == ServiceKey.radarr ||
                  row.service == ServiceKey.sonarr) {
                retryMediaRow(ref, mediaKey, row);
              }
            }
          },
        ),
      ],
    ],
  );

  /// `4 services`: the services the rows speak for, each once.
  String _servicesCount(List<MediaRow> rows) {
    final services = {
      for (final row in rows)
        if (row is MediaConnectionRow) row.service,
    };
    return services.length == 1 ? '1 service' : '${services.length} services';
  }

  /// The operator's sections, closed: each says what it holds in one line
  /// ([mediaManageSummaries]).
  List<Widget> _manage(List<MediaRow> rows, SettingsModel settings) {
    final seerr = _seerrManage(rows, settings);
    List<Widget> onlySeerr() => seerr.isEmpty
        ? const []
        : [
            MediaHeading('Manage', key: _manageKey),
            MediaGroup(children: seerr),
          ];
    if (!mediaKey.isMovie) {
      final held = [
        for (final row in rows)
          if (row case MediaConnectionRow(
            :final connection,
            reading: MediaReadingAnswered(:final answer),
          ))
            if (answer.value case MediaSonarrCopy(
              :final series?,
              :final episodes,
            ))
              (
                connection: connection,
                name: settings.connectionTitle(
                  connection.id,
                  connection.service,
                ),
                series: series,
                episodes: episodes,
              ),
      ];
      if (held.isEmpty) return onlySeerr();
      return [
        MediaHeading('Manage', key: _manageKey),
        MediaSeriesManage(
          copies: held,
          title: MediaIdentity.of(rows)?.title ?? '',
          mediaKey: mediaKey,
          subtitles: _bazarrEpisodesOf(rows),
          onChanged: () => _readArrsAgain(rows),
          more: seerr,
        ),
      ];
    }
    final summaries = mediaManageSummaries(
      rows,
      title: (connection) =>
          settings.connectionTitle(connection.id, connection.service),
    );
    if (summaries == null) return onlySeerr();
    final searches = [
      for (final row in rows)
        if (row case MediaConnectionRow(
          :final connection,
          reading: MediaReadingAnswered(:final answer),
        ))
          if (answer.value case MediaRadarrCopy(:final movie?))
            (
              name: settings.connectionTitle(connection.id, connection.service),
              target: ReleaseSearchTarget.movie(
                movieId: movie.id,
                label: truncateTitle(movie.title),
              ).stampedWith(connection.id),
            ),
    ];
    final held = [
      for (final row in rows)
        if (row case MediaConnectionRow(
          :final connection,
          reading: MediaReadingAnswered(:final answer),
        ))
          if (answer.value case MediaRadarrCopy(:final movie?))
            (
              name: settings.connectionTitle(connection.id, connection.service),
              target: (connection: connection, movie: movie),
            ),
    ];
    final title = MediaIdentity.of(rows)?.title ?? '';
    void remove(_RadarrHeld copy) => _remove(
      copy,
      title: title,
      keeping: [
        for (final other in held)
          if (other.target != copy && other.target.movie.hasFile) other.name,
      ],
    );
    return [
      MediaHeading('Manage', key: _manageKey),
      MediaGroup(
        children: [
          MediaManageRow(
            title: 'Files & quality',
            summary: summaries.files,
            body: (context) => MediaPageFiles(
              rows: rows,
              settings: settings,
              onChanged: () => _readArrsAgain(rows),
            ),
          ),
          MediaManageRow(
            title: 'History',
            summary: summaries.history,
            body: (context) => MediaPageHistory(rows: rows, settings: settings),
          ),
          if (summaries.subtitles case final subtitles?)
            MediaManageRow(
              title: 'Subtitles',
              summary: subtitles,
              body: (context) =>
                  MediaPageSubtitles(rows: rows, settings: settings),
            ),
          MediaManageRow(
            title: 'Choose a release',
            summary: summaries.search,
            // One copy: the row is the way in. More: it opens on the copies,
            // and the search goes to the one chosen.
            onTap: searches.length == 1
                ? () => showReleaseSearch(context, ref, searches.single.target)
                : null,
            body: searches.length > 1
                ? (context) => MediaCopyChoices<ReleaseSearchTarget>(
                    verb: 'Choose a release on',
                    copies: searches,
                    onChoose: (target) =>
                        showReleaseSearch(context, ref, target),
                  )
                : null,
          ),
          if (held case [final copy])
            MediaManageRow(
              title: 'Remove from ${copy.name}',
              summary: copy.target.movie.monitored
                  ? 'Stops ${copy.name} looking for it'
                  : 'Stops ${copy.name} tracking it',
              onTap: () => remove(copy.target),
            )
          else if (held.isNotEmpty)
            MediaManageRow(
              title: 'Remove a copy',
              summary: _names([for (final copy in held) copy.name]),
              body: (context) => MediaCopyChoices<_RadarrHeld>(
                verb: 'Remove from',
                copies: held,
                onChoose: remove,
              ),
            ),
          ...seerr,
        ],
      ),
    ];
  }

  /// Manage's rows that go through Seerr, after the arrs' own: removing a
  /// copy from a server only Seerr reaches, then clearing the title from each
  /// Seerr that has a record of it. Each Seerr's account decides: a row it
  /// may not act on says why, and does nothing.
  List<Widget> _seerrManage(List<MediaRow> rows, SettingsModel settings) {
    final title = MediaIdentity.of(rows)?.title ?? '';
    String nameOf(ServiceInstance connection) =>
        settings.connectionTitle(connection.id, connection.service);
    String? cannot(ServiceInstance seerr) => switch (ref
        .watch(roleGateProvider(seerr.id))
        .operatorAction(SeerrAbility.manageMedia)) {
      Live() => null,
      Dimmed(:final reason) => reason,
      Absent() => '',
    };
    Widget act({
      required String label,
      required String summary,
      required String? reason,
      required VoidCallback onTap,
    }) => MediaManageRow(
      title: label,
      summary: reason ?? summary,
      onTap: reason == null ? onTap : null,
    );
    return [
      for (final row in rows)
        if (row case MediaThroughSeerrRow(
          :final seerr,
          :final copy,
          :final mediaInfo,
        ))
          if ((intOrNull(mediaInfo?['id']), cannot(seerr)) case (
            final mediaId?,
            final reason,
          ) when reason != '')
            act(
              label: 'Remove from ${copy.serverName(connectionTitle: nameOf)}',
              summary: 'Through ${nameOf(seerr)}, with its files',
              reason: reason,
              onTap: () => _removeThroughSeerr(
                seerr,
                mediaId,
                is4k: copy.copy.is4k,
                server: copy.serverName(connectionTitle: nameOf),
                title: title,
              ),
            ),
      for (final row in rows)
        if (row case MediaConnectionRow(
          :final connection,
          reading: MediaReadingAnswered(:final answer),
        ))
          if (answer.value case MediaSeerrRecord(:final mediaInfo?))
            if ((intOrNull(mediaInfo['id']), cannot(connection)) case (
              final mediaId?,
              final reason,
            ) when reason != '')
              act(
                label: 'Clear from ${nameOf(connection)}',
                summary: 'Forgets its requests and status',
                reason: reason,
                onTap: () => _clearFromSeerr(
                  connection,
                  mediaId,
                  mediaInfo: mediaInfo,
                  title: title,
                ),
              ),
    ];
  }

  /// Clears the title from [seerr] (Seerr's "Clear data") after asking, then
  /// reads every Seerr again.
  Future<void> _clearFromSeerr(
    ServiceInstance seerr,
    int mediaId, {
    required Map<String, dynamic> mediaInfo,
    required String title,
  }) async {
    final name = ref
        .read(currentSettingsProvider)
        .connectionTitle(seerr.id, seerr.service);
    final requests = mediaInfo['requests'];
    // 4 and 5, partly and fully there, read the same in every numbering.
    bool there(Object? code) => code == 4 || code == 5;
    final clearing = seerrClearing(
      title: title,
      name: name,
      requests: requests is List ? requests.length : 0,
      onServer: there(mediaInfo['status']) || there(mediaInfo['status4k']),
    );
    await _seerrAct(
      clearing,
      failure: 'Could not clear $title from $name',
      done: 'Cleared from $name',
      act: () =>
          ref.read(seerrServiceForProvider(seerr.id)).deleteMedia(mediaId),
      readAgain: const {ServiceKey.seerr},
    );
  }

  /// Removes the title's copy from [server] through [seerr], which deletes
  /// its files with it, after asking; then reads Seerr and the arrs again.
  Future<void> _removeThroughSeerr(
    ServiceInstance seerr,
    int mediaId, {
    required bool is4k,
    required String server,
    required String title,
  }) async {
    final removal = seerrArrRemoval(
      title: title,
      server: server,
      seerr: ref
          .read(currentSettingsProvider)
          .connectionTitle(seerr.id, seerr.service),
    );
    await _seerrAct(
      removal,
      failure: 'Could not remove $title from $server',
      done: 'Removed from $server',
      act: () => ref
          .read(seerrServiceForProvider(seerr.id))
          .deleteMediaFile(mediaId, is4k: is4k),
      readAgain: const {ServiceKey.seerr, ServiceKey.radarr, ServiceKey.sonarr},
    );
  }

  /// Asks [words]' question; on a yes does [act], says [done] or [failure],
  /// and reads the rows of [readAgain] again.
  Future<void> _seerrAct(
    SeerrRemoval words, {
    required String failure,
    required String done,
    required Future<void> Function() act,
    required Set<ServiceKey> readAgain,
  }) async {
    final result = await showAppConfirmDialog(
      context: context,
      title: words.title,
      message: words.message,
      icon: Symbols.delete_rounded,
      cancelLabel: 'Keep it',
      confirmLabel: words.confirm,
    );
    if (!result.confirmed || !mounted) return;
    try {
      await act();
      if (!mounted) return;
      SnackBarHelper.success(context, done);
    } catch (error) {
      if (!mounted) return;
      SnackBarHelper.error(context, failure, detail: error);
    }
    for (final row in ref.read(mediaRowsProvider(mediaKey))) {
      if (readAgain.contains(row.service)) retryMediaRow(ref, mediaKey, row);
    }
  }

  /// `Radarr`, `Radarr and Radarr 4K`, `A, B and C`.
  static String _names(List<String> names) => switch (names) {
    [] => '',
    [final one] => one,
    _ => '${names.take(names.length - 1).join(', ')} and ${names.last}',
  };

  /// Removes [copy] from its Radarr, after the question removing asks: what
  /// it takes, whether its files go, whether Radarr may add it again. Then
  /// every Radarr is read again.
  Future<void> _remove(
    _RadarrHeld copy, {
    required String title,
    required List<String> keeping,
  }) async {
    final name = ref
        .read(currentSettingsProvider)
        .connectionTitle(copy.connection.id, copy.connection.service);
    final removal = mediaRemoval(
      title: title,
      name: name,
      sizeOnDisk: copy.movie.sizeOnDisk,
      monitored: copy.movie.monitored,
      keeping: keeping,
    );
    final result = await showAppConfirmDialog(
      context: context,
      title: removal.title,
      message: removal.message,
      note: mediaWatchedByNote(ref, mediaKey),
      icon: Symbols.delete_rounded,
      cancelLabel: 'Keep it',
      confirmLabel: removal.confirm(deleteFiles: false, exclude: false),
      confirmLabelFor: (checked) => removal.confirm(
        deleteFiles: checked('files'),
        exclude: checked('exclude'),
      ),
      options: [
        if (removal.filesLabel case final label?)
          AppConfirmOption(
            key: 'files',
            label: label,
            subtitle: 'Its folder on your server. This cannot be undone.',
          ),
        AppConfirmOption(
          key: 'exclude',
          label: "Don't add it again",
          subtitle: "Keeps $name's import lists from bringing it back",
        ),
      ],
    );
    if (!result.confirmed || !mounted) return;
    try {
      await ref
          .read(radarrServiceForProvider(copy.connection.id))
          .deleteMovie(
            copy.movie.id,
            deleteFiles: result.option('files'),
            addImportExclusion: result.option('exclude'),
          );
      if (!mounted) return;
      SnackBarHelper.success(context, 'Removed from $name');
      for (final row in ref.read(mediaRowsProvider(mediaKey))) {
        if (row.service == ServiceKey.radarr) {
          retryMediaRow(ref, mediaKey, row);
        }
      }
    } catch (error) {
      if (!mounted) return;
      SnackBarHelper.error(
        context,
        'Could not remove $title from $name',
        detail: error,
      );
    }
  }
}

/// A film one Radarr holds: the connection, and its record there.
typedef _RadarrHeld = ({ServiceInstance connection, RadarrMovie movie});
