import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/features/discover/domain/library_calendar.dart';
import 'package:cupola/features/discover/presentation/arr_coming_up.dart';
import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/settings_scope.dart';

final _clock = DateTime(2026, 12, 9, 10);

/// An album due in [inDays], from the day the test runs on: the row draws
/// its words against the real clock, so a fixed date would drift into the
/// past and change the sentence.
CalendarEvent _album({
  required String title,
  int inDays = 2,
  String byline = 'Cindy Lee',
}) {
  final now = DateTime.now();
  return CalendarEvent(
    identity: 'album:$title',
    kind: CalendarKind.album,
    day: DateTime(now.year, now.month, now.day).add(Duration(days: inDays)),
    title: title,
    byline: byline,
    state: const CalendarState.notYet(),
  );
}

void main() {
  group('the read', () {
    test('keeps its own kind, inside the calendar window, off the one '
        'connection', () async {
      final container = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            settingsWithServices(const [ServiceKey.lidarr]),
          ),
          calendarClockProvider.overrideWithValue(() => _clock),
          calendarSourceProvider.overrideWith((ref, key) async {
            expect(key.service, ServiceKey.lidarr);
            return CalendarReading(
              service: key.service,
              connectionId: key.connectionId,
              label: 'Lidarr',
              records: [
                {
                  'id': 1,
                  'title': 'Diamond Jubilee',
                  'releaseDate': '2026-12-11',
                  'artist': {'id': 7, 'artistName': 'Cindy Lee'},
                },
                // Inside the calendar's thirty days, past the section's seven:
                // Radarr's and Sonarr's sections would not show it either.
                {
                  'id': 4,
                  'title': 'Next Month',
                  'releaseDate': '2026-12-20',
                  'artist': {'id': 7, 'artistName': 'Cindy Lee'},
                },
                // Outside the thirty days: not the section's to promise.
                {
                  'id': 2,
                  'title': 'Far Off',
                  'releaseDate': '2027-06-01',
                  'artist': {'id': 7, 'artistName': 'Cindy Lee'},
                },
                // An episode is not this kind's row, whatever arrives.
                {
                  'id': 3,
                  'series': {'title': 'A Show'},
                  'seasonNumber': 1,
                  'episodeNumber': 1,
                  'airDateUtc': '2026-12-11T21:00:00Z',
                },
              ],
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      final events = await container.read(
        arrComingUpProvider(CalendarKind.album).future,
      );

      expect(events.map((event) => event.title), ['Diamond Jubilee']);
      expect(events.single.byline, 'Cindy Lee');
    });

    test('the window is today through the sixth day after it, as Radarr '
        'keeps it', () {
      CalendarEvent on(DateTime day) => CalendarEvent(
        identity: 'album:${day.day}',
        kind: CalendarKind.album,
        day: day,
        title: '${day.day}',
        byline: 'Cindy Lee',
        state: const CalendarState.notYet(),
      );
      final kept = arrComingUpWithin([
        on(DateTime(2026, 12, 8)),
        on(DateTime(2026, 12, 9)),
        on(DateTime(2026, 12, 15)),
        on(DateTime(2026, 12, 16)),
      ], now: _clock);

      // Yesterday is gone, and the seventh day out is next week's.
      expect(kept.map((event) => event.title), ['9', '15']);
    });

    test(
      'a service that is not set up answers nothing rather than asking',
      () async {
        final container = ProviderContainer(
          overrides: [
            initialSettingsProvider.overrideWithValue(const SettingsModel()),
            calendarClockProvider.overrideWithValue(() => _clock),
          ],
        );
        addTearDown(container.dispose);

        expect(
          await container.read(arrComingUpProvider(CalendarKind.book).future),
          isEmpty,
        );
      },
    );
  });

  group('the section', () {
    Future<void> pump(WidgetTester tester, List<Override> overrides) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: overrides,
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            themeAnimationDuration: Duration.zero,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: ArrComingUpSection(kind: CalendarKind.album),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('draws the window and the next things, in the calendar\'s '
        'words', (tester) async {
      final album = _album(title: 'Diamond Jubilee');
      await pump(tester, [
        arrComingUpProvider(
          CalendarKind.album,
        ).overrideWith((ref) async => [album]),
      ]);

      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('next 7 days\u00A0· 1 album'), findsOneWidget);
      expect(find.text('Diamond Jubilee'), findsOneWidget);
      expect(find.textContaining('not out yet'), findsOneWidget);
      // The row is one sentence, with the day it is due.
      expect(
        find.semantics.byLabel(
          '${spokenDay(album.day, DateTime.now())}, Diamond Jubilee, '
          'album by Cindy Lee, not out yet',
        ),
        findsOneWidget,
      );
      // The header links the tab the rows belong to.
      final header = tester.widget<SectionHeader>(find.byType(SectionHeader));
      expect(header.title, 'Coming up');
      expect(header.semanticHint, 'opens the Lidarr Calendar tab');
    });

    testWidgets('an answered empty calendar reads zero, in words', (
      tester,
    ) async {
      await pump(tester, [
        arrComingUpProvider(
          CalendarKind.album,
        ).overrideWith((ref) async => const []),
      ]);

      expect(find.text('next 7 days\u00A0· 0 albums'), findsOneWidget);
      expect(find.text('Nothing releasing this week'), findsOneWidget);
    });

    testWidgets('a calendar that failed says so in its own slot', (
      tester,
    ) async {
      await pump(tester, [
        arrComingUpProvider(
          CalendarKind.album,
        ).overrideWith((ref) async => throw Exception('calendar down')),
      ]);

      expect(find.byType(InlineErrorRetry), findsOneWidget);
      expect(
        find.textContaining(', so what is coming up is not shown.'),
        findsOneWidget,
      );
    });
  });
}
