/// A Sonarr download filed as a record per episode, as `/queue` answers it
/// with the series and the episode embedded.
library;

/// The queue records of one pack of [series]: [seasons] says which episodes
/// it holds of each season.
///
/// A record names its season and its episode and nothing else: Sonarr's queue
/// does not say how many episodes a season has.
List<Map<String, dynamic>> episodePackRecords(
  String series,
  Map<int, Iterable<int>> seasons, {
  Map<String, dynamic> record = const {},
}) {
  var id = 0;
  return [
    for (final MapEntry(key: season, value: episodes) in seasons.entries)
      for (final episode in episodes)
        {
          'id': ++id,
          'title': 'Pack.COMPLETE.1080p',
          'downloadId': 'PACK',
          'series': {'title': series},
          'episode': {'seasonNumber': season, 'episodeNumber': episode},
          ...record,
        },
  ];
}

/// Episodes 1 to [count] of a season.
Iterable<int> firstEpisodes(int count) =>
    Iterable.generate(count, (index) => index + 1);

/// Nineteen seasons, first episode to last: 413 episodes, ten lines of an
/// iPhone when they were named run by run.
final Map<int, Iterable<int>> nineteenSeasons = {
  for (final (index, count) in const [
    9, 27, 25, 17, 24, 24, 24, 22, 24, 24, //
    24, 24, 24, 24, 21, 20, 18, 18, 20,
  ].indexed)
    index + 1: firstEpisodes(count),
};
