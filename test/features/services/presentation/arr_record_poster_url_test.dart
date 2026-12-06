import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/presentation/services_history.dart';

void main() {
  const baseUrl = 'https://lidarr.example';
  const apiKey = 'key';

  Map<String, dynamic> cover(String coverType, String remote) => {
    'coverType': coverType,
    'remoteUrl': remote,
  };

  String resolve(Map<String, dynamic> record) =>
      arrRecordPosterUrl(record, baseUrl: baseUrl, apiKey: apiKey);

  test('a wanted album resolves to its own cover, not the artist poster', () {
    final url = resolve({
      'title': 'Album',
      'images': [cover('cover', 'https://img.example/album-cover.jpg')],
      'artist': {
        'artistName': 'Artist',
        'images': [cover('poster', 'https://img.example/artist-poster.jpg')],
      },
    });

    expect(url, contains('album-cover'));
  });

  test(
    'a history record with an embedded album resolves to the album cover',
    () {
      final url = resolve({
        'eventType': 'trackFileImported',
        'album': {
          'title': 'Album',
          'images': [cover('cover', 'https://img.example/album-cover.jpg')],
        },
        'artist': {
          'artistName': 'Artist',
          'images': [cover('poster', 'https://img.example/artist-poster.jpg')],
        },
      });

      expect(url, contains('album-cover'));
    },
  );

  test('a record with only an artist resolves to the artist poster', () {
    final url = resolve({
      'artist': {
        'artistName': 'Artist',
        'images': [cover('poster', 'https://img.example/artist-poster.jpg')],
      },
    });

    expect(url, contains('artist-poster'));
  });

  test('a record with no artwork resolves to nothing', () {
    expect(resolve({'title': 'Nothing'}), isEmpty);
  });
}
