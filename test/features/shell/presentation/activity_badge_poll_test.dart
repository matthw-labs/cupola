import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/lifecycle/poll_clock.dart';
import 'package:cupola/features/services/presentation/services_decisions.dart';
import 'package:cupola/features/shell/presentation/activity_badge.dart';

void main() {
  late DateTime fakeNow;
  late PollClock clock;
  late int reads;
  late ProviderContainer container;

  setUp(() {
    fakeNow = DateTime(2026, 9, 29, 20);
    clock = PollClock()..now = () => fakeNow;
    reads = 0;
  });

  ProviderContainer containerFor() => ProviderContainer(
    overrides: [
      pollClockProvider.overrideWithValue(clock),
      pendingRequestCountProvider.overrideWith((ref) async {
        reads++;
        return null;
      }),
    ],
  );

  testWidgets('the badge figures are read again every minute while live', (
    tester,
  ) async {
    container = containerFor();
    addTearDown(container.dispose);
    // The shell watches the badge, which watches the count it reads.
    final badge = container.listen(pendingRequestCountProvider, (_, _) {});
    final poll = container.listen(activityBadgePollProvider, (_, _) {});
    addTearDown(badge.close);
    addTearDown(poll.close);
    await tester.pump();
    expect(reads, 1);

    fakeNow = fakeNow.add(const Duration(seconds: 60));
    await tester.pump(const Duration(seconds: 60));
    await tester.pump();
    expect(reads, 2, reason: 'a number left on Discover must not freeze');
  });

  testWidgets('it stands aside when the requests poll has just read', (
    tester,
  ) async {
    container = containerFor();
    addTearDown(container.dispose);
    final badge = container.listen(pendingRequestCountProvider, (_, _) {});
    final poll = container.listen(activityBadgePollProvider, (_, _) {});
    addTearDown(badge.close);
    addTearDown(poll.close);
    await tester.pump();
    expect(reads, 1);

    // The requests poll read 28 seconds before the badge is due.
    fakeNow = fakeNow.add(const Duration(seconds: 32));
    await tester.pump(const Duration(seconds: 32));
    clock.note('activity.requests');
    fakeNow = fakeNow.add(const Duration(seconds: 28));
    await tester.pump(const Duration(seconds: 28));
    await tester.pump();
    expect(reads, 1, reason: 'the same sources are not read twice');
  });

  testWidgets(
    'a just-read Home or Activity live poll does not stand it aside',
    (tester) async {
      container = containerFor();
      addTearDown(container.dispose);
      final badge = container.listen(pendingRequestCountProvider, (_, _) {});
      final poll = container.listen(activityBadgePollProvider, (_, _) {});
      addTearDown(badge.close);
      addTearDown(poll.close);
      await tester.pump();
      expect(reads, 1);

      // Home reads only downloads, sessions and Tracearr, and Activity live
      // only the queue: neither refreshes the decision sources the badge
      // counts, so a tick of either just before the badge is due must not
      // hold the badge back.
      fakeNow = fakeNow.add(const Duration(seconds: 32));
      await tester.pump(const Duration(seconds: 32));
      clock.note('home.live');
      clock.note('activity.live');
      fakeNow = fakeNow.add(const Duration(seconds: 28));
      await tester.pump(const Duration(seconds: 28));
      await tester.pump();
      expect(reads, 2, reason: 'the badge sources are read again on time');
    },
  );

  testWidgets('a read older than the window does not stand the badge aside', (
    tester,
  ) async {
    container = containerFor();
    addTearDown(container.dispose);
    final badge = container.listen(pendingRequestCountProvider, (_, _) {});
    final poll = container.listen(activityBadgePollProvider, (_, _) {});
    addTearDown(badge.close);
    addTearDown(poll.close);
    await tester.pump();

    // The requests read is 36 seconds old when the badge is due: outside it.
    fakeNow = fakeNow.add(const Duration(seconds: 24));
    await tester.pump(const Duration(seconds: 24));
    clock.note('activity.requests');
    fakeNow = fakeNow.add(const Duration(seconds: 36));
    await tester.pump(const Duration(seconds: 36));
    await tester.pump();
    expect(reads, 2);
  });

  testWidgets('a page that is not on screen asks for nothing', (tester) async {
    container = containerFor();
    addTearDown(container.dispose);
    final badge = container.listen(pendingRequestCountProvider, (_, _) {});
    final poll = container.listen(activityBadgePollProvider, (_, _) {});
    addTearDown(badge.close);
    await tester.pump();
    poll.close();
    await tester.pump();

    fakeNow = fakeNow.add(const Duration(minutes: 5));
    await tester.pump(const Duration(minutes: 5));
    expect(reads, 1);
  });
}
