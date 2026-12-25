import 'package:cupola/core/status/arr_queue_snapshot.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/bazarr/domain/models/bazarr_models.dart';
import 'package:cupola/features/discover/domain/models/discover_detail_model.dart';
import 'package:cupola/features/discover/domain/seerr_arr_server.dart';
import 'package:cupola/features/discover/domain/seerr_media_copy.dart';
import 'package:cupola/features/discover/domain/seerr_numbering.dart';
import 'package:cupola/features/movies/domain/radarr_status.dart';
import 'package:cupola/features/movies/domain/models/radarr_movie.dart';
import 'package:cupola/features/series/domain/models/sonarr_episode.dart';
import 'package:cupola/features/series/domain/models/sonarr_series.dart';
import 'package:cupola/features/series/domain/sonarr_status.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/stream_external_match.dart';
import 'package:cupola/features/stream/domain/stream_server_client.dart';

/// What one Radarr holds of a film: its record, or nothing, and what its
/// queue says about it.
class MediaRadarrCopy {
  const MediaRadarrCopy({required this.movie, required this.queue});

  /// Null when Radarr answered and does not track the film: `Not added yet`.
  final RadarrMovie? movie;

  /// This Radarr's queue, read whole, cut short, stale or failed: the badge
  /// waits for it ([MediaStatusInfo] through `radarrMovieStatus`).
  final ArrQueueSnapshot queue;

  bool get isTracked => movie != null;

  /// The copy's status, null while Radarr does not track the film.
  MediaStatusInfo? get status {
    final movie = this.movie;
    if (movie == null) return null;
    return radarrMovieStatus(
      movie,
      queueEntry: queue.entryFor(movie.id),
      queueUnknown: !queue.isWhole,
    );
  }
}

/// What one Sonarr holds of a series: its record, or nothing, and what its
/// queue says about it.
class MediaSonarrCopy {
  const MediaSonarrCopy({
    required this.series,
    required this.queue,
    this.episodes = const [],
    this.episodeQueue = ArrQueueSnapshot.empty,
  });

  /// Null when Sonarr answered and does not track the series.
  final SonarrSeries? series;

  /// This Sonarr's queue, indexed by series.
  final ArrQueueSnapshot queue;

  /// Every episode Sonarr lists for the series, specials included, aired or
  /// not: empty while it does not track the series.
  final List<SonarrEpisode> episodes;

  /// The same queue, indexed by episode: what each episode row says while it
  /// downloads.
  final ArrQueueSnapshot episodeQueue;

  bool get isTracked => series != null;

  /// The copy's status, null while Sonarr does not track the series.
  MediaStatusInfo? get status {
    final series = this.series;
    if (series == null) return null;
    return sonarrSeriesStatus(
      series,
      queueEntry: queue.entryFor(series.id),
      queueUnknown: !queue.isWhole,
    );
  }
}

/// What one media server answered about a title, looked up by its ids.
///
/// [StreamLookupOutcome.notVerified] is case f: something with that title
/// whose ids do not match. It is no match, and draws nothing (rule 7).
class MediaStreamCopy {
  const MediaStreamCopy.found(
    StreamItem this.item, {
    this.others = const [],
    this.poster,
    this.episodes,
  }) : outcome = StreamLookupOutcome.found;

  const MediaStreamCopy.notInLibrary()
    : outcome = StreamLookupOutcome.notInLibrary,
      item = null,
      others = const [],
      poster = null,
      episodes = null;

  const MediaStreamCopy.notVerified()
    : outcome = StreamLookupOutcome.notVerified,
      item = null,
      others = const [],
      poster = null,
      episodes = null;

  final StreamLookupOutcome outcome;

  /// The verified item, only for [StreamLookupOutcome.found]: the one Play
  /// opens, when the server holds the title in more than one library.
  final StreamItem? item;

  /// The same title in the server's other libraries: the HD copy beside the
  /// 4K one.
  final List<StreamItem> others;

