import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/activity/domain/activity_record_words.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';

final _now = DateTime(2026, 10, 8, 12);

Map<String, dynamic> _movie({
  String title = 'Dune',
  int? year = 2021,
  bool? isAvailable,
  String? status,
  String? digitalRelease,
  String? physicalRelease,
  String? inCinemas,
  bool? monitored,
  int? id = 1,
  Map<String, dynamic>? movieFile,
  int? qualityProfileId,
  int? sizeOnDisk,
}) {
  final record = <String, dynamic>{'title': title};
  void put(String key, Object? value) {
    if (value != null) record[key] = value;
  }

  put('year', year);
  put('isAvailable', isAvailable);
  put('status', status);
  put('digitalRelease', digitalRelease);
  put('physicalRelease', physicalRelease);
  put('inCinemas', inCinemas);
  put('monitored', monitored);
  put('id', id);
  put('movieFile', movieFile);
  put('qualityProfileId', qualityProfileId);
  put('sizeOnDisk', sizeOnDisk);
  return record;
}

Map<String, dynamic> _album({
  String title = 'Kid A',
  String? artist = 'Radiohead',
  String? releaseDate,
  bool? monitored,
  int? artistId = 2,
  Map<String, dynamic>? albumFile,
}) {
  final record = <String, dynamic>{'title': title, 'id': 3};
  void put(String key, Object? value) {
    if (value != null) record[key] = value;
  }

  put('releaseDate', releaseDate);
  put('monitored', monitored);
  put('artistId', artistId);
  put('albumFile', albumFile);
  if (artist != null) record['artist'] = {'artistName': artist, 'id': 2};
  return record;
}

List<ServiceWantedItem> _missing(
  List<Map<String, dynamic>> records,
  ServiceType type, {
  Map<int, String> profiles = const {},
}) {
  return [
    for (final section in serviceWantedSections(
      records,
      type,
      cutoff: false,
      now: _now,
      qualityProfiles: profiles,
    ))
      ...section.items,
  ];
}

