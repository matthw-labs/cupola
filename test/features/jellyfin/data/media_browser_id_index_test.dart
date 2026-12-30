import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/jellyfin/data/media_browser_id_index.dart';

void main() {
  final readAt = DateTime(2026, 12, 29, 12);
  final index = MediaBrowserIdIndex(
    mediaBrowserIdRowsFromJson(const [
      {
        'Id': 'hd',
        'ProviderIds': {'Tmdb': '603', 'Imdb': 'tt0133093'},
      },
      {
        'Id': 'uhd',
        'ProviderIds': {'tmdb': '603'},
      },
      {'Id': 'home-video', 'Name': 'The  Matrix!', 'ProductionYear': 1999},
      {'Id': 'undated', 'Name': 'the matrix'},
      'not a row',
    ]),
    readAt: readAt,
  );

  test('every item that holds any of the ids, whatever their case', () {
    expect(index.itemsWith(tmdbId: '603'), {'hd', 'uhd'});
    expect(index.itemsWith(imdbId: 'TT0133093'), {'hd'});
    expect(index.itemsWith(tmdbId: '1', imdbId: 'tt0133093'), {'hd'});
    expect(index.itemsWith(tvdbId: '603'), isEmpty);
    expect(index.itemsWith(), isEmpty);
  });

  test('counts what the server listed, ids or not', () {
    expect(index.count, 4);
  });

  test('every item of a title and year, one with no year among them', () {
    expect(index.itemsTitled('The Matrix', 1999), {'home-video', 'undated'});
    expect(index.itemsTitled('The Matrix', 2021), {'undated'});
    expect(index.itemsTitled('Matrix', 1999), isEmpty);
    expect(index.itemsTitled(null, 1999), isEmpty);
  });

  test('is read again once past its life', () {
    expect(index.isFresh(readAt.add(const Duration(minutes: 9))), isTrue);
    expect(index.isFresh(readAt.add(MediaBrowserIdIndex.life)), isFalse);
  });
}
