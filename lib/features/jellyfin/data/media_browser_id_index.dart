import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/jellyfin/domain/models/jellyfin_item_mapper.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/stream_external_match.dart';

/// One item of a library, as far as [MediaBrowserIdIndex] needs it: its id on
/// the server, the ids other databases know it by, and its title
/// ([normaliseStreamTitle]d) and year.
typedef MediaBrowserIdRow = ({
  String id,
  StreamExternalIds ids,
  String? title,
  int? year,
});

/// A whole list of rows. The `Isolate.run` entry point, hence top-level.
List<MediaBrowserIdRow> mediaBrowserIdRowsFromJson(Object? raw) => jsonObjects(
  raw,
  (item) => (
    id: item['Id']?.toString() ?? '',
    ids: jellyfinExternalIds(item['ProviderIds']),
    title: normaliseStreamTitle(item['Name']?.toString()),
    year: intOrNull(item['ProductionYear']),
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
    for (final (:id, :ids, :title, :year) in rows) {
      if (id.isEmpty) continue;
      if (title != null) (_titles[title] ??= []).add((id: id, year: year));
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

  final Map<String, List<({String id, int? year})>> _titles = {};

  bool isFresh(DateTime now) => now.difference(readAt) < life;

  /// The items that hold **any** of the ids given, as `anyProviderIdEquals`
  /// answers where it works. Which of them is the title is the matcher's to
  /// say.
  Set<String> itemsWith({String? tmdbId, String? tvdbId, String? imdbId}) => {
    if (tmdbId != null) ...?_items[_key('tmdb', tmdbId)],
    if (tvdbId != null) ...?_items[_key('tvdb', tvdbId)],
    if (imdbId != null) ...?_items[_key('imdb', imdbId)],
  };

  /// The items called [title], of [year] or of a year nobody gave: what may be
  /// the title although none of its ids says so. An item the server never
  /// identified has no ids, and one identified by hand may carry another. Which
  /// of the two it is, is the matcher's to say; either way "not in the library"
  /// would be a claim too many.
  Set<String> itemsTitled(String? title, int? year) => {
    if (normaliseStreamTitle(title) case final wanted?)
      for (final item in _titles[wanted] ?? const <({String id, int? year})>[])
        if (year == null || item.year == null || item.year == year) item.id,
  };

  static String _key(String provider, String id) =>
      '$provider.${id.trim().toLowerCase()}';
}
