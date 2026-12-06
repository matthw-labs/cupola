import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/lifecycle/poll_clock.dart';
import 'package:cupola/features/release_search/presentation/release_search_lifecycle.dart';

const _interval = Duration(seconds: 3);

/// Ticks recorded by the poller under test.
late List<String> ticks;

final _poller = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: 'test.poller',
    interval: _interval,
    onTick: () => ticks.add('tick'),
  );
});

/// A page that polls only while it is the page on screen.
class _GatedPage extends ConsumerWidget {
  const _GatedPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activity = ref.watchWhileLive(context, _poller);
    return Text(
      activity.isLive ? 'live' : 'paused',
      textDirection: TextDirection.ltr,
    );
  }
}

/// The clock every test drives by hand: `tester.pump` advances timers but not
/// [DateTime.now], and the catch-up rule is written in wall-clock terms.
late DateTime now;
late PollClock clock;

Future<void> _pumpPage(
  WidgetTester tester, {
  bool branchActive = true,
  GlobalKey<NavigatorState>? navigatorKey,
  ValueListenable<bool>? covering,
}) async {
  Widget page = const _GatedPage();
  if (covering != null) {
    page = PageCoverageScope(covering: covering, child: page);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [pollClockProvider.overrideWithValue(clock)],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        home: BranchActivityScope(
          isActive: branchActive,
          branchIndex: 0,
          child: page,
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    ticks = [];
    now = DateTime(2026, 8, 25, 12);
    clock = PollClock()..now = () => now;
  });

  /// Advances both clocks together, so the poller's timers and its catch-up
  /// bookkeeping agree on how much time has passed.
  Future<void> elapse(WidgetTester tester, Duration duration) async {
    now = now.add(duration);
    await tester.pump(duration);
  }

  group('gatedPoll cadence', () {
    testWidgets('first tick lands one interval in, then keeps cadence', (
      tester,
    ) async {
      await _pumpPage(tester);
      await tester.pump();
      // Nothing yet: the page just built and loaded its own data.
      expect(ticks, isEmpty);

      await elapse(tester, _interval);
      expect(ticks, hasLength(1));

      await elapse(tester, _interval);
      expect(ticks, hasLength(2));
    });

    testWidgets('onTick may invalidate providers: it never runs inside build', (
      tester,
    ) async {
      // The reason the first tick is deferred to a microtask: invalidating a
      // provider while one is building throws. This is that guarantee, stated as
      // the thing it exists to allow.
      var builds = 0;
      final target = Provider.autoDispose<int>((ref) => ++builds);
      final invalidating = Provider.autoDispose<void>((ref) {
        ref.gatedPoll(
          id: 'test.invalidating',
          interval: _interval,
          onTick: () {
            ticks.add('tick');
            ref.invalidate(target);
          },
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [pollClockProvider.overrideWithValue(clock)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                ref.watch(target);
                ref.watch(invalidating);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      // Far enough past the first due time that a catch-up tick is owed.
      clock.note('test.invalidating');
      now = now.add(_interval * 2);
      await tester.pump(_interval);

      expect(tester.takeException(), isNull);
      expect(ticks, isNotEmpty);
      expect(builds, greaterThan(1), reason: 'the target was invalidated');
    });
  });

  group('gatedPoll catch-up on return', () {
    testWidgets('a short absence does not earn an immediate tick', (
      tester,
    ) async {
      await _pumpPage(tester);
      await elapse(tester, _interval);
      expect(ticks, hasLength(1));

      // Leave after one second of the next three-second interval.
      await elapse(tester, const Duration(seconds: 1));
      await _pumpPage(tester, branchActive: false);
      await tester.pump();
      expect(ticks, hasLength(1));

      // Come straight back: two seconds of the interval are still owed.
      await _pumpPage(tester);
      await tester.pump();
      expect(ticks, hasLength(1), reason: 'not due yet');

      await elapse(tester, const Duration(seconds: 2));
      expect(ticks, hasLength(2), reason: 'due at the remainder');

      await elapse(tester, _interval);
      expect(ticks, hasLength(3), reason: 'then the steady cadence');
    });

    testWidgets('a long absence earns an immediate tick', (tester) async {
      await _pumpPage(tester);
      await elapse(tester, _interval);
      expect(ticks, hasLength(1));

      await _pumpPage(tester, branchActive: false);
      await tester.pump();
      await elapse(tester, const Duration(minutes: 5));
      expect(ticks, hasLength(1));

      await _pumpPage(tester);
      await tester.pump();
      expect(ticks, hasLength(2), reason: 'stale, so refresh at once');
    });
  });

  group('gatedPoll vetoes: the zero-tolerance assertions', () {
    testWidgets('an inactive branch never ticks, however long it waits', (
      tester,
    ) async {
      await _pumpPage(tester, branchActive: false);
      await tester.pump();

      await elapse(tester, _interval * 20);

      expect(ticks, isEmpty);
      expect(find.text('paused'), findsOneWidget);
    });

    testWidgets('a covering route stops the ticks', (tester) async {
      final navigatorKey = GlobalKey<NavigatorState>();
      await _pumpPage(tester, navigatorKey: navigatorKey);
      await elapse(tester, _interval);
      expect(ticks, hasLength(1));

      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const Text('on top')),
      );
      await tester.pumpAndSettle();

      await elapse(tester, _interval * 10);
      expect(ticks, hasLength(1));
    });

    testWidgets('a backgrounded app stops the ticks', (tester) async {
      late WidgetRef capturedRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pollClockProvider.overrideWithValue(clock)],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const _GatedPage();
              },
            ),
          ),
        ),
      );
      await elapse(tester, _interval);
      expect(ticks, hasLength(1));

      capturedRef.read(appInForegroundProvider.notifier).set(false);
      await tester.pump();

      await elapse(tester, _interval * 10);
      expect(ticks, hasLength(1));
    });

    testWidgets('an open Portal stops the ticks', (tester) async {
      final covering = ValueNotifier<bool>(false);
      addTearDown(covering.dispose);

      await _pumpPage(tester, covering: covering);
      await elapse(tester, _interval);
      expect(ticks, hasLength(1));

      covering.value = true;
      await tester.pump();

      await elapse(tester, _interval * 10);
      expect(ticks, hasLength(1));
    });
  });

  group('GatedPollTimer knows when it last got an answer', () {
    GatedPollTimer build() => GatedPollTimer(
      id: 'test.stale',
      interval: const Duration(seconds: 10),
      onTick: () {},
      clock: PollClock(),
    );

    test('a fresh timer is loading, not stale', () {
      // Nothing has answered yet, and a page that has not loaded is loading.
      // Reporting stale here would put a warning band on every cold open.
      final timer = build();
      addTearDown(timer.dispose);

      expect(timer.lastSuccessAt, isNull);
      expect(timer.isStaleAt(DateTime(2026)), isFalse);
    });

    test('a tick is not a success: only an answer is', () {
      // The distinction the whole field exists for. A timer firing means a
      // request went out, which is exactly what stays true when the endpoint
      // has stopped answering: a timer ticking into a dead socket would report
      // itself healthy forever. Only the owner knows the answer arrived.
      final timer = build();
      addTearDown(timer.dispose);

      final at = DateTime(2026, 9, 16, 14, 2);
      timer.noteSuccess(at);
      expect(timer.lastSuccessAt, at);
      expect(
        timer.sinceLastSuccessAt(DateTime(2026, 9, 16, 14, 6)),
        const Duration(minutes: 4),
      );
    });

    test('staleness is relative to the interval, not to a constant', () {
      // "Old" only means something against how often the page expected an
      // answer: a two-second import poll is in trouble after six seconds, a
      // sixty-second dashboard poll is not.
      final timer = build();
      addTearDown(timer.dispose);

      final at = DateTime(2026, 9, 16, 14);
      timer.noteSuccess(at);

      // One missed answer is a slow network.
      expect(timer.isStaleAt(at.add(const Duration(seconds: 20))), isFalse);
      // Three is a pattern.
      expect(timer.isStaleAt(at.add(const Duration(seconds: 45))), isTrue);
    });
  });
}
