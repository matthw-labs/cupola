import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/domain/deluge_queue_order.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';

void main() {
  final now = DateTime(2026, 12, 21, 21);
  final seconds = now.millisecondsSinceEpoch ~/ 1000;

  DelugeTorrent torrent(String hash, Map<String, Object?> fields) =>
      DelugeTorrent.fromJson(hash, {
        'name': 'Job $hash',
        'total_size': 1024,
        ...fields,
      }, readAt: seconds);

  test('a blocking failure takes precedence over the state', () {
    expect(
      DelugeQueueGroup.of(
        torrent('a', {
          'state': 'Seeding',
          'is_finished': true,
          'private': true,
          'tracker_status': 'Error: unregistered torrent',
        }),
        now,
      ),
      DelugeQueueGroup.attention,
    );
    expect(
      DelugeQueueGroup.of(torrent('b', {'state': 'Checking'}), now),
      DelugeQueueGroup.waiting,
    );
    expect(
      DelugeQueueGroup.of(torrent('c', {'state': 'Paused'}), now),
      DelugeQueueGroup.stopped,
    );
  });

  test('a brief lack of peers stays under Downloading', () {
    final row = torrent('a', {
      'state': 'Downloading',
      'time_added': seconds - 7200,
      'time_since_transfer': 300,
      'active_time': 7200,
    });
    expect(DelugeQueueGroup.of(row, now), DelugeQueueGroup.downloading);
    expect(delugeTrouble(row, now), isNull);
    // Under Needs you, the row says why: Deluge itself still says Downloading.
    final later = now.add(const Duration(minutes: 30));
    expect(DelugeQueueGroup.of(row, later), DelugeQueueGroup.attention);
    expect(delugeTrouble(row, later), 'Stuck');
  });

  test('unknown numbers stay last in either direction, distinct from zero', () {
    final rows = [
      torrent('c', {}),
      torrent('a', {'download_payload_rate': 0}),
      torrent('b', {'download_payload_rate': 1800}),
      torrent('d', {'download_payload_rate': 1800}),
    ];
    Iterable<String> order({bool reverse = false, bool stale = false}) =>
        DelugeQueueSort.download
            .order(rows, reverse: reverse, stale: stale)
            .map((torrent) => torrent.hash);

    expect(order(), ['b', 'd', 'a', 'c']);
    expect(order(reverse: true), ['a', 'b', 'd', 'c']);
    expect(order(stale: true), ['c', 'a', 'b', 'd']);
  });

  test('queue order uses daemon positions, and a finished one has none', () {
    final rows = [
      torrent('a', {'queue': -1}),
      torrent('b', {'queue': 1}),
      torrent('c', {'queue': 0}),
    ];
    expect(
      DelugeQueueSort.queue
          .order(rows, reverse: false, stale: false)
          .map((torrent) => torrent.hash),
      ['c', 'b', 'a'],
    );
  });
}
