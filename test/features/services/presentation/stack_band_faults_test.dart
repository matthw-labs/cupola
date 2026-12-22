/// A Stack band says a service is clean only when Needs you holds no fault
/// on it. Seen live: `6 of 6 clean` over Radarr, Sonarr and Lidarr while
/// Needs you said none of them had an indexer watching for new releases.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/home/data/stack_lights.dart';
import 'package:cupola/features/home/domain/stack_lights.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_decisions.dart';
import 'package:cupola/features/services/presentation/services_probe.dart';
import 'package:cupola/features/services/presentation/stack_screen.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/profiles/profiles.dart';

void main() {
  testWidgets('P1: a health check failing on three arrs keeps them out of '
      'the Media band\'s clean count, each named', (tester) async {
    final harness = await ProfileHarness.start(Profiles.p1);
    for (final (id, path) in [
      (WorldIds.radarr, '/api/v3/health'),
      (WorldIds.sonarr, '/api/v3/health'),
      (WorldIds.lidarr, '/api/v1/health'),
    ]) {
      harness.network.on(
        id,
        'GET',
        path,
        (_) => NetworkReply.json([
          {
            'source': 'IndexerRssCheck',
            'type': 'error',
            'message': 'No indexers available with RSS sync enabled',
          },
        ]),
      );
    }
    harness.network.followFakeTime(tester.binding);
    await tester.binding.setSurfaceSize(const Size(430, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: harness.overrides,
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const StackScreen(),
        ),
      ),
    );
    await harness.settle(tester);

    // Drawn a part at a time, each with its dot, so a phone breaks the line
    // only between them. The three that need you are said in one clause, the
    // first named and the rest counted: a band header is not a list. What is
    // not set up is said apart, never as one of the others.
    expect(find.text('2 of 5 clean\u00A0·'), findsOneWidget);
    // The last part of the line has no dot after it.
    expect(find.text('Radarr and 2 others need you'), findsOneWidget);
    expect(find.textContaining('not set up'), findsNothing);

    await harness.unmount(tester);
  });

  testWidgets('P1: a Lidarr that timed out is one service in the header and in '
      'its band, never one that needs you as well', (tester) async {
    final harness = await ProfileHarness.start(Profiles.p1);
    harness.network.followFakeTime(tester.binding);
    await tester.binding.setSurfaceSize(const Size(430, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...harness.overrides,
          // Reached, and silent until the wait ran out.
          instanceSummaryProvider((
            service: ServiceKey.lidarr,
            instanceId: WorldIds.lidarr,
          )).overrideWith(
            (ref) async => const ServiceSummary(
              service: ServiceKey.lidarr,
              host: 'nas.lan',
              version: null,
              status: ServiceSummaryStatus.fault,
              failure: ClassifiedFailure(ServiceFailureReason.timeout),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const StackScreen(),
        ),
      ),
    );
    await harness.settle(tester);

    expect(find.textContaining('Lidarr timed out'), findsOneWidget);
    final header = tester
        .widgetList<Text>(find.textContaining('answering'))
        .map((text) => text.data!)
        .firstWhere((text) => text.contains(' of '));
    expect(header, contains('1 timed out'));
    // The four the bands name, and Lidarr is not a fifth.
    expect(find.textContaining('Radarr and Sonarr need you'), findsOneWidget);
    expect(find.text('qBittorrent needs you'), findsOneWidget);
    expect(find.text('TrueNAS needs you'), findsOneWidget);
    expect(header, contains('4 need you'));

    await harness.unmount(tester);
  });

  testWidgets('P1: Seerr with a problem reported on it and nothing else wrong '
      'keeps its light and adds nothing to the band; Needs you holds it', (
    tester,
  ) async {
    // The world's Seerr holds Anna's one open issue and answers normally.
    final harness = await ProfileHarness.start(Profiles.p1);
    harness.network.followFakeTime(tester.binding);
    await tester.binding.setSurfaceSize(const Size(430, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: harness.overrides,
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const StackScreen(),
        ),
      ),
    );
    await harness.settle(tester);

    expect(find.textContaining('Seerr needs you'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(StackScreen)),
    );
    final decisions = container.read(dashboardDecisionsProvider).decisions;
    // Needs you still holds the card, as a fault.
    expect(
      decisions.where(
        (decision) =>
            decision.kind == DecisionKind.reportedProblems && decision.isFault,
      ),
      hasLength(1),
    );
    // And no service is lit by it.
    expect(faultedServices(decisions), isNot(contains(ServiceKey.seerr)));
    final lights = container.read(stackLightsProvider);
    expect(
      lights.rows.firstWhere((row) => row.service == ServiceKey.seerr).light,
      StackLight.answering,
    );

    await harness.unmount(tester);
  });
}