  /// The pictures the server holds the title in, the one Play opens first.
  Iterable<StreamVideo> get pictures =>
      [?item, ...others].map((copy) => copy.video).nonNulls;

  /// The item's poster as the server serves it, with the credential it asks
  /// for: the page's artwork when no one else says who the title is.
  final StreamImageSource? poster;

  /// A series' episodes on the server, whichever library each is in, with the
  /// viewer's watch state. Null
  /// for a movie, and when the read of them did not answer: then nothing is
  /// said of any episode, never that the server lacks it.
  final List<StreamItem>? episodes;
}

/// What Bazarr holds for one arr copy of a title.
///
/// Bazarr follows one Radarr and one Sonarr, and its ids are theirs: a title
/// is matched to a copy by the copy's id and checked against the copy's path,
/// or its title and year, so the 4K Radarr's film 12 is never read as the
/// other Radarr's film 12.
class MediaBazarrCopy {
  const MediaBazarrCopy({
    required this.arrConnectionId,
    this.movie,
    this.series,
    this.episodes,
  });

  /// The Radarr or Sonarr connection whose copy Bazarr covers.
  final String arrConnectionId;

  /// The film Bazarr follows, for a film.
  final BazarrMovie? movie;

  /// The series Bazarr follows, for a series.
  final BazarrSeries? series;

  /// The series' episodes with their languages; null when they could not be
  /// read, and the row counts what is wanted instead.
  final List<BazarrEpisode>? episodes;
}

/// What one Seerr knows of a title: its record, and the arr servers it
/// would place it on.
class MediaSeerrRecord {
  const MediaSeerrRecord({
    required this.details,
    this.arrServers,
    this.rottenTomatoes,
    this.imdb,
    this.numbering,
  });

  /// The numbering this Seerr's media codes follow (a 6 is Blocklisted on
  /// one, Deleted on another); null when it did not say, and a code that
  /// differs between them is then not guessed.
  final SeerrNumbering? numbering;

  /// Rotten Tomatoes' critics score, which TMDB's record does not carry;
  /// null when there is none or it could not be read.
  final int? rottenTomatoes;

  /// IMDb's rating of a movie, as Seerr reads it; null for a series, and
  /// when there is none or it could not be read.
  final double? imdb;

  /// `/movie/:id` or `/tv/:id`, as Seerr answered: identity, ratings, cast and
  /// the `mediaInfo` the rows read.
  final Map<String, dynamic> details;

  /// Seerr's servers of the arr that holds this kind of title, Radarr's for a
  /// film and Sonarr's for a series; null when they could not be read (an
  /// account without ADMIN, or a failed read): then a copy cannot be bound to
  /// one.
  final List<SeerrArrServer>? arrServers;

  /// Seerr's media row for the title, null when it has no record.
  Map<String, dynamic>? get mediaInfo => mapOrNull(details['mediaInfo']);

  /// TMDB's record of a series (`/tv/:id`), which counts seasons and has a
  /// first air date where a movie's has a release date.
  bool get isSeries =>
      details.containsKey('numberOfSeasons') ||
      details.containsKey('firstAirDate');

  /// TVDB's id for a series, as TMDB's record names it: what Sonarr is asked
  /// by.
  int? get tvdbId {
    final id = intOrNull(mapOrNull(details['externalIds'])?['tvdbId']);
    return id == null || id <= 0 ? null : id;
  }

  /// Whether TMDB's record has a video a viewer can open: the trailer the
  /// page offers ([RelatedVideo.url], as the Seerr page reads it).
  bool get hasTrailer => switch (details['relatedVideos']) {
    final List<dynamic> videos => videos.whereType<Map>().any(
      (video) =>
          RelatedVideo.fromJson(video.cast<String, dynamic>()).url.isNotEmpty,
    ),
    _ => false,
  };

  /// The copies Seerr says an arr holds, the standard one first.
  List<SeerrMediaCopy> get copies => SeerrMediaCopy.fromMediaInfo(mediaInfo);
}
