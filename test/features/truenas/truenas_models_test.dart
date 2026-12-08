import 'package:flutter_test/flutter_test.dart';
import 'package:cupola/features/truenas/domain/models/truenas_models.dart';

void main() {
  test('TrueNasPool parses capacity and topology', () {
    final pool = TrueNasPool.fromJson({
      'id': 1,
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'size': 1000,
      'allocated': 250,
      'free': 750,
      'topology': {
        'data': [
          {
            'type': 'RAIDZ1',
            'status': 'ONLINE',
            'children': [
              {'disk': 'sda', 'status': 'ONLINE'},
              {'disk': 'sdb', 'status': 'ONLINE'},
            ],
          },
        ],
        'cache': [],
      },
    });

    expect(pool.name, 'tank');
    expect(pool.healthy, isTrue);
    expect(pool.usedFraction, closeTo(0.25, 1e-9));
    expect(pool.hasTopology, isTrue);
    expect(pool.topology['data']!.first.members, hasLength(2));
    expect(pool.topology['data']!.first.members.first.name, 'sda');
  });

  test('TrueNasPool derives capacity from the root dataset as used + free', () {
    // `root_dataset.available` is ZFS FREE space, not the pool size. Reading it
    // as the total made usedFraction compute used/free, which the clamp pinned
    // to a flat 100% for any pool at or past half full.
    final pool = TrueNasPool.fromJson({
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'root_dataset': {
        'used': {'parsed': 600},
        'available': {'parsed': 400},
      },
    });

    expect(pool.sizeBytes, 1000);
    expect(pool.allocatedBytes, 600);
    expect(pool.freeBytes, 400);
    expect(pool.usedFraction, closeTo(0.6, 1e-9));
  });

  test('TrueNasPool prefers top-level capacity over the root dataset', () {
    final pool = TrueNasPool.fromJson({
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'size': 2000,
      'allocated': 500,
      'free': 1500,
      'root_dataset': {
        'used': {'parsed': 1},
        'available': {'parsed': 2},
      },
    });

    expect(pool.sizeBytes, 2000);
    expect(pool.allocatedBytes, 500);
    expect(pool.freeBytes, 1500);
    expect(pool.usedFraction, closeTo(0.25, 1e-9));
  });

  test('TrueNasDataset reads parsed property values and short name', () {
    final dataset = TrueNasDataset.fromJson({
      'id': 'tank/media',
      'name': 'tank/media',
      'pool': 'tank',
      'type': 'FILESYSTEM',
      'used': {'parsed': 2048},
      'available': {'parsed': 4096},
      'compression': {'value': 'LZ4'},
      'children': [
        {
          'id': 'tank/media/movies',
          'name': 'tank/media/movies',
          'pool': 'tank',
        },
      ],
    });

    expect(dataset.shortName, 'media');
    expect(dataset.usedBytes, 2048);
    expect(dataset.compression, 'LZ4');
    expect(dataset.children, hasLength(1));
    expect(dataset.children.first.shortName, 'movies');
  });

  test('TrueNasVirtInstance distinguishes VM from container', () {
    final vm = TrueNasVirtInstance.fromJson({
      'id': 'web',
      'name': 'web',
      'type': 'VM',
      'status': 'RUNNING',
      'cpu': 2,
      'memory': 2147483648,
      'image': {'os': 'Ubuntu', 'release': '24.04'},
    });
    expect(vm.isVm, isTrue);
    expect(vm.isRunning, isTrue);
    expect(vm.image, 'Ubuntu 24.04');
  });

  test('TrueNasApp reads metadata and upgrade flag', () {
    final app = TrueNasApp.fromJson({
      'name': 'plex',
      'state': 'RUNNING',
      'human_version': '1.40.0',
      'upgrade_available': true,
      'metadata': {
        'title': 'Plex',
        'icon': 'https://x/icon.png',
        'train': 'stable',
      },
      'portals': {'Web UI': 'https://host:32400'},
    });
    expect(app.title, 'Plex');
    expect(app.isRunning, isTrue);
    expect(app.upgradeAvailable, isTrue);
    expect(app.portals['Web UI'], 'https://host:32400');
  });

  test('TrueNasApp reads the catalog version apart from the human one', () {
    final app = TrueNasApp.fromJson({
      'name': 'vaultwarden',
      'state': 'RUNNING',
      'human_version': '1.37.5_1.6.58',
      'version': '1.6.58',
    });
    expect(app.humanVersion, '1.37.5_1.6.58');
    expect(app.version, '1.6.58');
  });

  group('a folder source under Docker\'s volumes', () {
    TrueNasAppFolder folderOf(String source) => TrueNasApp.fromJson({
      'name': 'x',
      'state': 'RUNNING',
      'active_workloads': {
        'volumes': [
          {'source': source, 'destination': '/d'},
        ],
      },
    }).folders.single;

    test('an anonymous volume is kept by Docker and is anonymous', () {
      final folder = folderOf(
        '/mnt/.ix-apps/docker/volumes/'
        'f5615c76b9d722d8018c31aff93f20f2b5e29086a15d0a8f96a163b04d910706'
        '/_data',
      );
      expect(folder.keptByDocker, isTrue);
      expect(folder.isAnonymousVolume, isTrue);
      expect(folder.keptByTrueNas, isFalse);
    });

    test('a named volume keeps its name and is not anonymous', () {
      final folder = folderOf('/mnt/.ix-apps/docker/volumes/pgdata/_data');
      expect(folder.dockerVolume, 'pgdata');
      expect(folder.isAnonymousVolume, isFalse);
    });

    test('a look-alike path is not a Docker volume', () {
      final folder = folderOf('/mnt/data/docker/volumes/x/_data');
      expect(folder.keptByDocker, isFalse);
      expect(folder.dockerVolume, isNull);
    });
  });

  group('appVersionOf', () {
    test('strips the package suffix from a human version', () {
      expect(appVersionOf('1.37.5_1.6.58', '1.6.58'), '1.37.5');
    });

    test('a version with no underscore is the app version as given', () {
      expect(appVersionOf('6.0.4', '2.4.1'), '6.0.4');
      expect(appVersionOf('6.0.4', null), '6.0.4');
    });

    test('a custom app, whose human version is its own, is kept whole', () {
      expect(appVersionOf('2025.11.1', '1.0.0'), '2025.11.1');
    });

    test('an app version with an underscore of its own keeps it', () {
      expect(appVersionOf('2.0_rc1_1.6.58', '1.6.58'), '2.0_rc1');
    });

    test(
      'a human version that only equals the package is not stripped to empty',
      () {
        expect(appVersionOf('_1.6.58', '1.6.58'), '_1.6.58');
      },
    );

    test('no human version is null, and a blank one too', () {
      expect(appVersionOf(null, '1.6.58'), isNull);
      expect(appVersionOf('  ', '1.6.58'), isNull);
    });

    test('a package that does not match the suffix changes nothing', () {
      expect(appVersionOf('1.37.5_1.6.58', '1.6.59'), '1.37.5_1.6.58');
    });
  });

  test('TrueNasUpgradeSummary reads the next app and package versions', () {
    final summary = TrueNasUpgradeSummary.fromJson({
      'upgrade_human_version': '1.37.5_1.6.59',
      'upgrade_version': '1.6.59',
    });
    expect(summary.upgradeVersion, '1.6.59');
    expect(summary.upgradeAppVersion, '1.37.5');
  });

  test('TrueNasUpgradeSummary falls back to the latest_ fields', () {
    final summary = TrueNasUpgradeSummary.fromJson({
      'latest_human_version': '1.37.5_1.6.59',
      'latest_version': '1.6.59',
    });
    expect(summary.upgradeHumanVersion, '1.37.5_1.6.59');
    expect(summary.upgradeVersion, '1.6.59');
    expect(summary.upgradeAppVersion, '1.37.5');
  });

  test('a custom app is titled by its name, whatever the catalog says', () {
    final app = TrueNasApp.fromJson({
      'name': 'my-stack',
      'state': 'STOPPED',
      'custom_app': true,
      'metadata': {'title': 'Custom App'},
    });
    expect(app.title, 'my-stack');
    expect(app.isCustom, isTrue);
  });

  test('a catalog app keeps its metadata title when custom_app is false', () {
    final app = TrueNasApp.fromJson({
      'name': 'plex',
      'state': 'RUNNING',
      'custom_app': false,
      'metadata': {'title': 'Plex'},
    });
    expect(app.title, 'Plex');
    expect(app.isCustom, isFalse);
  });

  test('TrueNasApp without a catalog version reads it as null', () {
    final app = TrueNasApp.fromJson({
      'name': 'plex',
      'state': 'RUNNING',
      'human_version': '1.40.0',
      'version': '  ',
    });
    expect(app.version, isNull);
  });

  test('TrueNasSnapshot decodes the {\$date: ms} creation shape', () {
    final snapshot = TrueNasSnapshot.fromJson({
      'id': 'tank/media@auto-2026-08-06',
      'snapshot_name': 'auto-2026-08-06',
      'dataset': 'tank/media',
      'properties': {
        'used': {'parsed': 4096},
        'creation': {
          'parsed': {'\$date': 1770000000000},
          'rawvalue': '1770000000',
        },
      },
    });

    expect(snapshot.usedBytes, 4096);
    expect(snapshot.createdMs, 1770000000000);
  });

  test('TrueNasSnapshot reads a bare creation value as epoch seconds', () {
    final snapshot = TrueNasSnapshot.fromJson({
      'id': 'tank/media@manual',
      'dataset': 'tank/media',
      'properties': {
        'creation': {'parsed': 1770000000},
      },
    });

    expect(snapshot.createdMs, 1770000000 * 1000);
  });

  test('TrueNasProtectionTask normalizes per kind', () {
    final snap = TrueNasProtectionTask.fromJson(TrueNasTaskKind.snapshot, {
      'id': 3,
      'dataset': 'tank/media',
      'naming_schema': 'auto-%Y%m%d',
      'recursive': true,
      'enabled': true,
    });
    expect(snap.title, 'tank/media');
    expect(snap.enabled, isTrue);
    expect(snap.subtitle, contains('recursive'));
    expect(snap.poolName, isNull);
  });

  test('TrueNasProtectionTask keeps the pool name of a scrub task', () {
    // `pool.scrub.run` is keyed by pool name, so dropping it (the previous
    // behaviour) left "Run now" with nothing to send.
    final scrub = TrueNasProtectionTask.fromJson(TrueNasTaskKind.scrub, {
      'id': 1,
      'pool_name': 'tank',
      'threshold': 35,
      'enabled': true,
    });
    expect(scrub.title, 'tank');
    expect(scrub.poolName, 'tank');
  });

  test('TrueNasTaskKind maps cloud sync onto cloudsync.sync', () {
    // `cloudsync.run` does not exist on the middleware; every "Run now"
    // against it failed server-side.
    expect(TrueNasTaskKind.cloudSync.runMethod, 'cloudsync.sync');
    expect(TrueNasTaskKind.scrub.runMethod, 'pool.scrub.scrub');
    expect(TrueNasTaskKind.snapshot.runMethod, 'pool.snapshottask.run');
    expect(TrueNasTaskKind.replication.runMethod, 'replication.run');
    expect(TrueNasTaskKind.rsync.runMethod, 'rsynctask.run');
  });

  test('TrueNasServiceItem derives running from state', () {
    final svc = TrueNasServiceItem.fromJson({
      'id': 5,
      'service': 'cifs',
      'state': 'RUNNING',
      'enable': true,
    });
    expect(svc.running, isTrue);
    expect(svc.enabled, isTrue);
    expect(svc.name, 'cifs');
  });

  group('a pool\'s state, as the app says it', () {
    TrueNasPool pool(String status, {bool healthy = true}) =>
        TrueNasPool.fromJson({
          'name': 'tank',
          'status': status,
          'healthy': healthy,
        });

    test('ONLINE with nothing counted is Healthy, never Online', () {
      final tank = pool('ONLINE');
      expect(tank.sound, isTrue);
      expect(tank.stateWord, 'Healthy');
    });

    test('ONLINE with errors counted has errors, and is not sound', () {
      final tank = pool('ONLINE', healthy: false);
      expect(tank.sound, isFalse);
      expect(tank.stateWord, 'Has errors');
    });

    test('every other ZFS state is a sentence-case word, and a fault', () {
      for (final (status, word) in [
        ('DEGRADED', 'Degraded'),
        ('FAULTED', 'Faulted'),
        ('OFFLINE', 'Not in service'),
        ('UNAVAIL', 'Unavailable'),
        ('REMOVED', 'Removed'),
        ('SUSPENDED', 'Suspended'),
        ('UNKNOWN', 'State unknown'),
        ('RESILVERING', 'Resilvering'),
      ]) {
        final tank = pool(status, healthy: false);
        expect(tank.stateWord, word, reason: status);
        expect(tank.sound, isFalse, reason: status);
      }
    });

    test('a disk or a vdev ONLINE reads Healthy too', () {
      expect(zfsStateWord('ONLINE'), 'Healthy');
      expect(zfsStateWord('online'), 'Healthy');
    });
  });

  group('a scan percentage, as the page may print it', () {
    TrueNasPool poolWith(double percentage) => TrueNasPool.fromJson({
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'scan': {
        'function': 'SCRUB',
        'state': 'FINISHED',
        'percentage': percentage,
      },
    });

    test('a finished scan above 100 is read as 100, never more', () {
      expect(poolWith(101).scanPercentage, 100);
      expect(poolWith(100.4).scanPercentage, 100);
    });

    test('a percentage inside 0 to 100 is kept, and below 0 is 0', () {
      expect(poolWith(42).scanPercentage, 42);
      expect(poolWith(-1).scanPercentage, 0);
    });

    test('no percentage stays no percentage', () {
      expect(
        TrueNasPool.fromJson({
          'name': 'tank',
          'status': 'ONLINE',
        }).scanPercentage,
        isNull,
      );
    });
  });
}
