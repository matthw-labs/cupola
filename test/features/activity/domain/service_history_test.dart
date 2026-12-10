import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/activity/domain/activity_record_words.dart';
import 'package:cupola/features/activity/domain/service_history.dart';
import 'package:cupola/features/activity/domain/service_type.dart';

final _now = DateTime(2026, 10, 8, 12);

/// One history record, dated by its local wall-clock time.
Map<String, dynamic> _rec({
  String event = 'downloadFolderImported',
  String? date = '2026-10-08T18:52:00',
  String? downloadId,
  int? movieId,
  int? seriesId,
  int? albumId,
  int? artistId,
  int? bookId,
  int? authorId,
  String? sourceTitle,
  Map<String, dynamic>? movie,
  Map<String, dynamic>? series,
  Map<String, dynamic>? episode,
  Map<String, dynamic>? album,
  Map<String, dynamic>? artist,
  Map<String, dynamic>? book,
  Map<String, dynamic>? author,
  Map<String, dynamic>? data,
  Map<String, dynamic>? quality,
  int? size,
}) {
  final record = <String, dynamic>{'eventType': event};
  void put(String key, Object? value) {
    if (value != null) record[key] = value;
  }

  put('date', date);
  put('downloadId', downloadId);
  put('movieId', movieId);
  put('seriesId', seriesId);
  put('albumId', albumId);
  put('artistId', artistId);
  put('bookId', bookId);
  put('authorId', authorId);
  put('sourceTitle', sourceTitle);
  put('movie', movie);
  put('series', series);
  put('episode', episode);
  put('album', album);
  put('artist', artist);
  put('book', book);
  put('author', author);
  put('data', data);
  put('quality', quality);
  put('size', size);
  return record;
}

Map<String, dynamic> _movie(int id, {String at = '2026-10-08T18:52:00'}) =>
    _rec(movieId: id, movie: {'title': 'Dune', 'year': 2021}, date: at);

Map<String, dynamic> _episode(
  int season,
  int number, {
  String at = '2026-10-08T18:52:00',
  String? downloadId,
  String event = 'downloadFolderImported',
}) => _rec(
  seriesId: 9,
  event: event,
  date: at,
  downloadId: downloadId,
  series: {'title': 'Severance'},
  episode: {'seasonNumber': season, 'episodeNumber': number},
);

List<ServiceHistoryItem> _fold(List<Object> records, ServiceType type) =>
    foldServiceHistory(records, type);

/// One Readarr record: a book, its author, and the ids Readarr puts beside
/// them.
Map<String, dynamic> _book(
  int bookId, {
  String title = 'Orbital',
  String at = '2026-10-08T18:52:00',
  String? downloadId,
  String event = 'bookFileImported',
}) => _rec(
  bookId: bookId,
  authorId: 3,
  event: event,
  date: at,
  downloadId: downloadId,
  book: {'id': bookId, 'title': title},
  author: {'id': 3, 'authorName': 'Samantha Harvey'},
);

