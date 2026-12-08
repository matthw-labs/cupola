import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/features/discover/domain/library_calendar.dart';
import 'package:cupola/features/discover/presentation/widgets/calendar_agenda.dart';

/// The agenda's lead column is sized for the widest time the phone can show:
/// on a 12 hour phone the `PM` must fit, or every timed row loses it.
void main() {
  const nbsp = '\u00A0';
  final now = DateTime(2026, 9, 28, 10);

  CalendarEvent episodeAt(int hour, String title) => CalendarEvent(
    identity: '$title-2-4',
    kind: CalendarKind.episode,
    day: DateTime(2026, 9, 29),
    airsAt: DateTime(2026, 9, 29, hour),
    title: title,
    season: 2,
    episode: 4,
    sources: const ['Sonarr'],
    state: const CalendarState.notYet(),
  );

  tearDown(AppFormats.debugReset);

  Future<void> pumpRows(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      home: Scaffold(
        body: SizedBox(
          width: 390,
          child: Column(
            children: [
              CalendarRow(
                event: episodeAt(21, 'Night Shift'),
                now: now,
                onTap: () {},
              ),
              CalendarRow(
                event: episodeAt(12, 'Harbour Lights'),
                now: now,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// Whether [text] is drawn whole: its full width fits the box it is in.
  void expectWhole(WidgetTester tester, String text) {
    final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
    final full = paragraph.getMaxIntrinsicWidth(double.infinity);
    expect(
      full,
      lessThanOrEqualTo(paragraph.size.width + 0.5),
      reason: '"$text" needs $full, its box is ${paragraph.size.width}',
    );
  }

  testWidgets('on a 12 hour phone both timed leads read whole', (tester) async {
    AppFormats.debugOverride(use24HourClock: false, monthFirst: true);
    await pumpRows(tester);

    expect(
      find.text(
        '9:00$nbsp'
        'PM',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        '12:00$nbsp'
        'PM',
      ),
      findsOneWidget,
    );
    expectWhole(
      tester,
      '9:00$nbsp'
      'PM',
    );
    expectWhole(
      tester,
      '12:00$nbsp'
      'PM',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a 12 hour phone at 390 pt draws the longest catalog day whole', (
    tester,
  ) async {
    AppFormats.debugOverride(use24HourClock: false, monthFirst: true);
    final rows = [
      CalendarRow(
        event: CalendarEvent(
          identity: 'album',
          kind: CalendarKind.album,
          day: DateTime(2026, 10, 2),
          title: 'Sintel (Anniversary Edition)',
          sources: const ['Lidarr'],
          state: const CalendarState.notYet(),
        ),
        now: now,
        onTap: () {},
      ),
      CalendarRow(
        event: episodeAt(21, 'Cosmos Laundromat'),
        now: now,
        onTap: () {},
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Scaffold(
          body: SizedBox(
            width: 390,
            child: CalendarDayGroup(
              day: DateTime(2026, 10, 2),
              now: now,
              children: rows,
            ),
          ),
        ),
      ),
    );

    expect(
      find.text(
        '9:00$nbsp'
        'PM',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a 24 hour phone the leads read as before', (tester) async {
    await pumpRows(tester);

    expect(find.text('21:00'), findsOneWidget);
    expect(find.text('12:00'), findsOneWidget);
    expectWhole(tester, '21:00');
    expect(tester.takeException(), isNull);
  });
}
