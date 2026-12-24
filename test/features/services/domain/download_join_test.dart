import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/download_join.dart';

typedef _Arr = ({String name, String? downloadId});
typedef _Client = ({String name, String? id});

DownloadJoin<_Arr, _Client> _join(List<_Arr> arr, List<_Client> clients) =>
    joinDownloads<_Arr, _Client>(
      arr: arr,
      clients: clients,
      arrDownloadId: (row) => row.downloadId,
      clientDownloadId: (row) => row.id,
    );

void main() {
  group('joinDownloads', () {
    test('an arr row meets its torrent across the two spellings of the '
        'hash', () {
      final join = _join(
        [(name: 'Sprite Fright', downloadId: 'A1F0C3D4')],
        [(name: 'Sprite.Fright.2021.1080p.WEB', id: 'a1f0c3d4')],
      );
      expect(join.joined.single.client?.name, 'Sprite.Fright.2021.1080p.WEB');
      expect(join.unclaimed, isEmpty);
    });

    test('the episodes of one season pack all meet its one torrent', () {
      final join = _join(
        [
          (name: 'S2 E1', downloadId: 'PACK'),
          (name: 'S2 E2', downloadId: 'pack'),
        ],
        [(name: 'The.Boys.S02.1080p', id: 'pack')],
      );
      expect(join.joined.map((row) => row.client?.name), [
        'The.Boys.S02.1080p',
        'The.Boys.S02.1080p',
      ]);
      expect(join.unclaimed, isEmpty);
    });

    test('a row with no id joins nothing, and a torrent added by hand stays '
        'its own', () {
      final join = _join(
        [
          (name: 'Unknown', downloadId: null),
          (name: 'Blank', downloadId: '  '),
        ],
        [(name: 'ubuntu.iso', id: 'u1'), (name: 'nameless', id: null)],
      );
      expect(join.joined.map((row) => row.client), [null, null]);
      expect(join.unclaimed.map((row) => row.name), ['ubuntu.iso', 'nameless']);
    });

    test('the arr keeps its order, the clients theirs, and the first client '
        'with an id wins it', () {
      final join = _join(
        [(name: 'B', downloadId: 'b'), (name: 'A', downloadId: 'a')],
        [
          (name: 'a in qBittorrent', id: 'a'),
          (name: 'a in Transmission', id: 'A'),
          (name: 'b', id: 'b'),
        ],
      );
      expect(join.joined.map((row) => (row.arr.name, row.client?.name)), [
        ('B', 'b'),
        ('A', 'a in qBittorrent'),
      ]);
      expect(join.unclaimed.map((row) => row.name), ['a in Transmission']);
    });
  });
}
