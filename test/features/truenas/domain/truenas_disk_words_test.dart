import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/truenas_disk_words.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

TrueNasDisk _disk({
  String name = 'sdb',
  int? size = 4000787030016,
  String type = 'HDD',
  String? pool = 'tank',
  String hddStandby = '30',
  String? description,
}) => TrueNasDisk(
  identifier: name,
  name: name,
  sizeBytes: size,
  type: type,
  pool: pool,
  hddStandby: hddStandby,
  description: description,
);

TrueNasAlert _alert({
  required Map<String, dynamic> args,
  String message = '',
  bool dismissed = false,
  String klass = 'UncorrectableErrors',
}) => TrueNasAlert(
  id: 'a${args.hashCode}',
  level: 'CRITICAL',
  message: message,
  dismissed: dismissed,
  klass: klass,
  args: args,
);

void main() {
  group('disk summary', () {
    test('a disk in a pool reads its pool', () {
      expect(
        diskSummaryLine(_disk()),
        '${sizeWord(4000787030016)}${dotSeparator}HDD${dotSeparator}pool tank',
      );
    });

    test('a disk in no pool reads unused, never a fault word', () {
      final line = diskSummaryLine(_disk(pool: null));
      expect(line.endsWith('${dotSeparator}unused'), isTrue);
      expect(line, isNot(contains('pool')));
    });

    test('an unknown size is the unknown dash, never a zero', () {
      expect(sizeWord(null), '—');
      expect(sizeWord(0), '—');
      expect(
        diskSummaryLine(_disk(size: null)),
        startsWith('—${dotSeparator}HDD'),
      );
    });

    test('an empty disk type leaves the type out, not a blank', () {
      expect(diskSummaryLine(_disk(type: '')), isNot(contains('  ')));
    });
  });

  group('errors', () {
    test('the row clause counts errors in words', () {
      expect(diskErrorsClause(1), 'reported 1 error');
      expect(diskErrorsClause(8), 'reported 8 errors');
      expect(errorCountWord(1), '1 error');
      expect(errorCountWord(0), '0 errors');
    });

    test('a disk that reported errors and ZFS counted none', () {
      expect(
        diskFaultSentence(reported: 1, zfsCounted: 0),
        'The disk reported 1 uncorrectable error. ZFS has counted none on it, '
        'so no data is damaged. A scrub checks every block.',
      );
    });

    test('a disk ZFS also counted errors on', () {
      expect(
        diskFaultSentence(reported: 2, zfsCounted: 2),
        'The disk reported 2 uncorrectable errors and ZFS counted 2 on it. A '
        'scrub checks every block and repairs what it can from the other '
        'disks.',
      );
    });

    test('an unknown ZFS count does not claim ZFS counted none', () {
      // A null count is not a zero: the sentence must not say ZFS counted
      // none when the topology carried no counters to say so.
      expect(
        diskFaultSentence(reported: 1),
        'The disk reported 1 uncorrectable error. A scrub checks every block.',
      );
      expect(
        diskFaultSentence(reported: 3),
        'The disk reported 3 uncorrectable errors. A scrub checks every block.',
      );
    });

    test('reported errors come from live alerts, and dismissed ones drop', () {
      final map = reportedDiskErrors([
        _alert(
          args: {'ue': 8, 'name': 'sdd'},
          message: '8 uncorrectable errors reported for sdd (ZL2)',
        ),
        _alert(args: {'ue': 3, 'name': 'sde'}, dismissed: true),
        _alert(args: {'device': '/dev/sdf'}, klass: 'SMART'),
      ]);
      expect(map, {'sdd': 8});
    });
  });

  group('spin down, temperature and layout words', () {
    test('spin down reads Never, a minute count, or the dash', () {
      expect(diskSpinDownWord('ALWAYS ON'), 'Never');
      expect(diskSpinDownWord('30'), 'After ${withUnit(30, 'min')}');
      expect(
        diskSpinDownWord('330'),
        'After ${withUnit(5, 'h')} ${withUnit(30, 'min')}',
      );
      expect(diskSpinDownWord(''), '—');
    });

    test('a temperature is a figure, and an unknown one the dash', () {
      expect(temperatureWord(34.4), withUnit(34, '°C'));
      expect(temperatureWord(null), '—');
      expect(temperatureRangeWord(29, 38), '29 to ${withUnit(38, '°C')}');
      expect(temperatureRangeWord(null, 38), '—');
    });

    test('a vdev header counts its members', () {
      expect(vdevCountWord('MIRROR', 2), 'mirror of 2');
      expect(vdevCountWord('RAIDZ2', 6), 'RAIDZ2 of 6');
      expect(vdevCountWord('DISK', 1), '1 disk');
      expect(vdevCountWord('DISK', 3), '3 disks');
    });

    test('a member reads its state in the lexicon, lower-cased', () {
      expect(
        memberStateWord(const TrueNasVdevMember(name: 'sdb', status: 'ONLINE')),
        'healthy',
      );
      expect(
        memberStateWord(
          const TrueNasVdevMember(name: 'sdb', status: 'ONLINE', errors: 2),
        ),
        'has errors',
      );
      expect(
        memberStateWord(
          const TrueNasVdevMember(name: 'sdb', status: 'DEGRADED'),
        ),
        'degraded',
      );
    });
  });

  group('scrub words', () {
    test('the running and paused titles carry the percentage', () {
      expect(scrubbingTitle(42), 'Scrubbing 42%');
      expect(scrubPausedTitle(42), 'Scrub stopped at 42%');
      expect(scrubPausedTitle(null), 'Scrub stopped');
      expect(scrubbingTitle(null), 'Scrubbing');
    });

    test('the estimate and the error count', () {
      expect(scrubEstimateWord(7200), 'About ${withUnit(2, 'h')} left');
      expect(scrubEstimateWord(null), '');
      expect(scrubErrorsWord(0), 'no errors so far');
      expect(scrubErrorsWord(1), '1 error so far');
      expect(scrubErrorsWord(3), '3 errors so far');
      expect(scrubErrorsWord(null), isNull);
    });

    test('a finished scan reads its state and its day, never a percent', () {
      // 3 am UTC on Sunday 7 December 2025 is the same day in every zone
      // from UTC-3 to UTC+20.
      final ended = DateTime.utc(2025, 12, 7, 3);
      final word = lastScanWord(
        TrueNasPool(
          name: 'tank',
          status: 'ONLINE',
          healthy: true,
          scanState: 'FINISHED',
          scanPercentage: 100,
          scanEndedAt: ended,
        ),
      );
      expect(word, startsWith('Finished Sun 7 Dec'));
      expect(word, isNot(contains('%')));
    });

    test('a canceled scan reads its state word and its day the same way', () {
      final word = lastScanWord(
        TrueNasPool(
          name: 'tank',
          status: 'ONLINE',
          healthy: true,
          scanState: 'CANCELED',
          scanEndedAt: DateTime.utc(2025, 12, 7, 3),
        ),
      );
      expect(word, startsWith('${scanStateWord('CANCELED').label} Sun 7 Dec'));
    });

    test('a finished scan with no end time reads its state alone', () {
      expect(
        lastScanWord(
          const TrueNasPool(
            name: 'tank',
            status: 'ONLINE',
            healthy: true,
            scanState: 'FINISHED',
          ),
        ),
        'Finished',
      );
    });

    test('a hot disk reads the sentence with its own numbers', () {
      expect(
        diskHotSentence(
          'sdb',
          const TrueNasDiskTemperature(celsius: 72, critical: 70),
        ),
        'sdb is at ${withUnit(72, '°C')}. The disk reports '
        '${withUnit(70, '°C')} as its limit.',
      );
    });

    test('the pool says Never until a scan has finished', () {
      expect(
        lastScrubWord(
          const TrueNasPool(name: 'tank', status: 'ONLINE', healthy: true),
        ),
        'Never',
      );
    });
  });

  group('disk ordering', () {
    test('names count by their number, not their letters', () {
      final names = ['nvme10n1', 'sdb', 'sda', 'nvme0n1', 'sdaa', 'sd10', 'sd2']
        ..sort(compareDiskNames);
      expect(names, [
        'nvme0n1',
        'nvme10n1',
        'sd2',
        'sd10',
        'sda',
        'sdaa',
        'sdb',
      ]);
    });

    test('equal names compare as zero', () {
      expect(compareDiskNames('sda', 'sda'), 0);
    });
  });

  group('pool scan flags', () {
    TrueNasPool pool(Map<String, Object?> scan) => TrueNasPool.fromJson({
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'scan': scan,
    });

    test('a running scrub is running and not paused', () {
      final p = pool({
        'function': 'SCRUB',
        'state': 'SCANNING',
        'percentage': 42.0,
        'total_secs_left': 7200,
        'errors': 0,
        'pause': false,
      });
      expect(p.scrubRunning, isTrue);
      expect(p.scrubPaused, isFalse);
      expect(p.scanSecondsLeft, 7200);
      expect(p.scanErrors, 0);
    });

    test('a paused scrub keeps SCANNING, and the pause flag says so', () {
      final p = pool({
        'function': 'SCRUB',
        'state': 'SCANNING',
        'percentage': 42.0,
        'pause': true,
      });
      expect(p.scanPaused, isTrue);
      expect(p.scrubRunning, isFalse);
      expect(p.scrubPaused, isTrue);
    });

    test('a pause flag of zero is not a pause', () {
      final p = pool({'function': 'SCRUB', 'state': 'SCANNING', 'pause': 0});
      expect(p.scanPaused, isFalse);
      expect(p.scrubRunning, isTrue);
    });

    test('a resilver is not a scrub', () {
      final p = pool({'function': 'RESILVER', 'state': 'SCANNING'});
      expect(p.scrubRunning, isFalse);
      expect(p.scrubPaused, isFalse);
    });
  });
}
