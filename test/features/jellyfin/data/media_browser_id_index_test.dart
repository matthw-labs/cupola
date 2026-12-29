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
      {'Id': 'home-video'},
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
    expect(index.count, 3);
  });

  test('is read again once past its life', () {
    expect(index.isFresh(readAt.add(const Duration(minutes: 9))), isTrue);
    expect(index.isFresh(readAt.add(MediaBrowserIdIndex.life)), isFalse);
  });
}
