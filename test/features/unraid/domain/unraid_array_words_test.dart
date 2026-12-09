import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_array_words.dart';

/// The clauses a slot's row and a parity card print.
///
/// Every expectation is on the *words*: an unknown figure is the dash and never
/// a zero, an error count is singular at one, and a check that is running says
/// so in the present tense.
void main() {
  UnraidDisk disk({int? sizeKilobytes, String device = '', int? numErrors}) =>
      UnraidDisk(
        name: 'disk1',
        status: 'DISK_OK',
        temp: 38,
        sizeKilobytes: sizeKilobytes,
        device: device,
        numErrors: numErrors,
      );

  group('a slot row', () {
    test('reads its capacity and device as `16.0 TB · sdc`', () {
      // 17179869184 KB is 16 TiB, and the shared ladder writes it `16.0 TB`
      // with a no-break space, as TrueNAS's disk rows do.
      expect(
        unraidDiskSizeLine(disk(sizeKilobytes: 17179869184, device: 'sdc')),
        '16.0\u00A0TB\u00A0· sdc',
      );
    });

    test('an unknown capacity is the dash, never 0 B', () {
      expect(unraidDiskSizeLine(disk(device: 'sdc')), '—\u00A0· sdc');
    });

    test('a slot that reported neither says nothing at all', () {
      expect(unraidDiskSizeLine(disk()), '');
    });

    test('errors read as a count, singular at one', () {
      expect(unraidDiskErrorsClause(1), 'reported 1 error');
      expect(unraidDiskErrorsClause(8), 'reported 8 errors');
    });
  });

  group('a parity check', () {
    UnraidParityCheck check({
      String status = 'RUNNING',
      int? progress = 42,
      int? errors = 0,
      String speed = '',
      int? durationSeconds,
      DateTime? date,
      bool running = true,
      bool paused = false,
    }) => UnraidParityCheck(
      status: status,
      progress: progress,
      errors: errors,
      speed: speed,
      durationSeconds: durationSeconds,
      date: date,
      running: running,
      paused: paused,
    );

    test('running reads `Checking parity 42%`, and says nothing about a '
        'percentage it does not have', () {
      expect(unraidParityRunningTitle(check()), 'Checking parity 42%');
      expect(
        unraidParityRunningTitle(check(progress: null)),
        'Checking parity',
      );
    });

    test('paused keeps the place it stopped at', () {
      expect(
        unraidParityPausedTitle(check(paused: true, running: false)),
        'Parity check stopped at 42%',
      );
    });

    test(
      'the speed is a rate with its unit, and nothing when there is none',
      () {
        // `withUnit` puts a word joiner after the slash, so the rate never
        // breaks as `146.5 MB/` and `s`.
        expect(
          unraidParitySpeedWord(check(speed: '146.5')),
          '146.5\u00A0MB/\u2060s',
        );
        expect(unraidParitySpeedWord(check(speed: '0')), '');
        expect(unraidParitySpeedWord(check()), '');
      },
    );

    test('errors are present tense while it runs, past tense once it has', () {
      expect(unraidParityErrorsSoFar(0), 'no errors so far');
      expect(unraidParityErrorsSoFar(1), '1 error so far');
      expect(unraidParityErrorsSoFar(null), isNull);
      expect(unraidParityErrorsFound(0), 'no errors');
      expect(unraidParityErrorsFound(3), '3 errors found');
      expect(unraidParityErrorsFound(null), isNull);
    });

    test('the last run is its day and its length, each half dropped without '
        'a figure', () {
      expect(
        unraidParityLastRunWord(
          check(
            running: false,
            status: 'COMPLETED',
            date: DateTime(2026, 12, 5, 3),
            durationSeconds: 4 * 3600 + 52 * 60,
          ),
        ),
        'Sat 5 Dec\u00A0· 4\u00A0h 52\u00A0min',
      );
      expect(unraidParityLastRunWord(check(running: false)), '');
    });

    test('the Overview line is progress while running, errors once finished, '
        'and nothing when there is nothing', () {
      expect(unraidParityOverviewDetail(check()), '42%');
      expect(
        unraidParityOverviewDetail(check(running: false, errors: 3)),
        '3 errors found',
      );
      expect(
        unraidParityOverviewDetail(check(running: false, errors: 0)),
        isNull,
      );
      expect(
        unraidParityOverviewDetail(check(paused: true, running: false)),
        'stopped',
      );
      expect(unraidParityOverviewDetail(null), isNull);
    });
  });
}
