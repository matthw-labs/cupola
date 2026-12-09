import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/queue_order.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';

Torrent _torrent(String hash, {Object? priority}) => Torrent.fromJson({
  'hash': hash,
  'name': hash,
  'state': 'downloading',
  'size': 1024,
  'progress': 0.5,
  'priority': ?priority,
});

void main() {
  group('the priority qBittorrent reports', () {
    // WebUI API, *Get torrent list*: "Torrent priority. Returns -1 if queuing
    // is disabled or torrent is in seed mode".
    test('a real position is kept', () {
      expect(_torrent('a', priority: 3).priority, 3);
      expect(_torrent('a', priority: 3).hasQueuePriority, isTrue);
      // 0 is a position the wiki does not name, so it is not "absent".
      expect(_torrent('a', priority: 0).hasQueuePriority, isTrue);
    });

    test(
      '-1 is no place, for a seed-mode torrent or a server not queueing',
      () {
        expect(_torrent('a', priority: -1).hasQueuePriority, isFalse);
      },
    );

    test(
      'an answer without the key reads as no place, never as position 0',
      () {
        final torrent = _torrent('a');
        expect(torrent.priority, -1);
        expect(torrent.hasQueuePriority, isFalse);
      },
    );
  });

  group('queue order', () {
    test('is offered only when at least one torrent has a real position', () {
      // A seed-mode torrent keeps -1 with queueing on, which is why the test is
      // "any real position" and not "this torrent's".
      expect(qbittorrentQueueOrderingAvailable([]), isFalse);
      expect(
        qbittorrentQueueOrderingAvailable([
          _torrent('a', priority: -1),
          _torrent('b', priority: -1),
        ]),
        isFalse,
      );
      expect(
        qbittorrentQueueOrderingAvailable([
          _torrent('a', priority: -1),
          _torrent('b', priority: 2),
        ]),
        isTrue,
      );
    });

    test('sorts ascending by position, with no place last', () {
      final torrents = [
        _torrent('seeding', priority: -1),
        _torrent('third', priority: 4),
        _torrent('first', priority: 0),
        _torrent('none'),
      ];
      final ordered = DownloadQueueSort.queue.orderRows(
        torrents,
        (torrent) => qbittorrentQueueSortKey(torrent),
        reverse: false,
      );

      expect(
        [for (final torrent in ordered) torrent.name],
        ['first', 'third', 'seeding', 'none'],
      );
    });
  });
}
