import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/features/home/domain/downloads.dart';

/// The phone's two conventions, held in [AppFormats]: each date and clock
/// function under the four combinations. The defaults (24 hours, day first)
/// are the output the rest of the suite was written against, so they are
/// asserted here too, and no other test has to set anything.
void main() {
  // 2 Oct 2026 is a Friday, so 29 Sep 2026 is the Tuesday the brand book uses.
  final now = DateTime(2026, 10, 2, 10);
  const nbsp = '\u00A0';

  tearDown(AppFormats.debugReset);

  void phone({required bool use24HourClock, required bool monthFirst}) =>
      AppFormats.debugOverride(
        use24HourClock: use24HourClock,
        monthFirst: monthFirst,
      );

  group('defaults are the 24 hour, day first output', () {
    test('AppFormats starts there and debugReset returns to it', () {
      expect(AppFormats.current, AppFormats.defaults);
      phone(use24HourClock: false, monthFirst: true);
      expect(AppFormats.use24HourClock, isFalse);
      expect(AppFormats.monthFirst, isTrue);
      AppFormats.debugReset();
      expect(AppFormats.current, (use24HourClock: true, monthFirst: false));
    });

    test('debugOverride changes only the convention it names', () {
      AppFormats.debugOverride(monthFirst: true);
      expect(AppFormats.current, (use24HourClock: true, monthFirst: true));
    });
  });

  group('the day and month order', () {
    test('a day in the week, its day and month, in both orders', () {
      phone(use24HourClock: true, monthFirst: false);
      expect(formatShortDate('2026-09-29', now: now), 'Tue 29 Sep');
      expect(formatShortDate('2025-09-29', now: now), 'Mon 29 Sep 2025');
      expect(formatShortDay(DateTime(2026, 9, 29), now: now), 'Tue 29 Sep');
      expect(formatWeekdayDayMonth(DateTime(2026, 10, 21)), 'Wed 21 Oct');
      expect(formatDayMonth(DateTime(2026, 9, 12), now: now), '12 Sep');
      expect(formatDayMonth(DateTime(2025, 9, 12), now: now), '12 Sep 2025');
      expect(formatDayMonthNoYear(DateTime(2026, 9, 12)), '12 Sep');

      phone(use24HourClock: true, monthFirst: true);
      expect(formatShortDate('2026-09-29', now: now), 'Tue, Sep 29');
      expect(formatShortDate('2025-09-29', now: now), 'Mon, Sep 29, 2025');
      expect(formatShortDay(DateTime(2026, 9, 29), now: now), 'Tue, Sep 29');
      expect(formatWeekdayDayMonth(DateTime(2026, 10, 21)), 'Wed, Oct 21');
      expect(formatDayMonth(DateTime(2026, 9, 12), now: now), 'Sep 12');
      expect(formatDayMonth(DateTime(2025, 9, 12), now: now), 'Sep 12, 2025');
      expect(formatDayMonthNoYear(DateTime(2026, 9, 12)), 'Sep 12');
    });

    test('a day past a week is dated in the phone order', () {
      phone(use24HourClock: true, monthFirst: false);
      // 1 Aug 2026 is a Saturday, 59 days before `now`.
      expect(
        formatRelativeDateTime(DateTime(2026, 8, 1, 9), now: now),
        'Sat 1 Aug',
      );
      phone(use24HourClock: true, monthFirst: true);
      expect(
        formatRelativeDateTime(DateTime(2026, 8, 1, 9), now: now),
        'Sat, Aug 1',
      );
    });

    test('a weekday and a day with no month read the same in both orders', () {
      for (final monthFirst in [false, true]) {
        phone(use24HourClock: true, monthFirst: monthFirst);
        expect(formatDayLabel(DateTime(2026, 10, 5), now), 'Mon 5');
        expect(formatDayLabel(DateTime(2026, 10, 3), now), 'Tomorrow');
        expect(weekdayName(DateTime(2026, 10, 5)), 'Monday');
        expect(monthName(DateTime(2026, 10, 5)), 'October');
      }
    });

    test('a medium date follows the phone order, day first by default', () {
      phone(use24HourClock: false, monthFirst: false);
      expect(formatMediumDate('2019-05-22'), '22 May 2019');
      expect(formatMediumDate('1965-06-09'), '9 Jun 1965');
      expect(formatMediumDate('2026-07-17T20:00:00.000Z'), '17 Jul 2026');
      expect(formatMediumDate('not a date'), 'not a date');
      expect(formatMediumDate(''), '');
    });

    test('a medium date is month first on a month-first phone', () {
      phone(use24HourClock: true, monthFirst: true);
      expect(formatMediumDate('2019-05-22'), 'May 22, 2019');
      expect(formatMediumDate('1965-06-09'), 'Jun 9, 1965');
      expect(formatMediumDate('2026-07-17T20:00:00.000Z'), 'Jul 17, 2026');
      expect(formatMediumDate('not a date'), 'not a date');
    });

    test('ISO dates never change', () {
      for (final monthFirst in [false, true]) {
        phone(use24HourClock: false, monthFirst: monthFirst);
        expect(formatIsoDate('2019-05-22'), '2019-05-22');
        expect(formatIsoDay(DateTime(2019, 5, 2)), '2019-05-02');
      }
    });
  });

  group('the clock', () {
    final evening = DateTime(2026, 9, 20, 21, 0);

    test('24 hours, zero-padded, as the brand book writes it', () {
      phone(use24HourClock: true, monthFirst: false);
      expect(formatClockTime(evening), '21:00');
      expect(formatClockTime(DateTime(2026, 9, 20, 0, 5)), '00:05');
      expect(formatClockTime(DateTime(2026, 9, 20, 12, 30)), '12:30');
    });

    test('12 hours: no leading zero, uppercase period, one no-break space', () {
      phone(use24HourClock: false, monthFirst: false);
      expect(
        formatClockTime(evening),
        '9:00$nbsp'
        'PM',
      );
      expect(
        formatClockTime(DateTime(2026, 9, 20, 9, 7)),
        '9:07$nbsp'
        'AM',
      );
      expect(
        formatClockTime(DateTime(2026, 9, 20, 0, 5)),
        '12:05$nbsp'
        'AM',
      );
      expect(
        formatClockTime(DateTime(2026, 9, 20, 12, 30)),
        '12:30$nbsp'
        'PM',
      );
      expect(
        formatClockTime(DateTime(2026, 9, 20, 11, 59)),
        '11:59$nbsp'
        'AM',
      );
    });

    test('a date-time stamp keeps its ISO day and takes the clock', () {
      phone(use24HourClock: true, monthFirst: true);
      expect(
        formatDateTimeStamp(DateTime(2026, 9, 20, 21, 3)),
        '2026-09-20 21:03',
      );
      phone(use24HourClock: false, monthFirst: true);
      expect(
        formatDateTimeStamp(DateTime(2026, 9, 20, 21, 3)),
        '2026-09-20 9:03$nbsp'
        'PM',
      );
      expect(formatDateTimeStamp(null), '—');
    });

    test('a relative phrase carries the clock in 12 hours', () {
      final yesterday = DateTime(2026, 10, 1, 21, 0);
      phone(use24HourClock: true, monthFirst: false);
      expect(
        lastFinishedLine(yesterday, now: now),
        'The last download finished yesterday at 21:00.',
      );
      phone(use24HourClock: false, monthFirst: true);
      expect(
        lastFinishedLine(yesterday, now: now),
        'The last download finished yesterday at 9:00$nbsp'
        'PM.',
      );
      expect(
        lastFinishedLine(DateTime(2026, 10, 2, 7, 15), now: now),
        'The last download finished at 7:15$nbsp'
        'AM.',
      );
    });
  });

  group('readPhoneFormats, from the injected values', () {
    test('the 24-hour setting comes from the platform as it is', () async {
      final formats = await readPhoneFormats(
        alwaysUse24HourFormat: true,
        countryCode: 'GB',
      );
      expect(formats.use24HourClock, isTrue);
      final twelve = await readPhoneFormats(
        alwaysUse24HourFormat: false,
        countryCode: 'GB',
      );
      expect(twelve.use24HourClock, isFalse);
    });

    test(
      'a region that writes the month first (en_US) reads month first',
      () async {
        final formats = await readPhoneFormats(
          alwaysUse24HourFormat: false,
          countryCode: 'US',
        );
        expect(formats, (use24HourClock: false, monthFirst: true));
      },
    );

    test(
      'a region that writes the day first (en_GB) keeps the day first',
      () async {
        final formats = await readPhoneFormats(
          alwaysUse24HourFormat: true,
          countryCode: 'GB',
        );
        expect(formats, (use24HourClock: true, monthFirst: false));
      },
    );

    test('no region, an empty one, or one intl has no English data for keeps '
        'the day first', () async {
      for (final region in [null, '', '  ', 'ZZ', 'DE']) {
        final formats = await readPhoneFormats(
          alwaysUse24HourFormat: true,
          countryCode: region,
        );
        expect(formats.monthFirst, isFalse, reason: 'region "$region"');
      }
    });
  });
}
