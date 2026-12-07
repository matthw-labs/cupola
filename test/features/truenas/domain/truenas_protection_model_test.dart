import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/models/data_protection.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';

import '../../../test_helpers/fixtures.dart';

void main() {
  group('replication', () {
    final tasks = [
      for (final json in jsonFixtureList('truenas/replication_tasks.json'))
        TrueNasProtectionTask.fromJson(
          TrueNasTaskKind.replication,
          json as Map<String, dynamic>,
        ),
    ];

    test('reads the last run: state, time and the failure text in full', () {
      final ok = tasks.first;
      expect(ok.rawState, 'FINISHED');
      expect(
        ok.at,
        DateTime.fromMillisecondsSinceEpoch(1767000000000, isUtc: true),
      );
      expect(ok.failure, isNull);

      final failed = tasks.last;
      expect(failed.rawState, 'ERROR');
      expect(failed.failure, contains('Connection refused'));
      expect(failed.failure, endsWith('port 22: Connection refused'));
    });

    test('reads the schedule, auto, periodic snapshot ids and datasets', () {
      final ok = tasks.first;
      expect(ok.schedule, {
        'minute': '0',
        'hour': '3',
        'dom': '*',
        'month': '*',
        'dow': '*',
      });
      expect(ok.auto, isTrue);
      expect(ok.periodicSnapshotIds, [1]);
      expect(ok.sourceDatasets, ['tank/media']);
      expect(ok.targetDataset, 'backup/media');
      expect(ok.transport, 'SSH');
      expect(ok.direction, 'PUSH');
      expect(ok.lifetimeValue, isNull);
      expect(ok.recursive, isFalse);

      final failed = tasks.last;
      expect(failed.schedule, isNull);
      expect(failed.auto, isFalse);
      expect(failed.periodicSnapshotIds, isEmpty);
      expect(failed.sourceDatasets, ['tank/photos', 'tank/docs']);
    });
  });

  test('a cloud sync reads its failed job: time, error and path', () {
    final task = TrueNasProtectionTask.fromJson(
      TrueNasTaskKind.cloudSync,
      jsonFixtureList('truenas/cloud_sync_tasks.json').single
          as Map<String, dynamic>,
    );
    expect(task.rawState, 'FAILED');
    expect(
      task.at,
      DateTime.fromMillisecondsSinceEpoch(1767003600000, isUtc: true),
    );
    expect(task.failure, '[EFAULT] Failed to upload: bucket not found');
    expect(task.path, '/mnt/tank/photos');
    expect(task.direction, 'PUSH');
    expect(task.schedule?['dow'], '1-5');
  });

  test('an rsync reads its job and its remote host', () {
    final task = TrueNasProtectionTask.fromJson(
      TrueNasTaskKind.rsync,
      jsonFixtureList('truenas/rsync_tasks.json').single
          as Map<String, dynamic>,
    );
    expect(task.rawState, 'FINISHED');
    expect(task.at, isNotNull);
    expect(task.failure, isNull);
    expect(task.path, '/mnt/tank/media');
    expect(task.remoteHost, 'nas2.lan');
    expect(task.schedule?['hour'], '*/6');
  });

  test('a snapshot task reads retention, recursion and its schedule', () {
    final task = TrueNasProtectionTask.fromJson(
      TrueNasTaskKind.snapshot,
      jsonFixtureList('truenas/snapshot_tasks.json').single
          as Map<String, dynamic>,
    );
    expect(task.lifetimeValue, 4);
    expect(task.lifetimeUnit, 'WEEK');
    expect(task.recursive, isTrue);
    expect(task.rawState, isNull);
    expect(task.schedule, isNull);
  });

  test('a snapshot task carries its last state when TrueNAS sends one', () {
    final task = TrueNasProtectionTask.fromJson(TrueNasTaskKind.snapshot, {
      'id': 3,
      'dataset': 'tank/docs',
      'enabled': true,
      'recursive': false,
      'state': {
        'state': 'FINISHED',
        'datetime': {r'$date': 1767000000000},
      },
    });
    expect(task.rawState, 'FINISHED');
    expect(task.at, isNotNull);
    expect(task.recursive, isFalse);
  });

  test('a scrub task reads its pool and threshold', () {
    final task = TrueNasProtectionTask.fromJson(
      TrueNasTaskKind.scrub,
      jsonFixtureList('truenas/scrub_tasks.json').first as Map<String, dynamic>,
    );
    expect(task.poolName, 'tank');
    expect(task.threshold, 35);
    expect(task.rawState, isNull);
    expect(task.lifetimeValue, isNull);
  });

  test('a pool reads the last scan errors', () {
    final pool = TrueNasPool.fromJson({
      'id': 1,
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'scan': {'function': 'SCRUB', 'state': 'FINISHED', 'errors': 3},
    });
    expect(pool.scanErrors, 3);
    expect(pool.scanFunction, 'SCRUB');
  });
}
