import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/jellyfin/domain/models/jellyfin_item_mapper.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';

/// One item of a library, as far as [MediaBrowserIdIndex] needs it: its id on
/// the server and the ids other databases know it by.
typedef MediaBrowserIdRow = ({String id, StreamExternalIds ids});

/// A whole list of rows. The `Isolate.run` entry point, hence top-level.
List<MediaBrowserIdRow> mediaBrowserIdRowsFromJson(Object? raw) => jsonObjects(
  raw,
  (item) => (
    id: item['Id']?.toString() ?? '',
    ids: jellyfinExternalIds(item['ProviderIds']),
  ),
);

/// Which items of a server hold a TMDB, TVDB or IMDb id, for a server that
/// cannot be asked.
///
/// Jellyfin has no filter by external id: `/Items` ignores
/// `anyProviderIdEquals` and answers with the start of the library (issue 24,
/// measured on 12.4), so the ids are read once for every movie or series and
/// looked up here. The rows carry an id and nothing to draw, which keeps the
/// read small; what is drawn is then read for the matches alone.
class MediaBrowserIdIndex {
  MediaBrowserIdIndex(List<MediaBrowserIdRow> rows, {required this.readAt})
    : count = rows.length {
    for (final (:id, :ids) in rows) {
      if (id.isEmpty) continue;
      for (final (provider, value) in [
        ('tmdb', ids.tmdb),
        ('tvdb', ids.tvdb),
        ('imdb', ids.imdb),
      ]) {
        if (value == null) continue;
        (_items[_key(provider, value)] ??= {}).add(id);
      }
    }
  }

  /// How long an index answers before it is read again whatever the count
  /// says: a title given another id in the server's own editor changes no
  /// count.
  static const Duration life = Duration(minutes: 10);

  /// How many items the server listed, to tell cheaply that it holds others
  /// now.
  final int count;

  final DateTime readAt;

  final Map<String, Set<String>> _items = {};

  bool isFresh(DateTime now) => now.difference(readAt) < life;

  /// The items that hold **any** of the ids given, as `anyProviderIdEquals`
  /// answers where it works. Which of them is the title is the matcher's to
  /// say.
  Set<String> itemsWith({String? tmdbId, String? tvdbId, String? imdbId}) => {
    if (tmdbId != null) ...?_items[_key('tmdb', tmdbId)],
    if (tvdbId != null) ...?_items[_key('tvdb', tvdbId)],
    if (imdbId != null) ...?_items[_key('imdb', imdbId)],
  };

  static String _key(String provider, String id) =>
      '$provider.${id.trim().toLowerCase()}';
}
