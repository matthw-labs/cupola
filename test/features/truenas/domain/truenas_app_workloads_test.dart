import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/models/app.dart';

/// The fixtures carry the shapes of `app.query` on 25.04 and on 25.10
/// (`active_workloads` differs by `used_host_ips`, which we do not read).
List<Map<String, dynamic>> _fixture(String name) =>
    (jsonDecode(File('test/fixtures/truenas/$name').readAsStringSync())
            as List<dynamic>)
        .cast<Map<String, dynamic>>();

void main() {
  group('workloads on 25.04', () {
    final app = TrueNasApp.fromJson(
      _fixture('app_query_with_workloads_25_04.json').single,
    );

    test('containers carry service, image and raw state', () {
      expect(app.containers, hasLength(1));
      final container = app.containers.single;
      expect(container.serviceName, 'jellyfin');
      expect(container.image, 'jellyfin/jellyfin:10.10.6');
      expect(container.state, 'running');
    });

    test('ports come one per host port, without the unbound ones', () {
      // The IPv4 and IPv6 bindings of 30013 read once. The UDP port has no
      // host binding, so it has no row.
      expect(app.ports, hasLength(1));
      final port = app.ports.single;
      expect(port.hostPort, 30013);
      expect(port.containerPort, 8096);
      expect(port.protocol, 'TCP');
    });

    test('folders read the bind mounts, read only and TrueNAS-kept', () {
      expect(app.folders, hasLength(2));
      final media = app.folders.first;
      expect(media.source, '/mnt/data/media');
      expect(media.destination, '/media');
      expect(media.readOnly, isTrue);
      expect(media.keptByTrueNas, isFalse);

      final config = app.folders.last;
      expect(config.destination, '/config');
      expect(config.readOnly, isFalse);
      expect(config.keptByTrueNas, isTrue);
    });

    test('notes and the update fields', () {
      expect(app.notes, startsWith('Hardware transcoding'));
      expect(app.upgradeAvailable, isFalse);
      expect(app.latestVersion, isNull);
      expect(app.humanVersion, '10.10.6');
    });
  });

  group('workloads on 25.10', () {
    final app = TrueNasApp.fromJson(
      _fixture('app_query_with_workloads_25_10.json').single,
    );

    test('two containers, the crashed one keeps its raw state', () {
      expect(app.containers.map((c) => c.serviceName), ['radarr', 'vpn']);
      expect(app.containers.last.state, 'crashed');
    });

    test('an update carries its target version', () {
      expect(app.upgradeAvailable, isTrue);
      expect(app.latestVersion, '6.1.0');
      expect(app.notes, isNull);
    });

    test('used_host_ips is ignored and the port reads', () {
      expect(app.ports.single.hostPort, 7878);
    });
  });

  group('a custom app (installed from a compose file)', () {
    final app = TrueNasApp.fromJson(
      _fixture('app_query_custom_app.json').single,
    );

    test('its title is the name the owner chose, not Custom App', () {
      expect(app.title, 'pihole-stack');
      expect(app.name, 'pihole-stack');
      expect(app.isCustom, isTrue);
    });

    test('its containers still read from the workloads', () {
      expect(app.containers.single.serviceName, 'pihole');
    });
  });

  group('a catalog app keeps its metadata title', () {
    final app = TrueNasApp.fromJson(
      _fixture('app_query_with_workloads_25_04.json').single,
    );

    test('Jellyfin reads its catalog title and is not custom', () {
      expect(app.title, 'Jellyfin');
      expect(app.isCustom, isFalse);
    });
  });

  group('folders name the containers that mount them', () {
    const data = '/mnt/data/AppsData/VaultWarden/PostgresData';
    Map<String, dynamic> container(
      String service,
      String image,
      List<Map<String, String>>? mounts,
    ) => {
      'service_name': service,
      'image': image,
      'state': 'running',
      'volume_mounts': ?mounts,
    };
    Map<String, String> mount(String source, String destination) => {
      'source': source,
      'destination': destination,
      'mode': 'rw',
      'type': 'bind',
    };
    TrueNasApp appWith(List<Map<String, dynamic>> containers) =>
        TrueNasApp.fromJson({
          'name': 'vaultwarden',
          'state': 'RUNNING',
          'active_workloads': {
            'container_details': containers,
            'volumes': [
              for (final row in containers)
                for (final m in (row['volume_mounts'] as List? ?? const [])) m,
            ],
          },
        });

    test('two containers, one source at two destinations: each folder '
        'names its own container', () {
      final app = appWith([
        container('postgres', 'postgres:17', [
          mount(data, '/var/lib/postgresql'),
        ]),
        container('permissions', 'busybox', [
          mount(data, '/mnt/permission/postgres_postgres_data'),
        ]),
      ]);
      expect(app.folders, hasLength(2));
      expect(app.folders[0].containers, ['postgres']);
      expect(app.folders[0].containersLabel, 'postgres');
      expect(app.folders[1].containers, ['permissions']);
      expect(app.folders[1].containersLabel, 'permissions');
    });

    test('one source and destination in two containers names both, '
        'joined with and', () {
      final app = appWith([
        container('app', 'app:1', [mount(data, '/data')]),
        container('sidecar', 'sidecar:1', [mount(data, '/data')]),
      ]);
      expect(app.folders, hasLength(1));
      expect(app.folders.single.containers, ['app', 'sidecar']);
      expect(app.folders.single.containersLabel, 'app and sidecar');
    });

    test('three containers on one folder join with a comma and and', () {
      final app = appWith([
        container('a', 'a:1', [mount(data, '/data')]),
        container('b', 'b:1', [mount(data, '/data')]),
        container('c', 'c:1', [mount(data, '/data')]),
      ]);
      expect(app.folders.single.containersLabel, 'a, b and c');
    });

    test('a single-container app still names its one owner in the model', () {
      final app = appWith([
        container('web', 'nginx:1', [mount('/mnt/data/web', '/usr/share')]),
      ]);
      expect(app.containers.single.mounts, hasLength(1));
      expect(app.folders.single.containers, ['web']);
    });

    test('an older payload without volume_mounts names no container', () {
      final app = TrueNasApp.fromJson({
        'name': 'old',
        'state': 'RUNNING',
        'active_workloads': {
          'container_details': [
            {
              'service_name': 'postgres',
              'image': 'postgres:17',
              'state': 'running',
            },
            {
              'service_name': 'permissions',
              'image': 'busybox',
              'state': 'exited',
            },
          ],
          'volumes': [mount(data, '/var/lib/postgresql')],
        },
      });
      expect(app.containers.first.mounts, isNull);
      expect(app.folders.single.containers, isEmpty);
      expect(app.folders.single.containersLabel, isNull);
    });

    test('one row without mounts means no folder names an owner', () {
      final app = appWith([
        container('postgres', 'postgres:17', [
          mount(data, '/var/lib/postgresql'),
        ]),
        container('permissions', 'busybox', null),
      ]);
      expect(app.folders.single.containers, isEmpty);
      expect(app.folders.single.containersLabel, isNull);
    });
  });

  group('defensive parsing', () {
    test('a missing active_workloads yields no sections, never a crash', () {
      final app = TrueNasApp.fromJson({
        'name': 'bare',
        'state': 'STOPPED',
        'metadata': {'title': 'Bare'},
      });
      expect(app.containers, isEmpty);
      expect(app.ports, isEmpty);
      expect(app.folders, isEmpty);
      expect(app.notes, isNull);
      expect(app.isStopped, isTrue);
    });

    test('malformed rows are skipped, the good ones kept', () {
      final app = TrueNasApp.fromJson({
        'name': 'mixed',
        'state': 'RUNNING',
        'active_workloads': {
          'container_details': [
            'not a map',
            {'state': 'running'},
            {'service_name': 'web', 'image': 'nginx:1', 'state': 'running'},
          ],
          'used_ports': [
            {'protocol': 'tcp', 'host_ports': []},
            {
              'container_port': 80,
              'protocol': 'tcp',
              'host_ports': [
                {'host_ip': '0.0.0.0'},
                {'host_port': '8080'},
              ],
            },
          ],
          'volumes': [
            {'source': '/mnt/data'},
            {'destination': '/x'},
            {'source': '/mnt/data', 'destination': '/data', 'mode': 'RO'},
          ],
        },
      });
      expect(app.containers.map((c) => c.serviceName), ['web']);
      expect(app.ports.single.hostPort, 8080);
      expect(app.ports.single.protocol, 'TCP');
      expect(app.folders.single.readOnly, isTrue);
    });

    test('a container with only an image is titled by that image', () {
      final app = TrueNasApp.fromJson({
        'name': 'img',
        'state': 'RUNNING',
        'active_workloads': {
          'container_details': [
            {'image': 'redis:7', 'state': 'running'},
          ],
        },
      });
      expect(app.containers.single.serviceName, 'redis:7');
    });

    test('blank notes read as no notes', () {
      final app = TrueNasApp.fromJson({
        'name': 'blank',
        'state': 'RUNNING',
        'notes': '   \n ',
      });
      expect(app.notes, isNull);
    });
  });

  group('upgrade summary', () {
    test('reads the human version and the changelog', () {
      // `app.upgrade_summary` answers one object, not a list.
      final summary = TrueNasUpgradeSummary.fromJson(
        jsonDecode(
              File(
                'test/fixtures/truenas/app_upgrade_summary.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>,
      );
      expect(summary.upgradeHumanVersion, '6.1.0');
      expect(summary.changelog, contains('release year'));
    });

    test('a missing changelog is null, not an empty string', () {
      final summary = TrueNasUpgradeSummary.fromJson({
        'upgrade_version': '6.1.0',
        'changelog': null,
      });
      expect(summary.upgradeVersion, '6.1.0');
      expect(summary.changelog, isNull);
    });
  });
}