void main() {
  group('folding, rule A (one download, one event, one day)', () {
    test('records of one download fold across a record in between', () {
      final items = _fold([
        _rec(
          movieId: 1,
          downloadId: 'X',
          movie: {'title': 'Dune', 'year': 2021},
        ),
        _movie(2),
        _rec(
          movieId: 1,
          downloadId: 'X',
          movie: {'title': 'Dune', 'year': 2021},
        ),
      ], ServiceType.movies);

      expect(items, hasLength(2));
      expect(items.first.records, hasLength(2));
      expect(items.last.records, hasLength(1));
      expect(items.first.records.first['movieId'], 1);
    });

    test('a different event does not fold', () {
      final items = _fold([
        _rec(movieId: 1, downloadId: 'X', event: 'grabbed'),
        _rec(movieId: 1, downloadId: 'X'),
      ], ServiceType.movies);

      expect(items, hasLength(2));
    });

    test('a different day does not fold', () {
      final items = _fold([
        _rec(movieId: 1, downloadId: 'X', date: '2026-10-08T09:00:00'),
        _rec(movieId: 1, downloadId: 'X', date: '2026-10-07T23:30:00'),
      ], ServiceType.movies);

      expect(items, hasLength(2));
    });

    test('a record whose date does not parse never folds', () {
      final items = _fold([
        _rec(movieId: 1, downloadId: 'X', date: 'soon'),
        _rec(movieId: 1, downloadId: 'X', date: 'soon'),
      ], ServiceType.movies);

      expect(items, hasLength(2));
    });
  });

  group('folding, rule B (no download id, same unit, within two minutes)', () {
    test('adjacent records of one movie within two minutes fold', () {
      final items = _fold([
        _movie(1, at: '2026-10-08T18:52:00'),
        _movie(1, at: '2026-10-08T18:51:00'),
      ], ServiceType.movies);

      expect(items, hasLength(1));
      expect(items.single.records, hasLength(2));
    });

    test('records three minutes apart do not fold', () {
      final items = _fold([
        _movie(1, at: '2026-10-08T18:52:00'),
        _movie(1, at: '2026-10-08T18:49:00'),
      ], ServiceType.movies);

      expect(items, hasLength(2));
    });

    test('records of different units do not fold', () {
      final items = _fold([_movie(1), _movie(2)], ServiceType.movies);

      expect(items, hasLength(2));
    });

    test('records with no unit key never fold', () {
      final items = _fold([
        _rec(event: 'downloadFolderImported'),
        _rec(event: 'downloadFolderImported'),
      ], ServiceType.movies);

      expect(items, hasLength(2));
    });

    test('a record with a download id between two others breaks the run', () {
      final items = _fold([
        _movie(1, at: '2026-10-08T18:52:00'),
        _rec(movieId: 1, downloadId: 'X', date: '2026-10-08T18:52:30'),
        _movie(1, at: '2026-10-08T18:52:50'),
      ], ServiceType.movies);

      expect(items, hasLength(3));
    });

    test('series records fold by season, not across seasons', () {
      final items = _fold([
        _episode(4, 23),
        _episode(4, 22, at: '2026-10-08T18:51:30'),
        _episode(5, 1, at: '2026-10-08T18:51:00'),
      ], ServiceType.series);

      expect(items, hasLength(2));
      expect(items.first.records, hasLength(2));
    });

    test('music records fold by album', () {
      final items = _fold([
        _rec(
          albumId: 3,
          artistId: 2,
          album: {'title': 'Kid A'},
          artist: {'artistName': 'Radiohead'},
        ),
        _rec(
          albumId: 3,
          artistId: 2,
          date: '2026-10-08T18:51:00',
          album: {'title': 'Kid A'},
          artist: {'artistName': 'Radiohead'},
        ),
        _rec(
          albumId: 4,
          artistId: 2,
          album: {'title': 'Amnesiac'},
          artist: {'artistName': 'Radiohead'},
        ),
      ], ServiceType.music);

      expect(items, hasLength(2));
      expect(items.first.records, hasLength(2));
    });

    test('book records fold by book, not by author', () {
      final items = _fold([
        _book(11, at: '2026-10-08T18:52:00'),
        _book(11, at: '2026-10-08T18:51:30'),
        _book(12, title: 'The Western Wind', at: '2026-10-08T18:51:00'),
      ], ServiceType.books);

      expect(items, hasLength(2));
      expect(items.first.records, hasLength(2));
    });
  });

  test('order is the server order, and skipped entries are not records', () {
    final items = _fold([
      _rec(movieId: 5, movie: {'title': 'Heat'}),
      'not a record',
      _rec(movieId: 6, movie: {'title': 'Alien'}),
    ], ServiceType.movies);

    expect(items.map((item) => item.title), ['Heat', 'Alien']);
  });

  group('title and detail', () {
    test('one episode reads its code', () {
      final item = _fold([_episode(4, 23)], ServiceType.series).single;

      expect(item.title, 'Severance');
      expect(item.detail, 'S4\u00A0E23');
      expect(item.heading, 'Severance\u00A0· S4\u00A0E23');
    });

    test('several episodes of one season read the season', () {
      final item = _fold([
        _episode(4, 23),
        _episode(4, 22, at: '2026-10-08T18:51:30'),
      ], ServiceType.series).single;

      expect(item.detail, 'Season 4');
    });

    test('episodes of several seasons in one download read no detail', () {
      final item = _fold([
        _episode(4, 23, downloadId: 'PACK'),
        _episode(5, 1, at: '2026-10-08T18:51:00', downloadId: 'PACK'),
      ], ServiceType.series).single;

      expect(item.detail, isNull);
      expect(item.heading, 'Severance');
    });

    test('music reads the artist beside the album', () {
      final item = _fold([
        _rec(
          albumId: 3,
          album: {'title': 'Kid A'},
          artist: {'artistName': 'Radiohead'},
        ),
      ], ServiceType.music).single;

      expect(item.title, 'Kid A');
      expect(item.detail, 'Radiohead');
      expect(item.heading, 'Kid A\u00A0· Radiohead');
    });

    test('a movie reads its year in the title and no detail', () {
      final item = _fold([_movie(1)], ServiceType.movies).single;

      expect(item.title, 'Dune (2021)');
      expect(item.detail, isNull);
    });

    test('a book reads its title and its author, and opens the author', () {
      final item = _fold([_book(11)], ServiceType.books).single;

      expect(item.title, 'Orbital');
      expect(item.detail, 'Samantha Harvey');
      expect(item.heading, 'Orbital\u00A0· Samantha Harvey');
      // The app has an author's page and no book page: the author is the one a
      // history row opens.
      expect(item.mediaId, 3);
    });

    test('a folded book group counts books, not files', () {
      final item = _fold([
        _book(11, downloadId: 'X', event: 'grabbed'),
        _book(12, downloadId: 'X', event: 'grabbed'),
      ], ServiceType.books).single;

      expect(item.countLabel, '2 books');
    });
  });

  group('release, the machine name', () {
    test('one record reads its own source title', () {
      final item = _fold([
        _rec(
          movieId: 1,
          movie: {'title': 'Dune'},
          sourceTitle: 'Dune.2021.2160p',
        ),
      ], ServiceType.movies).single;

      expect(item.release, 'Dune.2021.2160p');
    });

    test('one record whose source title is its title reads none', () {
      final item = _fold([
        _rec(movieId: 1, movie: {'title': 'Dune'}, sourceTitle: 'Dune'),
      ], ServiceType.movies).single;

      expect(item.release, isNull);
    });

    test('a group reads the source title of its grabbed sibling', () {
      final items = _fold([
        _rec(
          event: 'grabbed',
          downloadId: 'D1',
          sourceTitle: 'Kid.A.FLAC',
          albumId: 3,
          album: {'title': 'Kid A'},
        ),
        _rec(
          downloadId: 'D1',
          albumId: 3,
          album: {'title': 'Kid A'},
          sourceTitle: 'track one',
        ),
        _rec(
          downloadId: 'D1',
          albumId: 3,
          album: {'title': 'Kid A'},
          sourceTitle: 'track two',
          date: '2026-10-08T18:51:00',
        ),
      ], ServiceType.music);

      expect(items, hasLength(2));
      expect(items[1].records, hasLength(2));
      expect(items[1].release, 'Kid.A.FLAC');
    });

    test('twelve imports and their grab fold in one call: the import reads '
        'the grab\'s release', () {
      final items = _fold([
        for (var track = 0; track < 12; track++)
          _rec(
            downloadId: 'D1',
            albumId: 3,
            album: {'title': 'Kid A'},
            sourceTitle: 'track ${track + 1}',
            date: '2026-10-08T18:${(52 - track).toString().padLeft(2, '0')}:00',
          ),
        _rec(
          event: 'grabbed',
          downloadId: 'D1',
          sourceTitle: 'Kid.A.FLAC',
          albumId: 3,
          album: {'title': 'Kid A'},
          date: '2026-10-08T17:00:00',
        ),
      ], ServiceType.music);

      expect(items, hasLength(2));
      expect(items.first.records, hasLength(12));
      expect(items.first.release, 'Kid.A.FLAC');
    });

    test('a group with no grabbed sibling reads none', () {
      final item = _fold([
        _rec(downloadId: 'D1', albumId: 3, album: {'title': 'Kid A'}),
        _rec(
          downloadId: 'D1',
          albumId: 3,
          album: {'title': 'Kid A'},
          date: '2026-10-08T18:51:00',
        ),
      ], ServiceType.music).single;

      expect(item.release, isNull);
    });
  });

  group('event line, tone and reason', () {
    test('the event with the clock time of the newest record', () {
      final item = _fold([_movie(1)], ServiceType.movies).single;

      expect(item.eventLine, 'Imported 18:52');
      expect(item.tone, StatusTone.success);
    });

    test('the bare event word when no record has a date', () {
      final item = _fold([
        _rec(movieId: 1, date: null),
      ], ServiceType.movies).single;

      expect(item.at, isNull);
      expect(item.eventLine, 'Imported');
    });

    test('a failure carries its reason, anything else does not', () {
      final failed = _fold([
        _rec(
          event: 'downloadFailed',
          movieId: 1,
          movie: {'title': 'Dune'},
          data: {
            'statusMessages': ['Not a match'],
          },
        ),
      ], ServiceType.movies).single;
      final imported = _fold([
        _rec(
          movieId: 1,
          data: {
            'statusMessages': ['Not a match'],
          },
        ),
      ], ServiceType.movies).single;

      expect(failed.reason, 'Not a match');
      expect(imported.reason, isNull);
    });
  });

  group('count, size, quality, indexer', () {
    test(
      'a count is given only for several records, in the unit of the type',
      () {
        final movies = _fold([
          _movie(1),
          _movie(1, at: '2026-10-08T18:51:00'),
        ], ServiceType.movies).single;
        final single = _fold([_movie(1)], ServiceType.movies).single;
        final series = _fold([
          _episode(4, 23),
          _episode(4, 22, at: '2026-10-08T18:51:30'),
        ], ServiceType.series).single;
        final music = _fold([
          for (var i = 0; i < 12; i++)
            _rec(
              albumId: 3,
              album: {'title': 'Kid A'},
              date: '2026-10-08T18:52:00',
            ),
        ], ServiceType.music).single;

        expect(movies.countLabel, '2 files');
        expect(single.countLabel, isNull);
        expect(series.countLabel, '2 episodes');
        expect(music.countLabel, '12 tracks');
      },
    );

    test('the size is the sum when every record has one', () {
      final item = _fold([
        _rec(movieId: 1, data: {'size': 100}),
        _rec(movieId: 1, date: '2026-10-08T18:51:00', size: 200),
      ], ServiceType.movies).single;

      expect(item.sizeLabel, formatActivitySize(300));
    });

    test('no size when one record has none', () {
      final item = _fold([
        _rec(movieId: 1, data: {'size': 100}),
        _rec(movieId: 1, date: '2026-10-08T18:51:00'),
      ], ServiceType.movies).single;

      expect(item.sizeLabel, isNull);
    });

    test('the quality is shown when the same on every record', () {
      const webdl = {
        'quality': {'name': 'WEBDL-1080p'},
      };
      const bluray = {
        'quality': {'name': 'Bluray-720p'},
      };
      final same = _fold([
        _rec(movieId: 1, quality: webdl),
        _rec(movieId: 1, date: '2026-10-08T18:51:00', quality: webdl),
      ], ServiceType.movies).single;
      final mixed = _fold([
        _rec(movieId: 1, quality: webdl),
        _rec(movieId: 1, date: '2026-10-08T18:51:00', quality: bluray),
      ], ServiceType.movies).single;

      expect(same.quality, 'WEBDL-1080p');
      expect(mixed.quality, isNull);
    });

    test('the indexer is shown on a grabbed record only', () {
      final grabbed = _fold([
        _rec(event: 'grabbed', movieId: 1, data: {'indexer': 'NZBgeek'}),
      ], ServiceType.movies).single;
      final imported = _fold([
        _rec(movieId: 1, data: {'indexer': 'NZBgeek'}),
      ], ServiceType.movies).single;

      expect(grabbed.indexer, 'NZBgeek');
      expect(imported.indexer, isNull);
    });

    test('the meta line joins the known parts with the dot', () {
      final item = _fold([
        _rec(
          event: 'grabbed',
          movieId: 1,
          data: {'indexer': 'NZBgeek', 'size': 100},
          quality: {
            'quality': {'name': 'WEBDL-1080p'},
          },
        ),
        _rec(
          event: 'grabbed',
          movieId: 1,
          date: '2026-10-08T18:51:00',
          data: {'indexer': 'NZBgeek', 'size': 100},
          quality: {
            'quality': {'name': 'WEBDL-1080p'},
          },
        ),
      ], ServiceType.movies).single;

      expect(
        item.metaLine,
        [
          '2 files',
          formatActivitySize(200),
          'WEBDL-1080p',
          'NZBgeek',
        ].join('\u00A0· '),
      );
    });

    test('the spoken label and value', () {
      final item = _fold([
        _rec(
          event: 'downloadFailed',
          movieId: 1,
          movie: {'title': 'Dune', 'year': 2021},
          data: {
            'statusMessages': ['Not a match'],
          },
        ),
      ], ServiceType.movies).single;
      final series = _fold([_episode(4, 23)], ServiceType.series).single;

      expect(item.spokenLabel, 'Dune (2021)');
      expect(item.spokenValue, 'Failed 18:52, Not a match');
      expect(series.spokenLabel, 'Severance, S4\u00A0E23');
    });
  });

  test(
    'the media id is the movie, the series or the artist, and none at zero',
    () {
      expect(_fold([_movie(7)], ServiceType.movies).single.mediaId, 7);
      expect(_fold([_movie(0)], ServiceType.movies).single.mediaId, isNull);
      expect(_fold([_episode(4, 23)], ServiceType.series).single.mediaId, 9);
      expect(
        _fold([
          _rec(artistId: 3, album: {'title': 'Kid A'}),
        ], ServiceType.music).single.mediaId,
        3,
      );
    },
  );

  group('days', () {
    test('today, yesterday, a named day, then no date last', () {
      final items = _fold([
        _movie(1, at: '2026-10-08T09:00:00'),
        _movie(2, at: '2026-10-07T20:00:00'),
        _movie(3, at: '2026-10-06T10:00:00'),
        _rec(movieId: 4, date: null),
      ], ServiceType.movies);

      final days = serviceHistoryDays(items, now: _now);

      expect(days.map((day) => day.label), [
        'Today',
        'Yesterday',
        'Tue 6 Oct',
        'No date',
      ]);
    });

    test('the items of a day are counted as items, not as records', () {
      final items = _fold([
        _episode(4, 23),
        _episode(4, 22, at: '2026-10-08T18:51:30'),
        _movie(1, at: '2026-10-08T10:00:00'),
      ], ServiceType.series);

      final days = serviceHistoryDays(items, now: _now);

      expect(days, hasLength(1));
      expect(days.single.items, hasLength(2));
    });
  });

  group('a folder fed a page at a time', () {
    test('a later page folding into an earlier group rebuilds only it', () {
      final folder = ServiceHistoryFolder(ServiceType.movies);
      folder.add([
        _rec(
          movieId: 1,
          downloadId: 'X',
          movie: {'title': 'Dune', 'year': 2021},
        ),
        _movie(2),
      ]);
      final first = folder.items;
      expect(first, hasLength(2));

      // The second page carries another record of download X: it folds
      // into the first group, which is rebuilt, and only it.
      folder.add([
        _rec(
          movieId: 1,
          downloadId: 'X',
          movie: {'title': 'Dune', 'year': 2021},
          date: '2026-10-08T18:50:00',
        ),
      ]);
      final second = folder.items;
      expect(second.first.records, hasLength(2));
      expect(identical(second[1], first[1]), isTrue);
      expect(identical(second[0], first[0]), isFalse);
    });

    test('a grabbed release arriving on a later page reaches its group', () {
      final folder = ServiceHistoryFolder(ServiceType.movies);
      folder.add([
        _rec(
          movieId: 1,
          downloadId: 'X',
          event: 'downloadFolderImported',
          movie: {'title': 'Dune', 'year': 2021},
        ),
        _rec(
          movieId: 1,
          downloadId: 'X',
          event: 'downloadFolderImported',
          movie: {'title': 'Dune', 'year': 2021},
          date: '2026-10-08T18:50:00',
        ),
      ]);
      expect(folder.items.single.records, hasLength(2));

      folder.add([
        _rec(
          movieId: 1,
          downloadId: 'X',
          event: 'grabbed',
          sourceTitle: 'Dune.2021.1080p.WEB-DL',
          movie: {'title': 'Dune', 'year': 2021},
          date: '2026-10-08T18:40:00',
        ),
      ]);
      final items = folder.items;
      final folded = items.firstWhere(
        (item) => item.eventType == 'downloadFolderImported',
      );
      expect(folded.records, hasLength(2));
      expect(folded.release, 'Dune.2021.1080p.WEB-DL');
    });

    test('fed in pages it folds as one fold of the whole walk', () {
      final records = [
        _episode(4, 23),
        _episode(4, 22, at: '2026-10-08T18:51:30'),
        _movie(1, at: '2026-10-08T10:00:00'),
        _rec(
          movieId: 5,
          downloadId: 'Y',
          movie: {'title': 'Arrival', 'year': 2016},
          date: '2026-10-07T20:00:00',
        ),
      ];
      final folder = ServiceHistoryFolder(ServiceType.series)
        ..add(records.sublist(0, 2))
        ..add(records.sublist(2));
      final paged = folder.items;
      final whole = _fold(records, ServiceType.series);

      expect(paged, hasLength(whole.length));
      for (var i = 0; i < whole.length; i++) {
        expect(paged[i].records, whole[i].records, reason: 'item $i');
        expect(paged[i].release, whole[i].release, reason: 'item $i');
        expect(paged[i].title, whole[i].title, reason: 'item $i');
      }
    });
  });
}
