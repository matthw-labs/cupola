import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/arr_activity_display.dart';

import '../../test_helpers/episode_pack.dart';

void main() {
  group('arrPrimaryMediaTitle', () {
    test('names the movie, the series, the album and the artist', () {
      expect(
        arrPrimaryMediaTitle(const {
          'movie': {'title': 'Dune', 'year': 2021},
        }),
        'Dune',
      );
      expect(
        arrPrimaryMediaTitle(const {
          'movie': {'title': 'Dune', 'year': 2021},
        }, includeMovieYear: true),
        'Dune (2021)',
      );
      expect(
        arrPrimaryMediaTitle(const {
          'series': {'title': 'Severance'},
        }),
        'Severance',
      );
      expect(
        arrPrimaryMediaTitle(const {
          'album': {'title': 'Blue Rev'},
        }),
        'Blue Rev',
      );
      expect(
        arrPrimaryMediaTitle(const {
          'artist': {'artistName': 'Alvvays'},
        }),
        'Alvvays',
      );
    });

    test('names the book, and falls back to the author', () {
      // The fifth arm. Readarr writes its records against a `book` and an
      // `author`, and with neither of those read every one of the four lookups
      // above missed: the helper answered null for *every* Readarr queue,
      // history and blocklist record, and its ten call sites fell back to the
      // raw release name, so a Readarr queue row on the Dashboard read
      // `Orbital.2023.RETAIL.EPUB-XYZ` where every other \*arr read a title.
      expect(
        arrPrimaryMediaTitle(const {
          'book': {'title': 'Orbital'},
          'author': {'authorName': 'Samantha Harvey'},
          'title': 'Orbital.2023.RETAIL.EPUB-XYZ',
        }),
        'Orbital',
      );

      // Book before author because the book is the subject of the record;
      // naming the author would name the wrong noun. With no book matched, the
      // author is still a better answer than the release string.
      expect(
        arrPrimaryMediaTitle(const {
          'author': {'authorName': 'Samantha Harvey'},
          'title': 'Orbital.2023.RETAIL.EPUB-XYZ',
        }),
        'Samantha Harvey',
      );
    });

    test('answers null when the record names nothing at all', () {
      // The callers' fallback chain depends on this: null is what lets them
      // reach for the release string, and a non-null empty answer would print
      // a blank row.
      expect(arrPrimaryMediaTitle(const {'title': 'Some.Release-GRP'}), isNull);
    });
  });

  group('arrEpisodePackSubject', () {
    test(
      'names a season by its episodes, a complete series by its seasons',
      () {
        expect(
          arrEpisodePackSubject(
            episodePackRecords('Slow Horses', {4: firstEpisodes(6)}),
          ),
          'Slow Horses S4\u00A0E1–E6',
        );
        expect(
          arrEpisodePackSubject(
            episodePackRecords("Grey's Anatomy", nineteenSeasons),
          ),
          "Grey's Anatomy (413 episodes in S1–S19)",
        );
      },
    );

    test('the order of the records and a record twice change nothing', () {
      final records = episodePackRecords("Grey's Anatomy", nineteenSeasons);
      expect(
        arrEpisodePackSubject([...records.reversed, records.first]),
        "Grey's Anatomy (413 episodes in S1–S19)",
      );
    });

    test('a record that names no episode is not counted', () {
      expect(
        arrEpisodePackSubject([
          ...episodePackRecords('Slow Horses', {4: firstEpisodes(6)}),
          const {
            'series': {'title': 'Slow Horses'},
          },
        ]),
        'Slow Horses S4\u00A0E1–E6',
      );
    });

    test('answers null without a series, or without an episode', () {
      expect(arrEpisodePackSubject(const []), isNull);
      expect(
        arrEpisodePackSubject(const [
          {
            'episode': {'seasonNumber': 1, 'episodeNumber': 1},
          },
        ]),
        isNull,
      );
      expect(
        arrEpisodePackSubject(const [
          {
            'series': {'title': 'Slow Horses'},
          },
        ]),
        isNull,
      );
    });
  });
}
