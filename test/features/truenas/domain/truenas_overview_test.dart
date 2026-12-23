import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/home/domain/storage.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/domain/truenas_overview.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

TrueNasApp _app(String name, {String state = 'RUNNING', bool update = false}) =>
    TrueNasApp(name: name, title: name, state: state, upgradeAvailable: update);

TrueNasVirtInstance _instance(
  String name, {
  required bool running,
  String type = 'VM',
}) => TrueNasVirtInstance(
  id: name,
  name: name,
  type: type,
  status: running ? 'RUNNING' : 'STOPPED',
);

TrueNasServiceItem _service(String name, {required bool running}) =>
    TrueNasServiceItem(
      id: 1,
      name: name,
      running: running,
      enabled: running,
      state: running ? 'RUNNING' : 'STOPPED',
    );

StoragePool _pool(String name, {required bool healthy}) => StoragePool(
  service: ServiceKey.truenas,
  instanceId: 'nas',
  name: name,
  healthy: healthy,
  state: healthy ? 'ONLINE' : 'DEGRADED',
);

TrueNasAlert _alert(
  String id, {
  String level = 'INFO',
  bool dismissed = false,
  int? at,
  String message = 'A notice.',
}) => TrueNasAlert(
  id: id,
  level: level,
  message: message,
  dismissed: dismissed,
  datetimeMs: at,
);

