import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/data/dataset_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';

/// A [TrueNasWsClient] that records every RPC and answers each method from
/// [answers], so the reads can be checked for the exact params they send.
class _ReadingClient extends TrueNasWsClient {
  _ReadingClient(this.answers)
    : super(baseUrl: 'https://nas.local', apiKey: 'key');

  final Map<String, Object?> answers;
  final List<(String, List<dynamic>)> calls = [];
  final List<Duration?> timeouts = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add((method, params));
    timeouts.add(timeout);
    return answers[method];
  }
}

/// One RPC as the test writes it: the method, then its params.
List<Object> _call(String method, List<dynamic> params) => [method, params];

/// The RPCs a client was sent, in the same shape as [_call].
List<Object> _sent(_ReadingClient client) => [
  for (final (method, params) in client.calls) _call(method, params),
];

void main() {
  group('dataset reads send only what the page reads', () {
    test(
      'the tree asks for used and volsize only, and no user properties',
      () async {
        final client = _ReadingClient({'pool.dataset.query': const <Object>[]});
        await TrueNasDatasetApi(client).getDatasetTree();

        expect(client.timeouts, [truenasHeavyReadTimeout]);
        expect(_sent(client), <Object>[
          _call('pool.dataset.query', [
            const <dynamic>[],
            {
              'extra': {
                'flat': false,
                'properties': ['used', 'volsize'],
                'retrieve_user_props': false,
              },
            },
          ]),
        ]);
      },
    );

    test('one dataset keeps its properties and drops its subtree', () async {
      final client = _ReadingClient({
        'pool.dataset.query': [
          {'id': 'tank/media', 'name': 'tank/media', 'pool': 'tank'},
        ],
      });
      final dataset = await TrueNasDatasetApi(client).getDataset('tank/media');

      expect(dataset?.id, 'tank/media');
      expect(_sent(client), <Object>[
        _call('pool.dataset.query', [
          [
            ['id', '=', 'tank/media'],
          ],
          {
            'extra': {'retrieve_children': false},
          },
        ]),
      ]);
    });

    test(
      'the snapshot list asks for names alone, on the heavy-read timeout',
      () async {
        final client = _ReadingClient({
          'pool.snapshot.query': const <Object>[],
        });
        await TrueNasDatasetApi(
          client,
        ).getSnapshots('tank/media', namespace: TrueNasSnapshotNamespace.pool);

        expect(client.timeouts, [truenasHeavyReadTimeout]);
        expect(_sent(client), <Object>[
          _call('pool.snapshot.query', [
            [
              ['dataset', '=', 'tank/media'],
            ],
            {
              'select': ['name'],
            },
          ]),
        ]);
      },
    );

    test(
      'one snapshot is read by id, with its used space and creation only',
      () async {
        final client = _ReadingClient({'zfs.snapshot.query': const <Object>[]});
        await TrueNasDatasetApi(client).getSnapshotDetail(
          'tank/media@daily',
          namespace: TrueNasSnapshotNamespace.zfs,
        );

        expect(_sent(client), <Object>[
          _call('zfs.snapshot.query', [
            [
              ['id', '=', 'tank/media@daily'],
            ],
            {
              'extra': {
                'properties': ['used', 'creation'],
              },
            },
          ]),
        ]);
      },
    );
  });

  group('the child check', () {
    test('asks one id read for a child under the dataset, ids only', () async {
      final client = _ReadingClient({
        'pool.dataset.query': [
          {'id': 'tank/media/podcasts'},
        ],
      });
      final has = await TrueNasDatasetApi(
        client,
      ).hasChildDatasets('tank/media');

      expect(has, isTrue);
      expect(_sent(client), <Object>[
        _call('pool.dataset.query', [
          [
            ['id', '^', 'tank/media/'],
          ],
          {
            'extra': {
              'flat': true,
              'retrieve_children': false,
              'properties': <String>[],
              'retrieve_user_props': false,
            },
            'select': ['id'],
            'limit': 1,
          },
        ]),
      ]);
    });

    test('an empty answer means no children', () async {
      final client = _ReadingClient({'pool.dataset.query': const <Object>[]});
      expect(
        await TrueNasDatasetApi(client).hasChildDatasets('tank/vol'),
        isFalse,
      );
    });
  });

  group('the snapshot list', () {
    test('rows named only parse id, name and dataset', () {
      final snapshot = TrueNasSnapshot.fromJson({
        'name': 'tank/media@auto-2026-12-08_00-00',
      });
      expect(snapshot.id, 'tank/media@auto-2026-12-08_00-00');
      expect(snapshot.name, 'auto-2026-12-08_00-00');
      expect(snapshot.dataset, 'tank/media');
      expect(snapshot.usedBytes, isNull);
      expect(snapshot.createdMs, isNull);
    });

    test('names sort newest first, given in scrambled order', () async {
      final client = _ReadingClient({
        'pool.snapshot.query': [
          {'name': 'tank/media@auto-2026-11-30_12-00'},
          {'name': 'tank/media@auto-2026-12-08_00-00'},
          {'name': 'tank/media@auto-2026-12-07_00-00'},
        ],
      });
      final snapshots = await TrueNasDatasetApi(
        client,
      ).getSnapshots('tank/media', namespace: TrueNasSnapshotNamespace.pool);

      expect(
        [for (final s in snapshots) s.name],
        [
          'auto-2026-12-08_00-00',
          'auto-2026-12-07_00-00',
          'auto-2026-11-30_12-00',
        ],
      );
    });

    test(
      'a manual name sorts by its plain text among the automatic ones',
      () async {
        final client = _ReadingClient({
          'pool.snapshot.query': [
            {'name': 'tank/media@auto-2026-12-07_00-00'},
            {'name': 'tank/media@before-upgrade'},
            {'name': 'tank/media@auto-2026-12-08_00-00'},
          ],
        });
        final snapshots = await TrueNasDatasetApi(
          client,
        ).getSnapshots('tank/media', namespace: TrueNasSnapshotNamespace.pool);

        expect(
          [for (final s in snapshots) s.name],
          ['before-upgrade', 'auto-2026-12-08_00-00', 'auto-2026-12-07_00-00'],
        );
      },
    );

    test('the full shape of an older server still parses', () {
      final snapshot = TrueNasSnapshot.fromJson({
        'id': 'tank/media@old',
        'name': 'tank/media@old',
        'snapshot_name': 'old',
        'dataset': 'tank/media',
        'properties': {
          'used': {'parsed': 4096},
          'creation': {
            'parsed': {r'$date': 1700000000000},
          },
        },
      });
      expect(snapshot.name, 'old');
      expect(snapshot.usedBytes, 4096);
      expect(snapshot.createdMs, 1700000000000);
    });
  });
}