void main() {
  group('movies: out or not out', () {
    test('out by isAvailable', () {
      final item = _missing([
        _movie(isAvailable: true),
      ], ServiceType.movies).single;
      expect(item.out, isTrue);
    });

    test('out by status released when isAvailable is absent', () {
      final item = _missing([
        _movie(status: 'released'),
      ], ServiceType.movies).single;
      expect(item.out, isTrue);
    });

    test('not out when announced and isAvailable is absent', () {
      final item = _missing([
        _movie(status: 'announced'),
      ], ServiceType.movies).single;
      expect(item.out, isFalse);
    });
  });

  group('movies: the date words', () {
    test('out reads the latest past date with its word', () {
      final item = _missing([
        _movie(
          isAvailable: true,
          digitalRelease: '2026-10-01T00:00:00Z',
          inCinemas: '2026-09-01T00:00:00Z',
        ),
      ], ServiceType.movies).single;

      expect(item.line, 'On digital Thu 1 Oct');
      expect(item.date, DateTime.parse('2026-10-01T00:00:00Z'));
    });

    test('a disc release reads On disc and a cinema one In cinemas', () {
      final disc = _missing([
        _movie(isAvailable: true, physicalRelease: '2026-09-20T00:00:00Z'),
      ], ServiceType.movies).single;
      final cinema = _missing([
        _movie(isAvailable: true, inCinemas: '2026-09-20T00:00:00Z'),
      ], ServiceType.movies).single;

      expect(disc.line, startsWith('On disc '));
      expect(cinema.line, startsWith('In cinemas '));
    });

    test('not out reads the earliest future date', () {
      final item = _missing([
        _movie(
          isAvailable: false,
          digitalRelease: '2026-12-04T00:00:00Z',
          inCinemas: '2026-11-13T00:00:00Z',
        ),
      ], ServiceType.movies).single;

      expect(item.line, 'In cinemas Fri 13 Nov');
    });

    test('not out with no future date reads No date yet', () {
      final item = _missing([
        _movie(isAvailable: false),
      ], ServiceType.movies).single;

      expect(item.line, 'No date yet');
      expect(item.date, isNull);
    });

    test('out with no date reads nothing', () {
      final item = _missing([
        _movie(isAvailable: true),
      ], ServiceType.movies).single;

      expect(item.line, '');
    });

    test('a year appears only when it is not the year of now', () {
      final other = _missing([
        _movie(isAvailable: false, inCinemas: '2027-02-05T00:00:00Z'),
      ], ServiceType.movies).single;
      final same = _missing([
        _movie(isAvailable: false, inCinemas: '2026-11-13T00:00:00Z'),
      ], ServiceType.movies).single;

      expect(other.line, endsWith(' 2027'));
      expect(same.line, isNot(contains('2026')));
    });
  });

  group('movies: the sections and their order', () {
    test(
      'a movie in cinemas without isAvailable is out, on its cinemas date',
      () {
        // Older payloads omit `isAvailable`: the status fallback reads
        // `incinemas` as out, as `RadarrMovie.isExpectedOnDisk` does, even
        // with a digital date still ahead of it.
        final sections = serviceWantedSections(
          [
            _movie(
              status: 'incinemas',
              inCinemas: '2026-09-01T00:00:00Z',
              digitalRelease: '2026-12-01T00:00:00Z',
            ),
          ],
          ServiceType.movies,
          cutoff: false,
          now: _now,
        );

        expect(sections.single.title, 'Out now');
        expect(sections.single.items.single.line, startsWith('In cinemas'));
      },
    );

    test('out now is newest first, undated last', () {
      final sections = serviceWantedSections(
        [
          _movie(
            title: 'Old',
            isAvailable: true,
            inCinemas: '2026-09-01T00:00:00Z',
          ),
          _movie(title: 'Undated', isAvailable: true),
          _movie(
            title: 'New',
            isAvailable: true,
            inCinemas: '2026-10-01T00:00:00Z',
          ),
        ],
        ServiceType.movies,
        cutoff: false,
        now: _now,
      );

      expect(sections.single.title, 'Out now');
      expect(sections.single.items.map((item) => item.title), [
        'New (2021)',
        'Old (2021)',
        'Undated (2021)',
      ]);
    });

    test('not out is soonest first, undated last', () {
      final sections = serviceWantedSections(
        [
          _movie(
            title: 'Later',
            isAvailable: false,
            inCinemas: '2026-12-04T00:00:00Z',
          ),
          _movie(title: 'Undated', isAvailable: false),
          _movie(
            title: 'Sooner',
            isAvailable: false,
            inCinemas: '2026-11-13T00:00:00Z',
          ),
        ],
        ServiceType.movies,
        cutoff: false,
        now: _now,
      );

      expect(sections.single.title, 'Not out yet');
      expect(sections.single.items.map((item) => item.title), [
        'Sooner (2021)',
        'Later (2021)',
        'Undated (2021)',
      ]);
    });

    test('both sections come in order, and an empty one is not returned', () {
      final both = serviceWantedSections(
        [
          _movie(title: 'Out', isAvailable: true),
          _movie(title: 'Not', isAvailable: false),
        ],
        ServiceType.movies,
        cutoff: false,
        now: _now,
      );
      final onlyOut = serviceWantedSections(
        [_movie(isAvailable: true)],
        ServiceType.movies,
        cutoff: false,
        now: _now,
      );

      expect(both.map((section) => section.title), ['Out now', 'Not out yet']);
      expect(onlyOut.map((section) => section.title), ['Out now']);
      expect(
        serviceWantedSections(
          const [],
          ServiceType.movies,
          cutoff: false,
          now: _now,
        ),
        isEmpty,
      );
    });

    test('the title is the movie with its year', () {
      final item = _missing([
        _movie(isAvailable: true),
      ], ServiceType.movies).single;

      expect(item.title, 'Dune (2021)');
      expect(item.spokenLabel, 'Dune (2021)');
    });
  });

  group('albums', () {
    test('a released album reads Released with its date', () {
      final item = _missing([
        _album(releaseDate: '2026-10-02T00:00:00Z'),
      ], ServiceType.music).single;

      expect(item.out, isTrue);
      expect(item.line, 'Released Fri 2 Oct');
    });

    test('an album not out reads Due with its date', () {
      final item = _missing([
        _album(releaseDate: '2027-09-18T00:00:00Z'),
      ], ServiceType.music).single;

      expect(item.out, isFalse);
      expect(
        item.line,
        'Due ${formatShortDate('2027-09-18T00:00:00Z', now: _now)}',
      );
      expect(item.line, endsWith(' 2027'));
    });

    test('an album with no date reads nothing and is out', () {
      final item = _missing([_album()], ServiceType.music).single;

      expect(item.out, isTrue);
      expect(item.line, '');
      expect(item.date, isNull);
    });

    test('the title is the album beside its artist, or alone without one', () {
      final withArtist = _missing([_album()], ServiceType.music).single;
      final alone = _missing([_album(artist: null)], ServiceType.music).single;

      expect(withArtist.title, 'Kid A\u00A0· Radiohead');
      expect(withArtist.spokenLabel, 'Kid A, Radiohead');
      expect(alone.title, 'Kid A');
    });

    test('the page of an album is its artist', () {
      final item = _missing([_album()], ServiceType.music).single;

      expect(item.mediaId, 2);
    });
  });

  group('cutoff unmet', () {
    test('one unheaded section, in the server order', () {
      final sections = serviceWantedSections(
        [
          _movie(title: 'B', isAvailable: true),
          _movie(title: 'A', isAvailable: true),
        ],
        ServiceType.movies,
        cutoff: true,
        now: _now,
      );

      expect(sections, hasLength(1));
      expect(sections.single.title, isNull);
      expect(sections.single.items.map((item) => item.title), [
        'B (2021)',
        'A (2021)',
      ]);
    });

    test('the line carries every part, and the profile is named', () {
      final item = serviceWantedSections(
        [
          _movie(
            movieFile: {
              'quality': {
                'quality': {'name': 'Bluray-720p'},
              },
              'size': 1000,
            },
            qualityProfileId: 4,
          ),
        ],
        ServiceType.movies,
        cutoff: true,
        now: _now,
        qualityProfiles: {4: 'HD-1080p'},
      ).single.items.single;

      expect(
        item.line,
        [
          'Bluray-720p',
          formatActivitySize(1000),
          'below\u00A0HD-1080p',
        ].join('\u00A0· '),
      );
    });

    test('a missing part is left out', () {
      final profileOnly = serviceWantedSections(
        [_movie(qualityProfileId: 4)],
        ServiceType.movies,
        cutoff: true,
        now: _now,
        qualityProfiles: {4: 'HD-1080p'},
      ).single.items.single;
      final nothing = serviceWantedSections(
        [_movie()],
        ServiceType.movies,
        cutoff: true,
        now: _now,
      ).single.items.single;

      expect(profileOnly.line, 'below\u00A0HD-1080p');
      expect(nothing.line, '');
    });

    test('the album cutoff reads the album file', () {
      final item = serviceWantedSections(
        [
          _album(
            albumFile: {
              'quality': {
                'quality': {'name': 'MP3-192'},
              },
            },
          ),
        ],
        ServiceType.music,
        cutoff: true,
        now: _now,
      ).single.items.single;

      expect(item.line, 'MP3-192');
    });
  });

  group('unmonitored', () {
    test('is appended after the dot when the record is not monitored', () {
      final item = _missing([
        _movie(
          isAvailable: true,
          inCinemas: '2026-09-01T00:00:00Z',
          monitored: false,
        ),
      ], ServiceType.movies).single;

      expect(item.line, 'In cinemas Tue 1 Sep\u00A0· Unmonitored');
    });

    test('stands alone when there is nothing else to say', () {
      final item = _missing([
        _album(monitored: false),
      ], ServiceType.music).single;

      expect(item.line, 'Unmonitored');
    });

    test('is not shown for a monitored record', () {
      final item = _missing([
        _album(monitored: true),
      ], ServiceType.music).single;

      expect(item.line, '');
    });
  });

  group('books', () {
    Map<String, dynamic> book({
      int id = 11,
      int authorId = 3,
      String title = 'Orbital',
      String author = 'Samantha Harvey',
      String? release = '2026-01-01',
      Map<String, dynamic>? quality,
    }) {
      return {
        'id': id,
        'authorId': authorId,
        'title': title,
        'author': {'id': authorId, 'authorName': author},
        'releaseDate': release,
        'quality': ?quality,
      };
    }

    test('a book is the title, its author the line, its author the page', () {
      final sections = serviceWantedSections(
        [book()],
        ServiceType.books,
        cutoff: false,
        now: _now,
      );
      final item = sections.single.items.single;

      expect(item.type, ServiceType.books);
      expect(item.title, 'Orbital');
      expect(item.line, 'Samantha Harvey');
      // The only page the app has for a book is its author's.
      expect(item.mediaId, 3);
      // One unheaded section: a book is not split by a release date.
      expect(sections.single.title, isNull);
    });

    test('a cutoff row names the file it holds as well as the author', () {
      final sections = serviceWantedSections(
        [
          book(
            quality: {
              'quality': {'name': 'epub'},
            },
          ),
        ],
        ServiceType.books,
        cutoff: true,
        now: _now,
      );

      expect(sections.single.items.single.line, 'Samantha Harvey\u00A0· epub');
    });

    test('a record with no author falls back to its own fields', () {
      final sections = serviceWantedSections(
        [
          {
            'id': 4,
            'title': 'James',
            'authorId': 9,
            'authorName': 'Percival Everett',
          },
        ],
        ServiceType.books,
        cutoff: false,
        now: _now,
      );
      final item = sections.single.items.single;

      expect(item.line, 'Percival Everett');
      expect(item.mediaId, 9);
    });

    test('a record that is not a map is skipped, and none is no section', () {
      expect(
        serviceWantedSections(
          ['nope'],
          ServiceType.books,
          cutoff: false,
          now: _now,
        ),
        isEmpty,
      );
      expect(
        serviceWantedSections(
          const [],
          ServiceType.books,
          cutoff: true,
          now: _now,
        ),
        isEmpty,
      );
    });

    test('a book is out when its date has passed or it has none', () {
      final future = _missing([
        book(release: '2027-06-01'),
      ], ServiceType.books).single;
      final undated = _missing([book(release: null)], ServiceType.books).single;

      expect(future.out, isFalse);
      expect(undated.out, isTrue);
    });
  });

  test('series is one unheaded section with the title alone', () {
    final sections = serviceWantedSections(
      [
        {
          'title': 'Severance',
          'series': {'title': 'Severance'},
        },
      ],
      ServiceType.series,
      cutoff: false,
      now: _now,
    );

    expect(sections, hasLength(1));
    expect(sections.single.title, isNull);
    expect(sections.single.items.single.title, 'Severance');
    expect(sections.single.items.single.line, '');
  });

  group('sonarrWantedSeriesLine', () {
    test('one episode in one season reads as the episode alone', () {
      expect(sonarrWantedSeriesLine(1, 1), '1 episode');
    });

    test('three episodes in one season leaves out the seasons part', () {
      expect(sonarrWantedSeriesLine(3, 1), '3 episodes');
    });

    test('twelve episodes over two seasons names both', () {
      expect(
        sonarrWantedSeriesLine(12, 2),
        '12 episodes${dotSeparator}2 seasons',
      );
    });
  });
}