void main() {
  group('serviceNameWord', () {
    test('spells TrueNAS service ids in the web UI words', () {
      expect(serviceNameWord('cifs'), 'SMB');
      expect(serviceNameWord('nfs'), 'NFS');
      expect(serviceNameWord('ssh'), 'SSH');
      expect(serviceNameWord('ftp'), 'FTP');
      expect(serviceNameWord('iscsitarget'), 'iSCSI');
      expect(serviceNameWord('snmp'), 'SNMP');
      expect(serviceNameWord('ups'), 'UPS');
      expect(serviceNameWord('smartd'), 'S.M.A.R.T.');
      expect(serviceNameWord('nvmet'), 'NVMe-oF');
      expect(serviceNameWord('webshare'), 'WebShare');
    });

    test('sentence-cases an id it does not know, never the raw id', () {
      expect(serviceNameWord('wireguard'), 'Wireguard');
    });
  });

  group('trueNasPoolsHeadline', () {
    test('says how many pools are healthy, or that there are none', () {
      expect(
        trueNasPoolsHeadline([
          _pool('a', healthy: true),
          _pool('b', healthy: true),
          _pool('c', healthy: true),
        ]),
        '3 healthy',
      );
      expect(
        trueNasPoolsHeadline([
          _pool('a', healthy: true),
          _pool('b', healthy: false),
          _pool('c', healthy: true),
        ]),
        '2 of 3 healthy',
      );
      expect(trueNasPoolsHeadline(const []), 'No pools');
    });
  });

  group('trueNasNotices', () {
    final now = DateTime(2026, 12, 4, 12);

    test('lists updates first, blue, leading to the Apps tab', () {
      final notices = trueNasNotices(const [], [
        _app('plex', update: true),
        _app('nextcloud', update: true),
        _app('x'),
      ], now: now);
      expect(notices, hasLength(1));
      expect(notices.single.title, 'Updates for 2 apps');
      expect(notices.single.detail, 'plex, nextcloud');
      expect(notices.single.tone, StatusTone.info);
      expect(notices.single.door, const AttentionDoor.tab(ServiceTab.apps));
    });

    test('says one update in the singular', () {
      final notices = trueNasNotices(const [], [
        _app('plex', update: true),
      ], now: now);
      expect(notices.single.title, 'Update for 1 app');
    });

    test('lists news alerts newest first, neutral, with no door', () {
      final older = now.subtract(const Duration(hours: 5));
      final newer = now.subtract(const Duration(minutes: 3));
      final notices = trueNasNotices(
        [
          _alert(
            'old',
            at: older.millisecondsSinceEpoch,
            message: 'Older news. More.',
          ),
          _alert(
            'new',
            at: newer.millisecondsSinceEpoch,
            message: 'Newer news. More.',
          ),
          _alert('dismissed', dismissed: true, message: 'Gone. More.'),
          _alert('fault', level: 'WARNING', message: 'Fault. More.'),
        ],
        const [],
        now: now,
      );
      expect(notices.map((n) => n.title), ['Newer news', 'Older news']);
      expect(notices.every((n) => n.tone == StatusTone.neutral), isTrue);
      expect(notices.every((n) => n.door == null), isTrue);
    });
  });

  group('trueNasAppsLine', () {
    test('counts running apps and names a crash first', () {
      final line = trueNasAppsLine([
        _app('a'),
        _app('b'),
        _app('c', state: 'CRASHED'),
        _app('d', update: true),
      ]);
      expect(line.title, '3 of 4 apps');
      expect(line.detail, '1 stopped unexpectedly');
      expect(line.detailTone, StatusTone.warning);
    });

    test('then the updates, and up to date when neither', () {
      expect(
        trueNasAppsLine([
          _app('a'),
          _app('b', update: true),
          _app('c', update: true),
        ]).detail,
        '2 have an update',
      );
      expect(
        trueNasAppsLine([_app('a', update: true)]).detail,
        '1 has an update',
      );
      final upToDate = trueNasAppsLine([_app('a'), _app('b')]);
      expect(upToDate.detail, 'All up to date');
      expect(upToDate.detailTone, isNull);
    });

    test('says singular for one app', () {
      expect(trueNasAppsLine([_app('a')]).title, '1 of 1 app');
    });
  });

  group('trueNasInstancesLine', () {
    test('draws no line for a kind with no instances', () {
      expect(
        trueNasInstancesLine(const TrueNasVirtListing([]), vms: true),
        isNull,
      );
    });

    test('names the one instance that is off', () {
      final line = trueNasInstancesLine(
        TrueNasVirtListing([
          _instance('win11', running: false),
          _instance('linux', running: true),
        ]),
        vms: true,
      );
      expect(line!.title, '1 of 2 virtual machines');
      expect(line.detail, 'win11 is off');
    });

    test('counts several off, and says all running', () {
      final off = trueNasInstancesLine(
        TrueNasVirtListing([
          _instance('a', running: false),
          _instance('b', running: false),
          _instance('c', running: true),
        ]),
        vms: true,
      );
      expect(off!.detail, '2 are off');
      final all = trueNasInstancesLine(
        TrueNasVirtListing([_instance('d', running: true, type: 'CONTAINER')]),
        vms: false,
      );
      expect(all!.title, '1 of 1 container');
      expect(all.detail, 'All running');
    });

    test('one subsystem unread makes the count a floor, and says so', () {
      final line = trueNasInstancesLine(
        TrueNasVirtListing(
          [_instance('linux', running: true)],
          sources: const {TrueNasVirtSource.vm, TrueNasVirtSource.incus},
          missed: const {TrueNasVirtSource.vm: 'no'},
        ),
        vms: true,
      );
      expect(line!.title, '1+ virtual machines running');
      expect(line.detail, 'Some could not be read');
      expect(line.detailTone, StatusTone.warning);
    });

    test('nothing read from one subsystem still draws the line', () {
      final line = trueNasInstancesLine(
        const TrueNasVirtListing([], missed: {TrueNasVirtSource.vm: 'no'}),
        vms: true,
      );
      expect(line!.title, '0+ virtual machines running');
    });

    test('a classic VM of unknown state is not said to be off', () {
      final line = trueNasInstancesLine(
        const TrueNasVirtListing([
          TrueNasVirtInstance(
            id: 'vm.1',
            name: 'HAOS',
            type: 'VM',
            status: 'UNKNOWN',
          ),
        ]),
        vms: true,
      );
      expect(line!.title, '0 of 1 virtual machine');
      expect(line.detail, '1 has no known state');
    });
  });

  group('trueNasServicesLine', () {
    test('names the running services, up to three then the others counted', () {
      final line = trueNasServicesLine([
        _service('cifs', running: true),
        _service('nfs', running: true),
        _service('ssh', running: true),
        _service('ftp', running: true),
        _service('snmp', running: false),
      ]);
      expect(line.title, 'SMB, NFS, SSH and 1 other');
      expect(line.detail, '4 on${dotSeparator}1 off');
    });

    test('says none running when none is', () {
      final line = trueNasServicesLine([_service('ssh', running: false)]);
      expect(line.title, 'No services running');
      expect(line.detail, '0 on${dotSeparator}1 off');
    });
  });

  group('trueNasMachineRows', () {
    test('rounds the fractions and draws the uptime', () {
      expect(
        trueNasMachineRows(
          cpuFraction: 0.24,
          memoryFraction: 0.43,
          uptime: '3 days',
        ),
        [
          (value: '24%', label: 'CPU'),
          (value: '43%', label: 'Memory'),
          (value: '3 days', label: 'Uptime'),
        ],
      );
    });

    test('draws no row for a figure TrueNAS did not give', () {
      expect(trueNasMachineRows(), isEmpty);
      expect(trueNasMachineRows(memoryFraction: 0.5), [
        (value: '50%', label: 'Memory'),
      ]);
    });
  });
}
