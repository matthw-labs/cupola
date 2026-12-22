/// The one spelling of an episode code: the brand book's `S2 E4`, and
/// `S2 E6–E10` for a run.
///
/// Every place the app names an episode by its numbers spells it here: a row,
/// a headline, an ordinal in a season's list, a season pill. No zero padding
/// and a space between the halves, so the season and the episode read as two
/// numbers. The space is a no-break one ([episodeCodeSpace]), so a wrapped
/// title never ends a line with `S2` and starts the next with `E4`.
/// `S02E04` is how a release or a file spells it, and those are machine
/// strings, drawn as they came and never rewritten into this.
///
/// `test/core/utils/episode_code_guard_test.dart` scans `lib/` for a code
/// spelled anywhere else.
library;

import 'package:cupola/core/utils/count_format.dart';
import 'package:cupola/core/utils/unit_space.dart';

/// The space between a code's halves: U+00A0, so `S2 E4` never splits.
const String episodeCodeSpace = unitSpace;

/// A code as [formatEpisodeCode] spells it, or as a server's subtitle carries
/// it with a plain space: `S2 E4`, and a run's tail `–E10` when present.
final RegExp episodeCodePattern = RegExp('S\\d+[ $unitSpace]E\\d+(?:–E?\\d+)?');

/// `S2`, or `S0` for the specials, which callers that have a word for them
/// (*Specials*, *Sp*) say instead.
String formatSeasonCode(int season) => 'S$season';

/// `E4`: an episode inside a season the reader already knows.
String formatEpisodeOrdinal(int episode) => 'E$episode';

/// `S2 E4`, its halves joined by [episodeCodeSpace].
String formatEpisodeCode(int season, int episode) =>
    '${formatSeasonCode(season)}$episodeCodeSpace${formatEpisodeOrdinal(episode)}';

/// `S2 E4`, or null unless both numbers are known.
String? formatArrEpisodeCode(int? season, int? episode) {
  if (season == null || episode == null) return null;
  return formatEpisodeCode(season, episode);
}

/// `S2 E4`, or `S2` / `E4` with whichever half is known; null with neither.
///
/// For the media servers, whose specials routinely arrive without an episode
/// number and whose loose files without a season.
String? formatPartialEpisodeCode({int? season, int? episode}) {
  if (season == null && episode == null) return null;
  return [
    if (season != null) formatSeasonCode(season),
    if (episode != null) formatEpisodeOrdinal(episode),
  ].join(episodeCodeSpace);
}

/// `S2 E6–E10` for a run of episodes, `S2 E4` for one, null for none.
///
/// The en dash, with no spaces, between the first and the last episode; a
/// multi-episode file is a contiguous run.
String? formatEpisodeRange(int season, Iterable<int> episodes) {
  final sorted = episodes.toSet().toList()..sort();
  if (sorted.isEmpty) return null;
  if (sorted.length == 1) return formatEpisodeCode(season, sorted.single);
  return '${formatEpisodeCode(season, sorted.first)}'
      '–${formatEpisodeOrdinal(sorted.last)}';
}

/// `S1 and S2 E1–E2`: each season's runs, a gap starting a new run, and a
/// season whole ([sizes] says how many episodes it has) by its code alone.
String? episodeRunsLine(
  Map<int, List<int>> bySeason, {
  Map<int, int> sizes = const {},
}) {
  final seasons = <String>[];
  for (final MapEntry(key: season, value: numbers) in bySeason.entries) {
    if (numbers.isEmpty) continue;
    final size = sizes[season];
    if (size != null &&
        numbers.length == size &&
        numbers.first == 1 &&
        numbers.last == size) {
      seasons.add(formatSeasonCode(season));
      continue;
    }
    final runs = _runsOf(numbers);
    final first = formatEpisodeRange(season, runs.first)!;
    seasons.add(
      [
        first,
        for (final run in runs.skip(1))
          run.length == 1
              ? formatEpisodeOrdinal(run.single)
              : '${formatEpisodeOrdinal(run.first)}'
                    '–${formatEpisodeOrdinal(run.last)}',
      ].join(', '),
    );
  }
  return seasons.isEmpty ? null : _listed(seasons);
}

/// What a pack holds, after its series' name in a sentence: the runs of
/// [episodeRunsLine] (`S4 E1–E6`) while they are few, and past two seasons or
/// three runs how many episodes and in which seasons, `(413 episodes in
/// S1–S19)`. A whole series by its runs was ten lines on a phone.
///
/// The count is there because the seasons alone would say too much: `S1–S19`
/// reads as nineteen whole seasons, and a queue record does not say how many
/// episodes a season has. A gap between the seasons shows, `S1–S3 and S5–S19`;
/// past one gap they are counted too, `in 9 seasons`. The specials are named,
/// never a season of the span.
String? episodePackLine(Map<int, List<int>> bySeason) {
  final seasons = [
    for (final MapEntry(key: season, value: numbers) in bySeason.entries)
      if (numbers.isNotEmpty) season,
  ]..sort();
  var episodes = 0;
  var runs = 0;
  for (final season in seasons) {
    episodes += bySeason[season]!.length;
    runs += _runsOf(bySeason[season]!).length;
  }
  if (seasons.length <= 2 && runs <= 3) return episodeRunsLine(bySeason);

  final numbered = [
    for (final season in seasons)
      if (season != 0) season,
  ];
  final spans = _runsOf(numbered);
  final places = _listed([
    if (spans.length > 2)
      '${numbered.length} seasons'
    else
      for (final span in spans)
        span.length == 1
            ? formatSeasonCode(span.single)
            : '${formatSeasonCode(span.first)}–${formatSeasonCode(span.last)}',
    if (seasons.first == 0) 'Specials',
  ]);
  return '(${formatCount(episodes)} episodes in $places)';
}

/// [sorted] cut where a number is missing: `[1, 2, 5]` is `[1, 2]` and `[5]`.
List<List<int>> _runsOf(Iterable<int> sorted) {
  final runs = <List<int>>[];
  for (final number in sorted) {
    if (runs.isNotEmpty && number == runs.last.last + 1) {
      runs.last.add(number);
    } else {
      runs.add([number]);
    }
  }
  return runs;
}

/// `S1`, `S1 and S2`, `S1, S2 and S3`.
String _listed(List<String> parts) => parts.length == 1
    ? parts.single
    : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
