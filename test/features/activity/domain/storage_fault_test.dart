/// The words of a TrueNAS alert about a disk: what its errors mean for the
/// pool, the pool's evidence, and the scrub.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/features/activity/domain/storage_fault.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';

TrueNasPool _tank({
  bool healthy = true,
  String status = 'ONLINE',
  int errors = 8,
  String? scanState,
  String? scanFunction,
  double? scanPercentage,
  int? scanSecondsLeft,
  Object? scanEndedAt = _lastScrub,
}) => TrueNasPool(
  name: 'tank',
  status: status,
  healthy: healthy,
  sizeBytes: 100,
  allocatedBytes: 72,
  topology: {
    'data': [
      TrueNasVdev(
        type: 'RAIDZ2',
        status: status,
        members: [
          const TrueNasVdevMember(name: 'sda', status: 'ONLINE', errors: 0),
          TrueNasVdevMember(name: 'sdd', status: 'ONLINE', errors: errors),
        ],
      ),
    ],
  },
  scanState: scanState,
  scanFunction: scanFunction,
  scanPercentage: scanPercentage,
  scanSecondsLeft: scanSecondsLeft,
  scanEndedAt: identical(scanEndedAt, _lastScrub)
      ? DateTime(2026, 9, 29, 12)
      : scanEndedAt as DateTime?,
);

/// The default: a scrub that ended on Tue 29 Sep.
const _lastScrub = Object();

void main() {
  test('a healthy pool: the disk could not read, a scrub repairs it', () {
    expect(
      diskErrorsExplanation('sdd', _tank()),
      'sdd could not read some data by itself. A scrub repairs it from the '
      'other disks.',
    );
  });

  test('a pool that is not healthy says so', () {
    expect(
      diskErrorsExplanation('sdd', _tank(healthy: false, status: 'DEGRADED')),
      'sdd could not read some data by itself, and pool tank is degraded.',
    );
  });

  test('an ONLINE pool with errors says has errors, like its fact cell', () {
    expect(
      diskErrorsExplanation('sdd', _tank(healthy: false, status: 'ONLINE')),
      'sdd could not read some data by itself, and pool tank has errors.',
    );
    expect(
      poolEvidence('sdd', _tank(healthy: false, status: 'ONLINE')).first.value,
      'Has errors',
    );
  });

  test('a pool is healthy on a card about a disk with no errors', () {
    expect(poolEvidence('sda', _tank()).first, (
      label: 'Pool',
      value: 'Healthy',
      tone: StatusTone.success,
    ));
  });

  test('the facts: the pool, its last scrub, and the disk', () {
    final now = DateTime(2026, 11, 17);
    expect(poolEvidence('sdd', _tank(), now: now), [
      // The disk the card is about counts against the pool: never `Healthy`
      // in green beside its errors.
      (label: 'Pool', value: 'Has errors', tone: StatusTone.warning),
      (label: 'Last scrub', value: 'Tue 29 Sep', tone: null),
      (label: 'ZFS errors', value: '8', tone: null),
    ]);
    expect(
      poolEvidence('sdd', _tank(healthy: false, status: 'DEGRADED')).first,
      (label: 'Pool', value: 'Degraded', tone: StatusTone.warning),
    );
    // A disk no pool holds has no count to show.
    expect(poolEvidence('sdx', _tank(), now: now).length, 2);
  });

  test('a scrub that never finished reads a dash, never a day', () {
    expect(poolEvidence('sdd', _tank(scanEndedAt: null))[1].value, '\u2014');
    expect(
      poolEvidence(
        'sdd',
        _tank(scanState: 'SCANNING', scanFunction: 'SCRUB'),
      )[1].value,
      '\u2014',
    );
  });

  test('a running scan: what, how far, and how long it has left', () {
    final scrubbing = _tank(
      scanState: 'SCANNING',
      scanFunction: 'SCRUB',
      scanPercentage: 2.4,
      scanSecondsLeft: 9 * 3600 + 120,
    );
    expect(scrubbing.isScanning, isTrue);
    expect(
      scanningLine(scrubbing),
      'Scrubbing tank\u00A0· 2%\u00A0· about 9\u00A0h 2\u00A0min left',
    );
    expect(
      scanningLine(
        _tank(
          scanState: 'SCANNING',
          scanFunction: 'RESILVER',
          scanPercentage: 40,
        ),
      ),
      'Resilvering tank\u00A0· 40%',
    );
    expect(_tank(scanState: 'FINISHED').isScanning, isFalse);
  });

  test('a scrub asks first, and says it reads the whole pool', () {
    final ask = scrubConfirmation(_tank());
    expect(ask.title, 'Scrub tank?');
    expect(ask.message, startsWith('A scrub reads every block of tank'));
    expect(ask.confirm, 'Scrub tank');
    // The button names no pool (a pool called `other` read as "scrub
    // something else"); its spoken label does.
    expect(scrubLabel(_tank()), 'Start scrub');
    expect(scrubSpoken(_tank()), 'Scrub tank');
  });
}
