import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/episode_code.dart';

void main() {
  test(
    'an episode reads S2\u00A0E4: no padding, a space between the halves',
    () {
      expect(formatEpisodeCode(2, 4), 'S2\u00A0E4');
      expect(formatEpisodeCode(12, 104), 'S12\u00A0E104');
      expect(formatEpisodeCode(0, 3), 'S0\u00A0E3');
    },
  );

  test('a season and an episode alone read S2 and E4', () {
    expect(formatSeasonCode(2), 'S2');
    expect(formatEpisodeOrdinal(4), 'E4');
  });

  test('formatArrEpisodeCode needs both numbers', () {
    expect(formatArrEpisodeCode(2, 4), 'S2\u00A0E4');
    expect(formatArrEpisodeCode(2, null), isNull);
    expect(formatArrEpisodeCode(null, 4), isNull);
  });

  test('formatPartialEpisodeCode says whichever half is known', () {
    expect(formatPartialEpisodeCode(season: 2, episode: 4), 'S2\u00A0E4');
    expect(formatPartialEpisodeCode(season: 2), 'S2');
    expect(formatPartialEpisodeCode(episode: 4), 'E4');
    expect(formatPartialEpisodeCode(), isNull);
  });

  test('a run reads S2\u00A0E6–E10, with the en dash and no spaces', () {
    expect(formatEpisodeRange(2, [6, 7, 8, 9, 10]), 'S2\u00A0E6–E10');
    expect(formatEpisodeRange(2, [10, 6]), 'S2\u00A0E6–E10');
    expect(formatEpisodeRange(1, [1, 2]), 'S1\u00A0E1–E2');
    expect(formatEpisodeRange(2, [4]), 'S2\u00A0E4');
    expect(formatEpisodeRange(2, [4, 4]), 'S2\u00A0E4');
    expect(formatEpisodeRange(2, const []), isNull);
  });

  group('what a pack holds, in a sentence', () {
    List<int> first(int count) => [for (var n = 1; n <= count; n++) n];

    test('one season and two are named by their episodes', () {
      expect(episodePackLine({4: first(6)}), 'S4\u00A0E1–E6');
      expect(
        episodePackLine({1: first(10), 2: first(2)}),
        'S1\u00A0E1–E10 and S2\u00A0E1–E2',
      );
      expect(
        episodePackLine({
          1: [1, 2, 3, 5],
          3: [7],
        }),
        'S1\u00A0E1–E3, E5 and S3\u00A0E7',
      );
    });

    test('seasons in a row are a span, with how many episodes', () {
      expect(
        episodePackLine({1: first(9), 2: first(27), 3: first(25)}),
        '(61 episodes in S1–S3)',
      );
      expect(
        episodePackLine({for (var s = 1; s <= 21; s++) s: first(50)}),
        '(1,050 episodes in S1–S21)',
      );
    });

    test('a missing season shows as a gap, never inside the span', () {
      expect(
        episodePackLine({1: first(9), 2: first(8), 5: first(10), 6: first(4)}),
        '(31 episodes in S1–S2 and S5–S6)',
      );
      expect(
        episodePackLine({1: first(9), 2: first(8), 5: first(10)}),
        '(27 episodes in S1–S2 and S5)',
      );
    });

    test('past one gap the seasons are counted', () {
      expect(
        episodePackLine({1: first(9), 3: first(8), 5: first(10), 7: first(1)}),
        '(28 episodes in 4 seasons)',
      );
    });

    // A queue record does not say how many episodes a season has, so a span
    // never stands alone: the count is what says the pack is not all of it.
    test('a season held in part is never a bare span', () {
      expect(
        episodePackLine({
          1: first(9),
          2: [3, 4, 9],
          3: first(5),
        }),
        '(17 episodes in S1–S3)',
      );
      expect(
        episodePackLine({
          1: [1, 3, 5, 7],
        }),
        '(4 episodes in S1)',
      );
    });

    test('the specials are named, and never stretch the span to S0', () {
      expect(
        episodePackLine({0: first(3), 1: first(9), 2: first(8)}),
        '(20 episodes in S1–S2 and Specials)',
      );
      expect(
        episodePackLine({0: first(3), 1: first(9), 2: first(8), 4: first(8)}),
        '(28 episodes in S1–S2, S4 and Specials)',
      );
    });

    test('nothing held says nothing', () {
      expect(episodePackLine(const {}), isNull);
      expect(episodePackLine({1: const []}), isNull);
    });
  });
}
