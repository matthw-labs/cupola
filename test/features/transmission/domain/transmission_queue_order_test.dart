import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/domain/transmission_queue_order.dart';

void main() {
  final now = DateTime(2026, 11, 18, 21);
  TransmissionTorrent torrent(int id, Map<String, Object> fields) =>
      TransmissionTorrent.fromJson({'id': id, 'name': 'Job $id', ...fields});

  test('a blocking failure takes precedence over the RPC status', () {
    expect(
      TransmissionQueueGroup.of(torrent(1, {'status': 6, 'error': 3}), now),
      TransmissionQueueGroup.attention,
    );
    expect(
      TransmissionQueueGroup.of(torrent(2, {'status': 5}), now),
      TransmissionQueueGroup.waiting,
    );
  });

  test('a torrent paused by a brief lack of peers stays under Downloading', () {
    final lastActivity = now.subtract(const Duration(minutes: 5));
    final row = torrent(1, {
      'status': 4,
      'isStalled': true,
      'activityDate': lastActivity.millisecondsSinceEpoch ~/ 1000,
    });
    expect(
      TransmissionQueueGroup.of(row, now),
      TransmissionQueueGroup.downloading,
    );
    expect(
      TransmissionQueueGroup.of(row, now.add(const Duration(minutes: 30))),
      TransmissionQueueGroup.attention,
    );
  });

  test('unknown numbers stay last in either direction, distinct from zero', () {
    final rows = [
      torrent(3, {}),
      torrent(1, {'rateDownload': 0}),
      torrent(2, {'rateDownload': 1800}),
      torrent(4, {'rateDownload': 1800}),
    ];
    Iterable<int> order({bool reverse = false, bool stale = false}) =>
        TransmissionQueueSort.download
            .order(rows, reverse: reverse, stale: stale)
            .map((torrent) => torrent.id);

    expect(order(), [2, 4, 1, 3]);
    expect(order(reverse: true), [1, 2, 4, 3]);
    expect(order(stale: true), [3, 1, 2, 4]);
  });

  test('queue order uses daemon positions', () {
    final rows = [
      torrent(1, {'queuePosition': 2}),
      torrent(2, {'queuePosition': 1}),
      torrent(3, {}),
    ];
    expect(
      TransmissionQueueSort.queue
          .order(rows, reverse: false, stale: false)
          .map((torrent) => torrent.id),
      [2, 1, 3],
    );
  });
}
