import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';

/// Decision 15 on one row: a container stopped on purpose is neutral, an
/// unexpected exit and an unhealthy one are amber, and red never appears.
/// Unraid answered, so nothing here is an unreachable host.
///
/// Every expectation below is on the *rule*: the condition the status line
/// resolves to and the tone that condition carries, never on a colour value.
UnraidDockerContainer _container({
  required String status,
  String state = 'exited',
  String name = 'plex',
}) {
  return UnraidDockerContainer.fromJson({
    'id': 'abc',
    'names': ['/$name'],
    'state': state,
    'status': status,
    'autoStart': true,
  });
}

void main() {
  group('UnraidDockerContainer: the state enum when there is no status', () {
    test('PAUSED with an empty status is paused', () {
      final container = _container(status: '', state: 'PAUSED');
      expect(container.condition, UnraidContainerCondition.paused);
      expect(container.running, isFalse);
    });

    test('RUNNING with an empty status is running', () {
      final container = _container(status: '', state: 'RUNNING');
      expect(container.condition, UnraidContainerCondition.running);
    });

    test('EXITED with an empty status is not guessed at', () {
      final container = _container(status: '', state: 'EXITED');
      expect(container.condition, UnraidContainerCondition.unknown);
    });
  });

  group('UnraidDockerContainer: the status line is read, not skimmed', () {
    test('a clean exit is a deliberate stop, and neutral', () {
      final container = _container(status: 'Exited (0) 2 days ago');

      expect(container.condition, UnraidContainerCondition.stopped);
      expect(container.tone, StatusTone.neutral);
      expect(container.exitCode, 0);
      expect(
        container.summary,
        'stopped on purpose\u00A0· exit 0\u00A0· 2 days ago',
      );
    });

    test('a non-zero exit is a fault, and amber', () {
      // 137 is the OOM kill, the case the design names by number.
      final container = _container(status: 'Exited (137) 3 hours ago');

      expect(container.condition, UnraidContainerCondition.exitedUnexpectedly);
      expect(container.tone, StatusTone.warning);
      expect(container.exitCode, 137);
      expect(container.summary, contains('exit 137'));
    });

    test('a failing healthcheck is amber while the container is still up', () {
      final container = _container(
        status: 'Up 20 minutes (unhealthy)',
        state: 'running',
      );

      expect(container.condition, UnraidContainerCondition.unhealthy);
      expect(container.tone, StatusTone.warning);
      expect(container.running, isFalse, reason: 'up, but not healthy');
    });

    test('a passing healthcheck reads exactly like no healthcheck', () {
      final healthy = _container(
        status: 'Up 2 hours (healthy)',
        state: 'running',
      );
      final plain = _container(status: 'Up 3 days', state: 'running');

      expect(healthy.condition, UnraidContainerCondition.running);
      expect(plain.condition, UnraidContainerCondition.running);
      expect(healthy.tone, StatusTone.success);
      expect(plain.summary, 'running\u00A0· 3 days');
    });

    test('a paused container is deliberate, so neutral', () {
      final container = _container(
        status: 'Up 5 days (Paused)',
        state: 'running',
      );

      expect(container.condition, UnraidContainerCondition.paused);
      expect(container.tone, StatusTone.neutral);
    });

    test('a restart loop is a fault: Docker only reports it after an exit', () {
      final container = _container(status: 'Restarting (1) 5 seconds ago');

      expect(container.condition, UnraidContainerCondition.restarting);
      expect(container.tone, StatusTone.warning);
      expect(container.exitCode, 1);
    });

    test(
      'an unreadable status keeps the server\'s own words and stays neutral',
      () {
        final container = _container(status: 'Removal In Progress');

        expect(container.condition, UnraidContainerCondition.unknown);
        expect(container.tone, StatusTone.neutral);
        expect(container.summary, 'Removal In Progress');
      },
    );

    test('an unparsed exit code is null, never 0', () {
      // "Exited" with no code says the container is down and nothing about how.
      // Reporting 0 there would claim a clean stop the payload never made.
      final container = _container(status: 'Exited');

      expect(container.exitCode, isNull);
      expect(container.condition, UnraidContainerCondition.unknown);
    });

    test('an empty status falls back to the two-member state enum', () {
      expect(
        _container(status: '', state: 'RUNNING').condition,
        UnraidContainerCondition.running,
      );
      expect(
        _container(status: '', state: 'EXITED').condition,
        UnraidContainerCondition.unknown,
      );
    });
  });

  group('UnraidVm: the libvirt states', () {
    UnraidVm vm(String state) => UnraidVm(id: 'vm:1', name: 'VM', state: state);

    test('IDLE is running but blocked, so it takes the running verbs', () {
      expect(vm('IDLE').isRunning, isTrue);
      expect(vm('RUNNING').isRunning, isTrue);
      expect(vm('SHUTOFF').isRunning, isFalse);
    });

    test('PMSUSPENDED is suspended, like paused, and not running', () {
      expect(vm('PMSUSPENDED').isSuspended, isTrue);
      expect(vm('PMSUSPENDED').isRunning, isFalse);
      expect(vm('PAUSED').isPaused, isTrue);
    });
  });

  group('unraidNotificationsTruncationNote', () {
    UnraidNotifications list({
      required int shown,
      int? unreadTotal,
      int? archivedTotal,
    }) => UnraidNotifications(
      unread: UnraidNotificationCounts(
        info: 0,
        warning: 0,
        alert: 0,
        total: unreadTotal,
      ),
      archived: UnraidNotificationCounts(
        info: 0,
        warning: 0,
        alert: 0,
        total: archivedTotal,
      ),
      items: [
        for (var i = 0; i < shown; i++)
          UnraidNotification(
            id: 'notification:$i',
            title: 'n$i',
            subject: '',
            description: '',
            importance: 'INFO',
            type: 'UNREAD',
          ),
      ],
    );

    test('a list that reached the limit states how many the server holds', () {
      expect(
        unraidNotificationsTruncationNote(
          list(shown: 100, unreadTotal: 250),
          archived: false,
        ),
        'Showing 100 of 250 unread notifications',
      );
      expect(
        unraidNotificationsTruncationNote(
          list(shown: 100, archivedTotal: 101),
          archived: true,
        ),
        'Showing 100 of 101 archived notifications',
      );
    });

    test('a whole list, or one with no total, states nothing', () {
      expect(
        unraidNotificationsTruncationNote(
          list(shown: 3, unreadTotal: 3),
          archived: false,
        ),
        isNull,
      );
      expect(
        unraidNotificationsTruncationNote(list(shown: 100), archived: false),
        isNull,
      );
      expect(
        unraidNotificationsTruncationNote(
          list(shown: 100, unreadTotal: 100),
          archived: false,
        ),
        isNull,
      );
    });
  });

  group('UnraidDisk', () {
    UnraidDisk disk(String status, {int? temp}) =>
        UnraidDisk.fromJson({'name': 'disk1', 'status': status, 'temp': temp});

    test('a slot with no temperature is spun down, not 0 °C', () {
      expect(disk('DISK_OK').spunDown, isTrue);
      expect(disk('DISK_OK').warm, isFalse);
      expect(disk('DISK_OK', temp: 34).spunDown, isFalse);
    });

    test('a healthy cool slot carries no tone at all', () {
      expect(disk('DISK_OK', temp: 34).tone, StatusTone.neutral);
    });

    test('Unraid\'s own 45 °C warning threshold is the amber line', () {
      expect(disk('DISK_OK', temp: 44).tone, StatusTone.neutral);
      expect(disk('DISK_OK', temp: 45).tone, StatusTone.warning);
    });

    test(
      'a slot the array is unhappy about is amber whatever its temperature',
      () {
        expect(disk('DISK_DSBL', temp: 30).tone, StatusTone.warning);
        expect(disk('DISK_INVALID').tone, StatusTone.warning);
      },
    );

    test('no status is not a verdict', () {
      expect(disk('', temp: 30).tone, StatusTone.neutral);
    });

    test('flagged and warm are two facts, and a slot can carry both', () {
      // The header counts them apart, so the model has to keep them apart: a
      // `DISK_DSBL` slot at 47 °C is the array running without a drive it
      // expected *while that drive cooks*, and a count that folded the two
      // together would report the more serious one nowhere.
      final both = disk('DISK_DSBL', temp: 47);
      expect(both.flagged, isTrue);
      expect(both.warm, isTrue);

      expect(disk('DISK_OK', temp: 47).flagged, isFalse);
      expect(disk('DISK_NEW', temp: 30).flagged, isFalse);
      expect(disk('', temp: 30).flagged, isFalse);
      // An empty slot holds no drive and expects none: not a fault. A drive
      // the array expected and lost still is.
      expect(disk('DISK_NP').flagged, isFalse);
      expect(disk('DISK_NP_MISSING').flagged, isTrue);
    });

    test('a size, a device and a count of errors are read, and absent is not '
        'zero', () {
      // `ArrayDisk.size` is kilobytes and `numErrors` a BigInt, which crosses
      // the wire as a number or as a string by server.
      final reported = UnraidDisk.fromJson(const {
        'name': 'disk2',
        'status': 'DISK_OK',
        'temp': 38,
        'size': '17179869184',
        'device': 'sdc',
        'numErrors': '3',
      });
      expect(reported.sizeKilobytes, 17179869184);
      expect(reported.device, 'sdc');
      expect(reported.numErrors, 3);
      expect(reported.hasErrors, isTrue);
      // A drive that logged unrecoverable errors is an amber fault on its row,
      // before the array gets round to disabling it.
      expect(reported.tone, StatusTone.warning);

      // A slot nobody counted has not reported no errors.
      final silent = UnraidDisk.fromJson(const {
        'name': 'disk1',
        'status': 'DISK_OK',
      });
      expect(silent.sizeKilobytes, isNull);
      expect(silent.device, '');
      expect(silent.numErrors, isNull);
      expect(silent.hasErrors, isFalse);
    });
  });

  group('UnraidInfo.fromJson', () {
    test('a release nobody stated is empty, never the word "Unraid"', () {
      // `distro` and `release` are both nullable in the committed SDL. Filling
      // the distro in here put a string the server never sent under a row
      // labelled `Release`, in the one slot the page reserves for what the
      // server said, and made the fold's em-dash branch unreachable from a
      // real payload.
      expect(UnraidInfo.fromJson(const {}).distro, '');
      expect(UnraidInfo.fromJson(const {}).version, '');
      expect(
        UnraidInfo.fromJson(const {
          'os': {'uptime': '2026-07-01T00:00:00Z'},
        }).distro,
        '',
      );
    });
  });

  group('UnraidArray.fromJson', () {
    test('an array that reported no capacity has no percentage', () {
      // `Used 0%` on the readout rail reads as an empty array, which is the one
      // conclusion a user acts on.
      expect(
        UnraidArray.fromJson(const {'state': 'STARTED'}).usedPercent,
        isNull,
      );
      expect(
        UnraidArray.fromJson(const {
          'state': 'STARTED',
          'capacity': {
            'kilobytes': {'used': '600', 'total': '1000'},
          },
        }).usedPercent,
        60,
      );
    });

    test('a slot list the server did not send is silence, not zero slots', () {
      // `disks: [ArrayDisk!]` is nullable, and this library is tolerant of a
      // field a release renamed. Collapsing both into `const []` let the header
      // above assert "0 disks" (an array with no drives) out of silence.
      final silent = UnraidArray.fromJson(const {'state': 'STARTED'});
      expect(silent.reportedDisks, isFalse);
      expect(silent.disks, isEmpty);

      // An array that answered with an empty list *is* a census of an array
      // with no drives in it, and stays one.
      final empty = UnraidArray.fromJson(const {
        'state': 'STARTED',
        'disks': <Object?>[],
      });
      expect(empty.reportedDisks, isTrue);
      expect(empty.disks, isEmpty);
    });

    test('the parity check is read, and its state is the booleans with the '
        'status as the fallback', () {
      final running = UnraidArray.fromJson(const {
        'state': 'STARTED',
        'parityCheckStatus': {
          'status': 'RUNNING',
          'progress': 42,
          'errors': 2,
          'speed': '146.5',
          'correcting': true,
        },
      }).parityCheck!;
      expect(running.running, isTrue);
      expect(running.paused, isFalse);
      expect(running.active, isTrue);
      expect(running.progress, 42);
      expect(running.errors, 2);
      expect(running.speed, '146.5');
      expect(running.correcting, isTrue);

      // A server that sent only the status still answers the question.
      final paused = UnraidArray.fromJson(const {
        'state': 'STARTED',
        'parityCheckStatus': {'status': 'PAUSED'},
      }).parityCheck!;
      expect(paused.paused, isTrue);
      expect(paused.progress, isNull);

      final never = UnraidArray.fromJson(const {
        'state': 'STARTED',
        'parityCheckStatus': {'status': 'NEVER_RUN'},
      }).parityCheck!;
      expect(never.neverRun, isTrue);
      expect(never.active, isFalse);
    });

    test('an array that answered without a check says so rather than '
        'inventing one', () {
      expect(
        UnraidArray.fromJson(const {'state': 'STARTED'}).parityCheck,
        isNull,
      );
    });
  });

  test('only the _ANY write actions count as a write', () {
    // The resolvers Cupola calls guard on UPDATE_ANY / DELETE_ANY; a key
    // holding only the _OWN forms cannot make them.
    final capabilities = UnraidCapabilities.fromJson({
      'roles': ['VIEWER'],
      'permissions': [
        {
          'resource': 'VMS',
          'actions': ['READ_ANY', 'UPDATE_OWN'],
        },
        {
          'resource': 'NOTIFICATIONS',
          'actions': ['DELETE_OWN'],
        },
      ],
    });
    expect(capabilities.canWrite(UnraidResource.vms), isFalse);
    expect(capabilities.canWrite(UnraidResource.notifications), isFalse);
    expect(capabilities.answered, isTrue);
  });

  test('a me object with no roles is no answer', () {
    expect(UnraidCapabilities.fromJson(const {}).answered, isFalse);
  });

  test('capabilities preserve per-resource write scope', () {
    final capabilities = UnraidCapabilities.fromJson({
      'roles': ['VIEWER'],
      'permissions': [
        {
          'resource': 'VMS',
          'actions': ['READ_ANY', 'UPDATE_ANY'],
        },
        {
          'resource': 'SHARE',
          'actions': ['READ_ANY'],
        },
      ],
    });

    expect(capabilities.canWrite(UnraidResource.vms), isTrue);
    expect(capabilities.canWrite(UnraidResource.share), isFalse);
    expect(capabilities.canWrite(UnraidResource.notifications), isFalse);
  });

  test('the array and Docker are resources too, at the floor', () {
    // The parity check and a container's start are guarded on ARRAY and DOCKER,
    // so a key holding them is a key that may write them, and one holding
    // neither must not draw their controls live.
    final capabilities = UnraidCapabilities.fromJson({
      'roles': ['VIEWER'],
      'permissions': [
        {
          'resource': 'ARRAY',
          'actions': ['READ_ANY', 'UPDATE_ANY'],
        },
        {
          'resource': 'DOCKER',
          'actions': ['READ_ANY'],
        },
      ],
    });
    expect(capabilities.canWrite(UnraidResource.array), isTrue);
    expect(capabilities.canWrite(UnraidResource.docker), isFalse);
  });

  test('incomplete share capacity stays unknown instead of becoming zero', () {
    final share = UnraidShare.fromJson({'id': 'share:1', 'name': 'media'});
    expect(share.usedKilobytes, isNull);
    expect(share.sizeKilobytes, isNull);
    expect(share.usedFraction, isNull);
  });

  test('a slot reads its id, its filesystem and its errors apart', () {
    final disk = UnraidDisk.fromJson({
      'id': 'disk:disk1',
      'name': 'disk1',
      'status': 'DISK_OK',
      'temp': 38,
      'size': '17179869184',
      'device': 'sdb',
      'numErrors': '3',
      'fsSize': '17179869184',
      'fsUsed': '8589934592',
      'fsFree': '8589934592',
    });
    expect(disk.id, 'disk:disk1');
    expect(disk.sizeKilobytes, 17179869184);
    expect(disk.numErrors, 3);
    expect(disk.hasErrors, isTrue);
    expect(disk.fsUsedFraction, 0.5);
  });

  test('a parity slot has no filesystem, and that is null, not zero', () {
    final parity = UnraidDisk.fromJson({
      'id': 'disk:parity',
      'name': 'parity',
      'status': 'DISK_OK',
      'temp': 34,
    });
    expect(parity.fsSizeKilobytes, isNull);
    expect(parity.fsUsedFraction, isNull);
  });

  test('a physical disk reads the SMART verdict and the serial', () {
    final disk = UnraidPhysicalDisk.fromJson({
      'id': 'disk:disk1',
      'device': '/dev/sdb',
      'type': 'HDD',
      'name': 'WDC WD40EFRX',
      'vendor': 'Western Digital',
      'size': 4000787030016.0,
      'serialNum': 'WD-WCC7K1234567',
      'interfaceType': 'SATA',
      'smartStatus': 'OK',
      'temperature': 38.0,
      'isSpinning': true,
    });
    expect(disk.sizeBytes, 4000787030016);
    expect(disk.smartStatus, 'OK');
    expect(disk.serial, 'WD-WCC7K1234567');
    expect(disk.isSpinning, isTrue);
  });

  test('a share reads the placement fields, and an absent list is empty', () {
    final share = UnraidShare.fromJson({
      'id': 'share:media',
      'name': 'media',
      'free': '400',
      'include': ['disk1', 'disk2'],
      'allocator': 'highwater',
      'splitLevel': 'auto',
      'floor': '0',
    });
    expect(share.freeKilobytes, 400);
    expect(share.include, ['disk1', 'disk2']);
    expect(share.exclude, isEmpty);
    expect(share.allocator, 'highwater');
    expect(share.splitLevel, 'auto');
    expect(share.floor, '0');
  });

  test('a service keeps an unanswered state apart from being down', () {
    final unknown = UnraidService.fromJson({'id': 'service:x', 'name': 'X'});
    expect(unknown.online, isNull);
    expect(unknown.startedAt, isNull);

    final down = UnraidService.fromJson({
      'id': 'service:docker',
      'name': 'Docker',
      'online': false,
      'uptime': {'timestamp': '2026-11-26T03:00:00.000Z'},
    });
    expect(down.online, isFalse);
    expect(down.startedAt, isNotNull);
  });

  test('vars read the ports and the switches, each nullable on its own', () {
    final vars = UnraidVars.fromJson({
      'name': 'tower',
      'timeZone': 'Europe/Rome',
      'useNtp': true,
      'ntpServer1': 'pool.ntp.org',
      'ntpServer2': '',
      'port': 80,
      'useSsl': false,
      'useSsh': true,
      'portssh': 22,
    });
    expect(vars.ntpServers, ['pool.ntp.org']);
    expect(vars.httpPort, 80);
    expect(vars.httpsPort, isNull);
    expect(vars.useSsl, isFalse);
    expect(vars.useSsh, isTrue);
    expect(vars.sshPort, 22);
    expect(vars.useTelnet, isNull);
    expect(vars.startArray, isNull);
  });
}
