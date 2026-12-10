import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/lifecycle/poll_clock.dart';
import 'package:cupola/features/media/presentation/media_sources_provider.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';

import '../../test_helpers/fake_services.dart';

const _copy = (connectionId: 'radarr', movieId: 7);

/// A Radarr that reports one search as running, and counts the asks.
class _Radarr extends FakeRadarrService {
  DateTime? since;
  int asks = 0;

  /// While set, every ask waits on it: a read slower than the poll tick.
  Completer<DateTime?>? gate;

  @override
  Future<DateTime?> searchingSince(int movieId) {
    asks++;
    final gate = this.gate;
    return gate == null ? Future.value(since) : gate.future;
  }
}

void main() {
  testWidgets('re-asks a running search only while the title is on screen', (
    tester,
  ) async {
    final fakeNow = DateTime(2026, 9, 29, 20);
    final clock = PollClock()..now = () => fakeNow;
    final radarr = _Radarr()..since = fakeNow;
    final container = ProviderContainer(
      overrides: [
        pollClockProvider.overrideWithValue(clock),
        radarrServiceForProvider.overrideWith((ref, id) => radarr),
      ],
    );
    addTearDown(container.dispose);

    // The copy panel watching the poll is the title being on screen.
    var onScreen = container.listen(
      mediaRadarrSearchPollProvider(_copy),
      (_, _) {},
    );
    await tester.pump();
    expect(radarr.asks, 1, reason: 'the search is read once');

    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(radarr.asks, 2, reason: 'a running search is re-asked every 4 s');

    // Off screen: the watch goes, and nothing is asked however long it lasts.
    onScreen.close();
    await tester.pump();
    await tester.pump(const Duration(minutes: 2));
    expect(radarr.asks, 2, reason: 'a page off screen asks nothing');

    // Back on screen after a long absence: the search is read at once.
    onScreen = container.listen(
      mediaRadarrSearchPollProvider(_copy),
      (_, _) {},
    );
    await tester.pump();
    expect(radarr.asks, 3, reason: 'the return catches up straight away');
    onScreen.close();
    await tester.pump();
  });

  testWidgets('a tick while a read is still out does not restart it', (
    tester,
  ) async {
    final fakeNow = DateTime(2026, 9, 29, 20);
    final clock = PollClock()..now = () => fakeNow;
    final radarr = _Radarr()
      ..since = fakeNow
      ..gate = Completer<DateTime?>();
    final container = ProviderContainer(
      overrides: [
        pollClockProvider.overrideWithValue(clock),
        radarrServiceForProvider.overrideWith((ref, id) => radarr),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(
      mediaRadarrSearchPollProvider(_copy),
      (_, _) {},
    );
    await tester.pump();
    expect(radarr.asks, 1, reason: 'the search is read once, still out');

    // Two ticks pass while the read is in flight: neither restarts it.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(radarr.asks, 1, reason: 'a tick never discards a read in flight');

    // The read lands, still running: the next tick asks again.
    radarr.gate!.complete(fakeNow);
    radarr.gate = null;
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(radarr.asks, 2, reason: 'the tick after the answer re-asks');
    sub.close();
    await tester.pump();
  });

  testWidgets('a search that has ended stops the poll', (tester) async {
    final fakeNow = DateTime(2026, 9, 29, 20);
    final clock = PollClock()..now = () => fakeNow;
    final radarr = _Radarr()..since = fakeNow;
    final container = ProviderContainer(
      overrides: [
        pollClockProvider.overrideWithValue(clock),
        radarrServiceForProvider.overrideWith((ref, id) => radarr),
      ],
    );
    addTearDown(container.dispose);

    final sub = container.listen(
      mediaRadarrSearchPollProvider(_copy),
      (_, _) {},
    );
    await tester.pump();
    radarr.since = null;
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(radarr.asks, 2);

    await tester.pump(const Duration(seconds: 20));
    expect(radarr.asks, 2, reason: 'nothing is running any more');
    sub.close();
    await tester.pump();
  });
}
