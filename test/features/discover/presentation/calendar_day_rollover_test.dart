import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';

void main() {
  testWidgets('the calendar day rolls over at midnight while it is watched', (
    tester,
  ) async {
    var now = DateTime(2026, 9, 29, 23, 58);
    final container = ProviderContainer(
      overrides: [calendarClockProvider.overrideWithValue(() => now)],
    );
    addTearDown(container.dispose);

    final days = <DateTime>[];
    final sub = container.listen(
      calendarDayProvider,
      (_, next) => days.add(next),
      fireImmediately: true,
    );
    addTearDown(sub.close);
    expect(days, [DateTime(2026, 9, 29)]);

    // Two minutes on, the clock has crossed midnight: the window moves.
    now = DateTime(2026, 9, 30, 0, 0, 5);
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(days, [DateTime(2026, 9, 29), DateTime(2026, 9, 30)]);
  });

  testWidgets('a minute tick within the same day does not move the window', (
    tester,
  ) async {
    var now = DateTime(2026, 9, 29, 10);
    final container = ProviderContainer(
      overrides: [calendarClockProvider.overrideWithValue(() => now)],
    );
    addTearDown(container.dispose);

    final days = <DateTime>[];
    final sub = container.listen(
      calendarDayProvider,
      (_, next) => days.add(next),
      fireImmediately: true,
    );
    addTearDown(sub.close);

    now = now.add(const Duration(minutes: 3));
    await tester.pump(const Duration(minutes: 3));
    expect(days, [
      DateTime(2026, 9, 29),
    ], reason: 'dependents are notified only when the day changes');
  });
}
