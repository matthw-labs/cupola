import 'package:cupola/core/utils/dot_separator.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

/// Every raw TrueNAS value the app has a word for, value by value: a new
/// release's value lands here as a failing expectation to extend, not as a
/// raw word on screen.
void main() {
  group('states take the lexicon word and its tone', () {
    test('an app', () {
      expect(appStateWord('RUNNING'), (
        label: 'Running',
        tone: StatusTone.success,
      ));
      expect(appStateWord('running'), (
        label: 'Running',
        tone: StatusTone.success,
      ));
      expect(appStateWord('STOPPED'), (
        label: 'Stopped',
        tone: StatusTone.neutral,
      ));
      expect(appStateWord('DEPLOYING'), (
        label: 'Deploying',
        tone: StatusTone.info,
      ));
      expect(appStateWord('CRASHED'), (
        label: 'Crashed',
        tone: StatusTone.warning,
      ));
    });

    test('an instance', () {
      expect(instanceStatusWord('RUNNING'), (
        label: 'Running',
        tone: StatusTone.success,
      ));
      expect(instanceStatusWord('STOPPED'), (
        label: 'Stopped',
        tone: StatusTone.neutral,
      ));
      expect(instanceStatusWord('SUSPENDED'), instanceStatusWord('FROZEN'));
      expect(instanceStatusWord('UNKNOWN'), (label: 'Unknown', tone: null));
      expect(instanceStatusWord('FROZEN'), (
        label: 'Frozen',
        tone: StatusTone.neutral,
      ));
      expect(instanceStatusWord('STARTING'), (
        label: 'Starting',
        tone: StatusTone.info,
      ));
      expect(instanceStatusWord('STOPPING'), (
        label: 'Stopping',
        tone: StatusTone.info,
      ));
      expect(instanceStatusWord('ERROR'), (
        label: 'Failed',
        tone: StatusTone.warning,
      ));
    });

    test('a service', () {
      expect(serviceStateWord('RUNNING'), (
        label: 'Running',
        tone: StatusTone.success,
      ));
      expect(serviceStateWord('STOPPED'), (
        label: 'Stopped',
        tone: StatusTone.neutral,
      ));
    });

    test('a scan', () {
      expect(scanStateWord('SCANNING'), (
        label: 'Scanning',
        tone: StatusTone.info,
      ));
      expect(scanStateWord('FINISHED'), (
        label: 'Finished',
        tone: StatusTone.success,
      ));
      expect(scanStateWord('CANCELED'), (
        label: 'Stopped',
        tone: StatusTone.neutral,
      ));
      expect(scanStateWord('PAUSED'), (
        label: 'Stopped',
        tone: StatusTone.neutral,
      ));
    });

    test('a job, a replication or a cloud sync', () {
      expect(jobStateWord('RUNNING'), (
        label: 'In progress',
        tone: StatusTone.info,
      ));
      expect(jobStateWord('WAITING'), (
        label: 'Waiting',
        tone: StatusTone.info,
      ));
      expect(jobStateWord('FINISHED'), (
        label: 'Succeeded',
        tone: StatusTone.success,
      ));
      expect(jobStateWord('ERROR'), (
        label: 'Failed',
        tone: StatusTone.warning,
      ));
      expect(jobStateWord('ABORTED'), (
        label: 'Stopped',
        tone: StatusTone.neutral,
      ));
      expect(jobStateWord('NEVER'), (
        label: 'Not run yet',
        tone: StatusTone.neutral,
      ));
    });

    test('a link', () {
      expect(linkStateWord('LINK_STATE_UP'), (
        label: 'Up',
        tone: StatusTone.success,
      ));
      expect(linkStateWord('LINK_STATE_DOWN'), (
        label: 'No link',
        tone: StatusTone.neutral,
      ));
    });
  });

  group('a container in an app', () {
    test('its state, the same words an app takes', () {
      expect(containerStateWord('running'), (
        label: 'Running',
        tone: StatusTone.success,
      ));
      expect(containerStateWord('starting'), (
        label: 'Starting',
        tone: StatusTone.info,
      ));
      expect(containerStateWord('created'), (
        label: 'Created',
        tone: StatusTone.neutral,
      ));
      expect(containerStateWord('exited'), (
        label: 'Stopped',
        tone: StatusTone.neutral,
      ));
      expect(containerStateWord('crashed'), (
        label: 'Crashed',
        tone: StatusTone.warning,
      ));
      expect(containerStateWord('restarting'), (
        label: 'Restarting',
        tone: null,
      ));
    });
  });

  group('kinds and settings take their name', () {
    test('an instance type', () {
      expect(instanceTypeWord('VM'), 'VM');
      expect(instanceTypeWord('CONTAINER'), 'Container');
    });

    test('a service id', () {
      expect(serviceNameWord('cifs'), 'SMB');
      expect(serviceNameWord('nfs'), 'NFS');
      expect(serviceNameWord('iscsitarget'), 'iSCSI');
      expect(serviceNameWord('ssh'), 'SSH');
      expect(serviceNameWord('snmp'), 'SNMP');
      expect(serviceNameWord('ups'), 'UPS');
      expect(serviceNameWord('ftp'), 'FTP');
      expect(serviceNameWord('rsync'), 'rsync');
      expect(serviceNameWord('s3'), 'S3');
      expect(serviceNameWord('webdav'), 'WebDAV');
      expect(serviceNameWord('nvmet'), 'NVMe-oF');
      expect(serviceNameWord('smartd'), 'S.M.A.R.T.');
      expect(serviceNameWord('netdata'), 'Netdata');
      expect(serviceNameWord('webshare'), 'WebShare');
    });

    test('a scan function', () {
      expect(scanFunctionWord('SCRUB'), 'Scrub');
      expect(scanFunctionWord('RESILVER'), 'Resilver');
    });

    test('a vdev type', () {
      expect(vdevTypeWord('DISK'), 'Disk');
      expect(vdevTypeWord('MIRROR'), 'Mirror');
      expect(vdevTypeWord('RAIDZ1'), 'RAIDZ1');
      expect(vdevTypeWord('RAIDZ2'), 'RAIDZ2');
      expect(vdevTypeWord('RAIDZ3'), 'RAIDZ3');
      expect(vdevTypeWord('RAIDZ'), 'RAIDZ');
      expect(vdevTypeWord('STRIPE'), 'Stripe');
    });

    test('a topology category', () {
      expect(topologyCategoryWord('data'), 'Data');
      expect(topologyCategoryWord('log'), 'Log');
      expect(topologyCategoryWord('cache'), 'Cache');
      expect(topologyCategoryWord('spare'), 'Spare');
      expect(topologyCategoryWord('special'), 'Special');
      expect(topologyCategoryWord('dedup'), 'Dedup');
    });

    test('a dataset type, compression and dedup', () {
      expect(datasetTypeWord('FILESYSTEM'), 'Dataset');
      expect(datasetTypeWord('VOLUME'), 'Volume');
      expect(compressionWord('OFF'), 'Off');
      expect(compressionWord('LZ4'), 'LZ4');
      expect(compressionWord('ZSTD'), 'ZSTD');
      expect(compressionWord('ZSTD-19'), 'ZSTD-19');
      expect(compressionWord('GZIP-9'), 'GZIP-9');
      expect(dedupWord('ON'), 'On');
      expect(dedupWord('OFF'), 'Off');
      expect(dedupWord('VERIFY'), 'Verify');
    });

    test('a direction and a transport', () {
      expect(directionWord('PUSH'), 'Push');
      expect(directionWord('PULL'), 'Pull');
      expect(transportWord('SSH'), 'SSH');
      expect(transportWord('SSH+NETCAT'), 'SSH + netcat');
      expect(transportWord('LOCAL'), 'Local');
    });

    test('the syslog level', () {
      expect(syslogLevelWord('F_EMERG'), 'Emergency');
      expect(syslogLevelWord('F_ALERT'), 'Alert');
      expect(syslogLevelWord('F_CRIT'), 'Critical');
      expect(syslogLevelWord('F_ERR'), 'Error');
      expect(syslogLevelWord('F_WARNING'), 'Warning');
      expect(syslogLevelWord('F_NOTICE'), 'Notice');
      expect(syslogLevelWord('F_INFO'), 'Info');
      expect(syslogLevelWord('F_DEBUG'), 'Debug');
    });

    test('the mail security', () {
      expect(mailSecurityWord('PLAIN'), 'No encryption');
      expect(mailSecurityWord('SSL'), 'SSL');
      expect(mailSecurityWord('TLS'), 'TLS');
    });
  });

  group('a value this build does not know', () {
    test('is sentence-cased, never upper-cased, never empty', () {
      expect(appStateWord('PAUSING_SOON'), (label: 'Pausing soon', tone: null));
      expect(instanceStatusWord('MIGRATING'), (label: 'Migrating', tone: null));
      expect(serviceNameWord('openvpn_client'), 'Openvpn client');
      expect(vdevTypeWord('DRAID2'), 'Draid2');
      expect(compressionWord('LZ99'), 'Lz99');
      expect(syslogLevelWord('F_NEWLEVEL'), 'Newlevel');
      expect(directionWord('  '), '—');
    });

    test('a state the app does not know carries no tone', () {
      expect(jobStateWord('SNOOZING').tone, isNull);
    });
  });

  test('a CPU layout counts its sockets, cores and threads', () {
    expect(
      trueNasCpuLayout((sockets: 1, cores: 2, threads: 2)),
      ['1\u00A0socket', '2\u00A0cores', '2\u00A0threads'].join(dotSeparator),
    );
    expect(
      trueNasCpuLayout((sockets: 2, cores: 1, threads: 1)),
      ['2\u00A0sockets', '1\u00A0core', '1\u00A0thread'].join(dotSeparator),
    );
  });
}
