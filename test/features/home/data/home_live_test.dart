import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/providers/navigation_refresh_provider.dart';
import 'package:cupola/features/home/data/home_layout_provider.dart';
import 'package:cupola/features/home/data/home_live.dart';
import 'package:cupola/features/home/data/stack_lights.dart';
import 'package:cupola/features/home/domain/home_module.dart';
import 'package:cupola/features/home/domain/stack_lights.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_provider.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/domain/source_coverage.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/presentation/stream_activity_provider.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_stream.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_live_provider.dart';

import '../../../test_helpers/settings_scope.dart';

class _CountingLive extends TracearrLiveNotifier {
  static int reads = 0;

  @override
  Future<TracearrStreams> build() async {
    reads++;
    return const TracearrStreams(streams: []);
  }
}

/// The Home's live modules, read again every thirty seconds while it is
/// seen, and only those that are on with their services set up.
void main() {
  Future<({ProviderContainer container, int Function() reads})> start({
    List<ServiceKey> configured = const [ServiceKey.radarr],
  }) async {
    var reads = 0;
    final container = ProviderContainer(
      overrides: [
        ...await settingsScopeOverrides(configured: configured),
        servicesQueueProvider.overrideWith((ref) async {
          reads++;
          return (
            items: const <ServiceQueueItem>[],
            coverage: SourceCoverage.none,
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    container.listen(servicesQueueProvider, (_, _) {});
    await container.read(servicesQueueProvider.future);
    return (container: container, reads: () => reads);
  }

  testWidgets('every thirty seconds while watched, the queues again', (
    tester,
  ) async {
    final (:container, :reads) = await start();
    final poll = container.listen(homeLivePollProvider, (_, _) {});

    await tester.pump(homeLiveInterval - const Duration(seconds: 1));
    expect(reads(), 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(reads(), 2);
    await tester.pump(homeLiveInterval);
    await tester.pump();
    expect(reads(), 3);

    // The Home leaves the screen: the watch drops and the timer with it.
    poll.close();
    await tester.pump();
    await tester.pump(homeLiveInterval * 3);
    expect(reads(), 3);
  });

  testWidgets('Downloads switched off, and no media server: no timer', (
    tester,
  ) async {
    final (:container, :reads) = await start();
    container
        .read(homeLayoutProvider.notifier)
        .setOn(HomeModule.downloads, on: false);
    final poll = container.listen(homeLivePollProvider, (_, _) {});
    await tester.pump(homeLiveInterval * 2);
    expect(reads(), 1);
    poll.close();
    // Riverpod disposes on its own scheduler, a moment behind the close.
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a module whose services are not set up asks nothing', (
    tester,
  ) async {
    final (:container, :reads) = await start(configured: const []);
    final poll = container.listen(homeLivePollProvider, (_, _) {});
    await tester.pump(homeLiveInterval * 2);
    expect(reads(), 1);
    poll.close();
    // Riverpod disposes on its own scheduler, a moment behind the close.
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('Tracearr Live on with Now playing off reads Tracearr again and '
      'leaves the media servers alone', (tester) async {
    _CountingLive.reads = 0;
    var jellyfinReads = 0;
    final container = ProviderContainer(
      overrides: [
        ...await settingsScopeOverrides(
          configured: const [ServiceKey.jellyfin, ServiceKey.tracearr],
        ),
        tracearrLiveProvider.overrideWith(_CountingLive.new),
        jellyfinSessionsProvider.overrideWith((ref) async {
          jellyfinReads++;
          return const [];
        }),
      ],
    );
    addTearDown(container.dispose);
    container.listen(tracearrLiveProvider, (_, _) {});
    container.listen(jellyfinSessionsProvider, (_, _) {});
    await container.read(tracearrLiveProvider.future);
    await container.read(jellyfinSessionsProvider.future);
    expect(_CountingLive.reads, 1);
    expect(jellyfinReads, 1);

    container
        .read(homeLayoutProvider.notifier)
        .setOn(HomeModule.nowPlaying, on: false);
    container
        .read(homeLayoutProvider.notifier)
        .setOn(HomeModule.tracearrLive, on: true);
    final poll = container.listen(homeLivePollProvider, (_, _) {});

    await tester.pump(homeLiveInterval);
    await tester.pump();

    // Tracearr's one list again; the media server was not read again for a
    // Now playing module that is not on.
    expect(_CountingLive.reads, 2);
    expect(jellyfinReads, 1);
    poll.close();
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('a queue read longer than the tick is left to answer, and who '
      'is watching is still read', (tester) async {
    // Servers that take the connection and say nothing: a read is two
    // receive deadlines long, as long as the tick, and every tick used to
    // throw it away, so Downloads never left loading (13/10).
    final gate = Completer<void>();
    var queueReads = 0;
    var sessionReads = 0;
    final container = ProviderContainer(
      overrides: [
        ...await settingsScopeOverrides(
          configured: const [ServiceKey.radarr, ServiceKey.jellyfin],
        ),
        servicesQueueProvider.overrideWith((ref) async {
          queueReads++;
          await gate.future;
          return (
            items: const <ServiceQueueItem>[],
            coverage: SourceCoverage.none,
          );
        }),
        streamActivityProvider.overrideWith((ref) async {
          sessionReads++;
          return const <StreamActivityRow>[];
        }),
      ],
    );
    addTearDown(container.dispose);
    container
      ..listen(servicesQueueProvider, (_, _) {})
      ..listen(streamActivityProvider, (_, _) {});
    final poll = container.listen(homeLivePollProvider, (_, _) {});

    await tester.pump(homeLiveInterval * 2);
    await tester.pump(const Duration(milliseconds: 1));
    expect(queueReads, 1);
    expect(sessionReads, 3);
    expect(container.read(servicesQueueProvider).value, isNull);

    // It answers, and stands; the next tick reads it again.
    gate.complete();
    await tester.pump(const Duration(milliseconds: 1));
    expect(container.read(servicesQueueProvider).value, isNotNull);
    await tester.pump(homeLiveInterval);
    await tester.pump(const Duration(milliseconds: 1));
    expect(queueReads, 2);

    poll.close();
    await tester.pump(const Duration(milliseconds: 1));
  });

  group('a server that did not answer', () {
    Future<
      ({
        ProviderContainer container,
        int Function() probes,
        int Function() refreshes,
      })
    >
    recovering({required bool Function() answers}) async {
      var probes = 0;
      final container = ProviderContainer(
        overrides: [
          ...await settingsScopeOverrides(
            configured: const [ServiceKey.radarr],
          ),
          // Radarr is silent in the header until the Home reads it again.
          stackLightsProvider.overrideWith(
            (ref) => stackLightsOf(
              services: const [
                (service: ServiceKey.radarr, probes: [StackProbe.silent]),
              ],
              faults: const [],
            ),
          ),
          instanceSummaryProvider.overrideWith((ref, key) async {
            probes++;
            return ServiceSummary(
              service: key.service,
              status: answers()
                  ? ServiceSummaryStatus.online
                  : ServiceSummaryStatus.offline,
              host: 'nas.lan',
              version: null,
            );
          }),
        ],
      );
      addTearDown(container.dispose);
      return (
        container: container,
        probes: () => probes,
        refreshes: () =>
            container.read(navigationRefreshProvider(NavigationSection.home)),
      );
    }

    testWidgets('is asked again every thirty seconds, and nothing else', (
      tester,
    ) async {
      final (:container, :probes, :refreshes) = await recovering(
        answers: () => false,
      );
      final poll = container.listen(homeRecoveryPollProvider, (_, _) {});

      await tester.pump(homeLiveInterval);
      await tester.pump();
      expect(probes(), 1);
      await tester.pump(homeLiveInterval);
      await tester.pump();
      expect(probes(), 2);
      // Still silent: the Home is not read again for nothing.
      expect(refreshes(), 0);

      poll.close();
      await tester.pump(const Duration(milliseconds: 1));
    });

    testWidgets('answering again reads the whole Home again, once', (
      tester,
    ) async {
      var back = false;
      final (:container, :probes, :refreshes) = await recovering(
        answers: () => back,
      );
      final poll = container.listen(homeRecoveryPollProvider, (_, _) {});

      await tester.pump(homeLiveInterval);
      await tester.pump();
      expect(refreshes(), 0);

      back = true;
      await tester.pump(homeLiveInterval);
      await tester.pump();
      expect(probes(), 2);
      expect(refreshes(), 1);

      poll.close();
      await tester.pump(const Duration(milliseconds: 1));
    });
  });
}
