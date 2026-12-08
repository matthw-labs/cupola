import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/data/disk_api.dart';
import 'package:cupola/features/truenas/data/storage_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';

/// Answers each method from a map and records each call, so the request's
/// shape is checked as well as the reading of the reply.
class _FakeWs extends TrueNasWsClient {
  _FakeWs(this.answers) : super(baseUrl: 'https://nas.test', apiKey: 'test');

  final Map<String, Object?> answers;
  final List<(String, List<dynamic>)> calls = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add((method, params));
    return answers[method];
  }
}

void main() {
  group('disk.query', () {
    test('asks for the pool of each disk and reads the rows', () async {
      final ws = _FakeWs({
        'disk.query': [
          {
            'identifier': '{serial}ZL2',
            'name': 'sdb',
            'serial': 'ZL2',
            'size': 4000787030016,
            'model': 'WDC WD40EFRX',
            'type': 'HDD',
            'rotationrate': 5400,
            'pool': 'tank',
            'hddstandby': '30',
          },
          {
            'identifier': '{serial}NV1',
            'name': 'nvme0n1',
            'size': 2000398934016,
            'type': 'SSD',
            'rotationrate': null,
            'pool': null,
            'hddstandby': 'ALWAYS ON',
          },
        ],
      });

      final disks = await TrueNasDiskApi(ws).getDisks();

      expect(ws.calls.single.$1, 'disk.query');
      expect(ws.calls.single.$2, [
        <Object>[],
        {
          'extra': {'pools': true},
        },
      ]);
      expect(disks.map((d) => d.name), ['sdb', 'nvme0n1']);
      expect(disks.first.inPool, isTrue);
      expect(disks.first.pool, 'tank');
      expect(disks.first.rotationRate, 5400);
      expect(disks.last.inPool, isFalse);
      expect(disks.last.rotationRate, isNull);
      expect(disks.last.hddStandby, 'ALWAYS ON');
    });

    test('an empty pool name is no pool', () {
      final disk = TrueNasDisk.fromJson({'name': 'sdc', 'pool': ''});
      expect(disk.pool, isNull);
      expect(disk.inPool, isFalse);
    });
  });

  group('disk.temperatures', () {
    test('one positional list of names, on both releases', () async {
      final ws = _FakeWs({
        'disk.temperatures': {'sda': 34, 'sdb': null},
      });

      final temps = await TrueNasDiskApi(ws).getTemperatures(['sda', 'sdb']);

      // One argument: 25.10's second parameter defaults to false, and 25.04's
      // options dict defaults to {}. Passing a bool or a dict would fail one.
      expect(ws.calls.single.$1, 'disk.temperatures');
      expect(ws.calls.single.$2, [
        ['sda', 'sdb'],
      ]);
      expect(temps['sda']!.celsius, 34.0);
      expect(temps['sdb']!.celsius, isNull);
      expect(temps['sda']!.critical, isNull);
    });

    test('25.10 asks for the thresholds as a second argument and reads each '
        "disk's [temp, critical] pair", () async {
      final ws = _FakeWs({
        'disk.temperatures': {
          'sdb': [72, 70],
          'sdc': [36, null],
        },
      });

      final temps = await TrueNasDiskApi(
        ws,
      ).getTemperatures(['sdb', 'sdc'], includeThresholds: true);

      expect(ws.calls.single.$2, [
        ['sdb', 'sdc'],
        true,
      ]);
      expect(temps['sdb']!.celsius, 72);
      expect(temps['sdb']!.critical, 70);
      expect(temps['sdb']!.isHot, isTrue);
      expect(temps['sdc']!.celsius, 36);
      expect(temps['sdc']!.critical, isNull);
      expect(temps['sdc']!.isHot, isFalse);
    });

    test('a disk is hot at its own threshold and not a degree below it', () {
      expect(
        const TrueNasDiskTemperature(celsius: 70, critical: 70).isHot,
        isTrue,
      );
      expect(
        const TrueNasDiskTemperature(celsius: 69, critical: 70).isHot,
        isFalse,
      );
      expect(const TrueNasDiskTemperature(celsius: 90).isHot, isFalse);
      expect(
        const TrueNasDiskTemperature(critical: 70).isHot,
        isFalse,
        reason: 'no reading is never hot',
      );
    });

    test('thresholds are read on 25.10 and later, never on 25.04 or an '
        'unreadable version', () {
      expect(diskThresholdsOn(null), isFalse);
      expect(diskThresholdsOn(const TrueNasVersion(25, 4, 1)), isFalse);
      expect(diskThresholdsOn(const TrueNasVersion(25, 10)), isTrue);
      expect(diskThresholdsOn(const TrueNasVersion(25, 10, 9)), isTrue);
    });

    test('25.04 sends no second argument and reads no threshold', () async {
      final ws = _FakeWs({
        'disk.temperatures': {'sdb': 72},
      });

      final temps = await TrueNasDiskApi(ws).getTemperatures(['sdb']);

      expect(ws.calls.single.$2, [
        ['sdb'],
      ]);
      expect(temps['sdb']!.celsius, 72);
      expect(temps['sdb']!.critical, isNull);
      expect(temps['sdb']!.isHot, isFalse);
    });

    test('a disk the reply does not name reads as no reading', () async {
      final ws = _FakeWs({'disk.temperatures': <String, Object?>{}});
      final temps = await TrueNasDiskApi(ws).getTemperatures(['sdz']);
      expect(temps['sdz']!.celsius, isNull);
    });

    test('no names asks the server for nothing', () async {
      final ws = _FakeWs({});
      expect(await TrueNasDiskApi(ws).getTemperatures(const []), isEmpty);
      expect(ws.calls, isEmpty);
    });
  });

  group('disk.temperature_agg', () {
    test('names and the seven-day window, read as min, max and avg', () async {
      final ws = _FakeWs({
        'disk.temperature_agg': {
          'sda': {'min': 29, 'max': 38, 'avg': 33.4},
          'sdb': {'min': null, 'max': null, 'avg': null},
        },
      });

      final ranges = await TrueNasDiskApi(
        ws,
      ).getTemperatureRange(['sda', 'sdb']);

      expect(ws.calls.single.$1, 'disk.temperature_agg');
      expect(ws.calls.single.$2, [
        ['sda', 'sdb'],
        truenasTemperatureDays,
      ]);
      expect(truenasTemperatureDays, 7);
      expect(ranges['sda']!.min, 29);
      expect(ranges['sda']!.max, 38);
      expect(ranges['sda']!.avg, 33.4);
      expect(ranges['sdb']!.min, isNull);
    });
  });

  group('scrub actions (pool.scrub.scrub, both releases)', () {
    test('pause, stop and resume send the middleware’s actions', () async {
      final ws = _FakeWs({});
      final storage = TrueNasStorageApi(ws);

      await storage.pauseScrub('tank');
      await storage.stopScrub('tank');
      await storage.resumeScrub('tank');
      await storage.startScrub('tank');

      expect(ws.calls.map((c) => c.$1).toSet(), {'pool.scrub.scrub'});
      expect(ws.calls.map((c) => c.$2), [
        ['tank', 'PAUSE'],
        ['tank', 'STOP'],
        ['tank', 'START'],
        ['tank', 'START'],
      ]);
    });
  });
}
