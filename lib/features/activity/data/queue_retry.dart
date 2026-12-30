/// *Try another download*, as the four \*arr can be asked for it: they have no
/// such endpoint, so it is a removal that blocklists the release, and a search.
library;

import 'package:dio/dio.dart';

import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';

/// Where the download that was given up is now.
enum QueueRetryOutcome {
  /// Gone from the download client, with what had arrived.
  dropped,

  /// Blocklisted, and still in the download client, which refused to remove
  /// it: its files are where they were.
  keptByClient,
}

/// The release was blocklisted, and the search for another did not start.
///
/// Not a failure of the whole: the download is given up all the same, and
/// asking again would find no download to drop.
class QueueRetrySearchFailed implements Exception, HasFailureCause {
  const QueueRetrySearchFailed(this.outcome, this.failureCause);

  final QueueRetryOutcome outcome;

  @override
  final Object failureCause;

  @override
  String toString() => 'QueueRetrySearchFailed: ${outcome.name}';
}

/// Gives up the download [id] of [service]'s queue, so that the same release
/// is not picked again, and has another one looked for.
///
/// The download leaves its client, as a dead one should. When the client
/// refuses that (a relay or an account that may not delete), the \*arr stops
/// there, before the blocklist: so the release is blocklisted without touching
/// the client, and the download stays in it.
///
/// The search is the \*arr's own, which knows a whole season from a few
/// episodes. Only a server told not to look again by itself is asked for one.
Future<QueueRetryOutcome> tryAnotherDownload(
  ArrActivityMixin service,
  int id,
) async {
  // Read first: once the row is gone nothing says what it was for.
  final search = await service.looksAgainByItself()
      ? null
      : await _searchFor(service, id);
  final skipRedownload = search == null ? null : true;

  var outcome = QueueRetryOutcome.dropped;
  try {
    await service.removeFromQueue(
      id,
      removeFromClient: true,
      blocklist: true,
      skipRedownload: skipRedownload,
    );
  } catch (error) {
    if (!_stoppedAtTheClient(error) || !await _stillHeld(service, id)) rethrow;
    await service.removeFromQueue(
      id,
      removeFromClient: false,
      blocklist: true,
      skipRedownload: skipRedownload,
    );
    outcome = QueueRetryOutcome.keptByClient;
  }

  if (search != null) {
    try {
      await search();
    } catch (error) {
      throw QueueRetrySearchFailed(outcome, error);
    }
  }
  return outcome;
}

/// Whether the \*arr itself answered that the removal did not work: a 500 for
/// a client that refused it, a 400 for one it no longer has. A 502 or a
/// timeout says nothing of the kind, and a 401 or a 404 is about the \*arr.
bool _stoppedAtTheClient(Object error) =>
    error is DioException &&
    (error.response?.statusCode == 500 || error.response?.statusCode == 400);

/// Whether [id] is still in the queue of a client that answers. A client that
/// is off refused nothing: it is asked again once it is back.
Future<bool> _stillHeld(ArrActivityMixin service, int id) async {
  try {
    final row = _rowOf(await _queue(service), id);
    return row != null &&
        stringOrNull(row['status'])?.toLowerCase() !=
            'downloadclientunavailable';
  } catch (_) {
    return false;
  }
}

Future<List<Map<String, dynamic>>> _queue(ArrActivityMixin service) async =>
    (await service.getQueuePage()).recordMaps;

Map<String, dynamic>? _rowOf(List<Map<String, dynamic>> rows, int id) =>
    rows.where((row) => intOrNull(row['id']) == id).firstOrNull;

/// The search for what the download [id] was meant to bring, or null when the
/// queue does not say: the \*arr is then left to do what it does by itself.
Future<Future<void> Function()?> _searchFor(
  ArrActivityMixin service,
  int id,
) async {
  final rows = await _queue(service);
  final row = _rowOf(rows, id);
  if (row == null) return null;
  // One download can hold several episodes, albums or books, a row for each.
  final download = stringOrNull(row['downloadId'])?.toLowerCase();
  List<int> ids(String key) => {
    for (final other in rows)
      if (identical(other, row) ||
          (download != null &&
              stringOrNull(other['downloadId'])?.toLowerCase() == download))
        ?intOrNull(other[key]),
  }.where((id) => id > 0).toList()..sort();

  switch (service) {
    case final RadarrService radarr:
      final movies = ids('movieId');
      return movies.isEmpty ? null : () => radarr.searchMovie(movies.first);
    case final LidarrService lidarr:
      final albums = ids('albumId');
      return albums.isEmpty ? null : () => lidarr.searchAlbums(albums);
    case final ReadarrService readarr:
      final books = ids('bookId');
      return books.isEmpty ? null : () => readarr.searchBooks(books);
    case final SonarrService sonarr:
      final episodes = ids('episodeId');
      if (episodes.isEmpty) return null;
      final series = intOrNull(row['seriesId']);
      final season = episodes.length > 1 && series != null
          ? await _wholeSeason(sonarr, series, episodes)
          : null;
      return season == null
          ? () => sonarr.searchEpisodes(episodes)
          : () => sonarr.searchSeason(series!, season);
    default:
      return null;
  }
}

/// The season [episodes] are all of, or null: a season pack is replaced by
/// another one, which a search episode by episode does not find.
Future<int?> _wholeSeason(
  SonarrService sonarr,
  int series,
  List<int> episodes,
) async {
  final all = await sonarr.getEpisodes(series);
  final wanted = episodes.toSet();
  final seasons = {
    for (final episode in all)
      if (wanted.contains(episode.id)) episode.seasonNumber,
  };
  if (seasons.length != 1) return null;
  final season = seasons.single;
  return all.where((episode) => episode.seasonNumber == season).length ==
          wanted.length
      ? season
      : null;
}
