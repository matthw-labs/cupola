import 'dart:async';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/activity/presentation/widgets/import_done_card.dart';
import 'package:cupola/features/import/domain/blocked_import.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/blocked_import_review_page.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/services/domain/in_flight.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/blocked_import_world.dart';
import '../../../test_helpers/semantics_tree.dart';

ProviderContainer _container(
  FakeBlockedImportService fake, {
  List<ServiceQueueItem>? queue,
}) {
  final container = ProviderContainer(
    overrides: blockedImportOverrides(fake, queue: queue),
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('startBlocked', () {
    test("reads each blocked download by the client's id for it", () async {
      final fake = FakeBlockedImportService();
      final container = _container(fake);
      await container
          .read(manualImportFlowProvider.notifier)
          .startBlocked(ServiceKey.sonarr, instanceId: blockedImportConnection);

      expect(fake.reads, hasLength(18));
      expect(fake.reads.first, 'clear-1-1');
      final state = container.read(manualImportFlowProvider);
      expect(state.isLoadingItems, isFalse);
      expect(state.items, hasLength(18));
      final review = state.blocked!;
      expect(review.downloads, hasLength(18));
      expect(review.needYouPaths, hasLength(6));
      expect(review.needYouPaths.first, contains('Laundromat.Tapes.E01'));
      // The twelve the arr would take arrive selected; the six do not.
      expect(state.selectedPaths, hasLength(12));
      expect(
        state.selectedPaths.any((path) => path.contains('Tapes')),
        isFalse,
      );
      // What each clear file replaces, from the series' episode files.
      expect(review.replacing, hasLength(12));
      expect(review.replacing.values.toSet(), {'HDTV-720p'});
    });

    test(
      'only the connection the link names, and only blocked imports',
      () async {
        final fake = FakeBlockedImportService();
        final container = _container(
          fake,
          queue: [
            ...cosmosBlockedQueue().take(2),
            // Another Sonarr's, and a stall on this one: neither is here.
            ...cosmosBlockedQueue(instanceId: 'sonarr-2').skip(2).take(1),
            const ServiceQueueItem(
              service: ServiceKey.sonarr,
              title: 'Stuck',
              progress: 0.4,
              clientLabel: 'qBittorrent',
              fault: InFlightFault.stalled,
              downloadId: 'stuck',
              instanceId: blockedImportConnection,
            ),
          ],
        );
        await container
            .read(manualImportFlowProvider.notifier)
            .startBlocked(
              ServiceKey.sonarr,
              instanceId: blockedImportConnection,
            );

        expect(fake.reads, ['clear-1-1', 'clear-1-2']);
      },
    );

    test(
      "one download that won't list its files takes nobody else's",
      () async {
        final fake = FakeBlockedImportService()..failing.add('tape-3');
        final container = _container(fake);
        await container
            .read(manualImportFlowProvider.notifier)
            .startBlocked(
              ServiceKey.sonarr,
              instanceId: blockedImportConnection,
            );

        final state = container.read(manualImportFlowProvider);
        expect(state.error, isNull);
        expect(state.items, hasLength(17));
        expect(state.blocked!.unread, 1);
      },
    );

    test('an import still running keeps its files out of the Review', () async {
      final fake = FakeBlockedImportService();
      final container = _container(fake);
      final notifier = container.read(manualImportFlowProvider.notifier);
      await notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      await notifier.confirmImport();
      expect(fake.posted, hasLength(12));

      await notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      final state = container.read(manualImportFlowProvider);
      // The twelve are on their way: only the six remain, and the running
      // command stays for Needs you to report.
      expect(state.items, hasLength(6));
      expect(state.selectedPaths, isEmpty);
      expect(state.command?.id, 41);
      expect(state.submittedItems, hasLength(12));
    });
  });

  group('placeEpisode', () {
    test('puts a tape on its episode and into the import', () async {
      final fake = FakeBlockedImportService();
      final container = _container(fake);
      final notifier = container.read(manualImportFlowProvider.notifier);
      await notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      final tape = container
          .read(manualImportFlowProvider)
          .items
          .firstWhere((item) => item.path.contains('Tapes.E03'));

      final error = await notifier.placeEpisode(tape, season: 1, episode: 3);

      expect(error, isNull);
      final state = container.read(manualImportFlowProvider);
      final placed = state.items.firstWhere((item) => item.path == tape.path);
      expect(placed.episodes.single['episodeNumber'], 3);
      expect(placed.isReadyForImportFor(ServiceKey.sonarr), isTrue);
      expect(state.selectedPaths, contains(tape.path));
      // It keeps its place among the six.
      expect(state.blocked!.needYouPaths, contains(tape.path));
    });

    test('says so when the season has no such episode', () async {
      final fake = FakeBlockedImportService();
      final container = _container(fake);
      final notifier = container.read(manualImportFlowProvider.notifier);
      await notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      final tape = container
          .read(manualImportFlowProvider)
          .items
          .firstWhere((item) => item.path.contains('Tapes.E01'));

      expect(
        await notifier.placeEpisode(tape, season: 2, episode: 9),
        'S2 has no E9.',
      );
      expect(
        container.read(manualImportFlowProvider).selectedPaths,
        isNot(contains(tape.path)),
      );
    });
  });

  test('the import is dated by this device, whatever clock the arr '
      'keeps', () async {
    final fake = FakeBlockedImportService();
    final now = DateTime(2026, 10, 9, 21);
    final container = ProviderContainer(
      overrides: [
        ...blockedImportOverrides(fake),
        stallClockProvider.overrideWith(
          (ref) =>
              () => now,
        ),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(manualImportFlowProvider.notifier);
    await notifier.startBlocked(
      ServiceKey.sonarr,
      instanceId: blockedImportConnection,
    );
    await notifier.confirmImport();
    expect(container.read(manualImportFlowProvider).commandEndedAt, isNull);
    expect(container.read(importReportProvider)?.command.isActive, isTrue);

    // Done, by a server whose clock is years behind.
    fake.command = ManualImportCommandStatus.fromJson(const {
      'id': 41,
      'name': 'ManualImport',
      'status': 'completed',
      'ended': '2020-01-01T00:00:00Z',
    });
    await notifier.pollCommand();

    expect(container.read(manualImportFlowProvider).commandEndedAt, now);
    final report = container.read(importReportProvider);
    expect(report, isNotNull);
    expect(report!.endedAt, now);
  });

  test('the import posts each file with its download', () async {
    final fake = FakeBlockedImportService();
    final container = _container(fake);
    final notifier = container.read(manualImportFlowProvider.notifier);
    await notifier.startBlocked(
      ServiceKey.sonarr,
      instanceId: blockedImportConnection,
    );
    await notifier.confirmImport();

    final posted = fake.posted!;
    expect(posted, hasLength(12));
    expect(posted.first.downloadId, 'clear-1-1');
    expect(
      posted.first.toCommandFileJson(ServiceKey.sonarr)['downloadId'],
      'clear-1-1',
    );
  });

  group('the read of the Review: progress and cancel', () {
    test('the count of downloads read rises as each one answers', () async {
      final fake = FakeBlockedImportService()
        ..holds[cosmosDownloadId(1, 2)] = Completer<void>()
        ..holds[cosmosDownloadId(1, 3)] = Completer<void>();
      final container = _container(
        fake,
        queue: cosmosBlockedQueue().take(3).toList(),
      );
      final notifier = container.read(manualImportFlowProvider.notifier);
      final run = notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      await pumpEventQueue();

      var review = container.read(manualImportFlowProvider).blocked!;
      expect(review.readTotal, 3);
      expect(review.readDone, 1);

      fake.holds[cosmosDownloadId(1, 2)]!.complete();
      await pumpEventQueue();
      expect(container.read(manualImportFlowProvider).blocked!.readDone, 2);

      fake.holds[cosmosDownloadId(1, 3)]!.complete();
      await run;
      review = container.read(manualImportFlowProvider).blocked!;
      expect(review.readTotal, 3);
      expect(review.readDone, 3);
    });

    test(
      'cancelling ends the reads without an error and stops the page',
      () async {
        final fake = FakeBlockedImportService()
          ..holds[cosmosDownloadId(1, 2)] = Completer<void>();
        final container = _container(
          fake,
          queue: cosmosBlockedQueue().take(2).toList(),
        );
        final notifier = container.read(manualImportFlowProvider.notifier);
        final run = notifier.startBlocked(
          ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        );
        await pumpEventQueue();
        expect(container.read(manualImportFlowProvider).isLoadingItems, isTrue);

        notifier.cancelBlockedRead();
        // The held read ends with the cancel, not with an answer: the run
        // completes although the completer never does.
        await run;

        final state = container.read(manualImportFlowProvider);
        expect(state.isLoadingItems, isFalse);
        expect(state.error, isNull);
        expect(state.items, isEmpty);
        expect(state.blocked!.readDone, 1);
      },
    );

    test('a read that answers after the cancel changes nothing', () async {
      final fake = _StubbornBlockedImportService();
      final container = _container(
        fake,
        queue: cosmosBlockedQueue().take(2).toList(),
      );
      final notifier = container.read(manualImportFlowProvider.notifier);
      final run = notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      await pumpEventQueue();

      notifier.cancelBlockedRead();
      fake.gate.complete();
      await run;

      final state = container.read(manualImportFlowProvider);
      expect(state.isLoadingItems, isFalse);
      expect(state.error, isNull);
      expect(state.items, isEmpty);
      expect(state.selectedPaths, isEmpty);
      expect(state.blocked!.readDone, 0);
    });

    test('a folder scan started during the read cancels its requests', () async {
      final fake = FakeBlockedImportService()
        ..holds[cosmosDownloadId(1, 2)] = Completer<void>();
      final container = _container(
        fake,
        queue: cosmosBlockedQueue().take(2).toList(),
      );
      final notifier = container.read(manualImportFlowProvider.notifier);
      final run = notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      await pumpEventQueue();

      // The folder scan ends the Review's read: its held request is cancelled,
      // so the run completes although the completer never does.
      unawaited(
        notifier.start(
          ServiceKey.sonarr,
          instanceId: blockedImportConnection,
          initialPath: '/downloads/cosmos',
        ),
      );
      await run;
      expect(container.read(manualImportFlowProvider).items, isEmpty);
    });

    test('cancelling when nothing is read does nothing', () async {
      final fake = FakeBlockedImportService();
      final container = _container(fake);
      final notifier = container.read(manualImportFlowProvider.notifier);

      notifier.cancelBlockedRead();
      expect(container.read(manualImportFlowProvider).blocked, isNull);

      await notifier.startBlocked(
        ServiceKey.sonarr,
        instanceId: blockedImportConnection,
      );
      notifier.cancelBlockedRead();
      final state = container.read(manualImportFlowProvider);
      expect(state.items, hasLength(18));
      expect(state.blocked!.readDone, 18);
    });
  });

  group('the page while it reads', () {
    /// The Review of the first [total] downloads, [done] of them answered and
    /// the rest held.
    Future<ProviderContainer> pumpReading(
      WidgetTester tester, {
      required int total,
      required int done,
    }) async {
      final fake = FakeBlockedImportService();
      final queue = cosmosBlockedQueue().take(total).toList();
      for (final item in queue.skip(done)) {
        fake.holds[item.downloadId!] = Completer<void>();
      }
      final container = ProviderContainer(
        overrides: blockedImportOverrides(fake, queue: queue),
      );
      addTearDown(container.dispose);
      final router = GoRouter(
        initialLocation: '/review',
        routes: [
          GoRoute(
            path: '/review',
            builder: (_, _) => const BlockedImportReviewPage(
              service: ServiceKey.sonarr,
              instanceId: blockedImportConnection,
            ),
          ),
          GoRoute(
            path: ServiceRoutes.activityNeedsYou,
            builder: (_, _) => const Text('Needs you'),
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.darkTheme(),
            routerConfig: router,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      return container;
    }

    testWidgets(
      'the sentence and Cancel at once, the clock from three seconds',
      (tester) async {
        await pumpReading(tester, total: 5, done: 0);

        expect(find.text('Reading the files of 5 downloads…'), findsOneWidget);
        expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);
        expect(find.text('0 of 5 read'), findsOneWidget);
        expect(find.text('0:00'), findsNothing);

        await _elapse(tester, 2);
        expect(find.textContaining('0:02'), findsNothing);

        await _elapse(tester, 1);
        expect(find.textContaining('0:03'), findsOneWidget);
      },
    );

    testWidgets('the explanation only from ten seconds on', (tester) async {
      await pumpReading(tester, total: 5, done: 0);
      final note = blockedReadingNote(ServiceKey.sonarr);

      await _elapse(tester, 9);
      expect(find.text(note), findsNothing);

      await _elapse(tester, 1);
      expect(find.text(note), findsOneWidget);
    });

    testWidgets('the count of files read beneath the sentence', (tester) async {
      await pumpReading(tester, total: 5, done: 3);

      expect(find.text('3 of 5 read'), findsOneWidget);
      expect(find.text('0 of 5 read'), findsNothing);
    });

    testWidgets('no count for a single download', (tester) async {
      await pumpReading(tester, total: 1, done: 0);

      expect(find.text('Reading the files of 1 download…'), findsOneWidget);
      expect(find.textContaining(' read'), findsNothing);
    });

    testWidgets('a screen reader hears one sentence for the whole wait', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpReading(tester, total: 5, done: 3);
      await _elapse(tester, 12);

      expect(
        find.bySemanticsLabel(
          blockedReadingSpoken(
            total: 5,
            done: 3,
            seconds: 12,
            service: ServiceKey.sonarr,
          ),
        ),
        findsOneWidget,
      );
      expect(unnamedTappables(tester), isEmpty);
      handle.dispose();
    });

    testWidgets('the page never draws its empty state after Cancel', (
      tester,
    ) async {
      await pumpReading(tester, total: 5, done: 2);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.textContaining('Nothing'), findsNothing);
      }
      await tester.pumpAndSettle();
      expect(find.textContaining('Nothing'), findsNothing);
    });

    testWidgets('Cancel stops the read and leaves the page', (tester) async {
      final container = await pumpReading(tester, total: 5, done: 2);

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Needs you'), findsOneWidget);
      expect(find.byType(BlockedImportReviewPage), findsNothing);
      final state = container.read(manualImportFlowProvider);
      expect(state.isLoadingItems, isFalse);
      expect(state.error, isNull);
    });

    testWidgets('leaving the page while reading disposes its clock', (
      tester,
    ) async {
      await pumpReading(tester, total: 5, done: 0);
      await _elapse(tester, 4);

      // A clock left running here would fail the test at its end.
      await tester.pumpWidget(const SizedBox());
      await _elapse(tester, 5);
    });
  });
}

/// [seconds] of the page's clock, a second at a time, as the device runs it.
Future<void> _elapse(WidgetTester tester, int seconds) async {
  for (var second = 0; second < seconds; second++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

/// A Sonarr whose held reads ignore the cancel and answer when [gate]
/// completes, as a server does that was asked before the cancel.
class _StubbornBlockedImportService extends FakeBlockedImportService {
  final gate = Completer<void>();

  @override
  Future<List<ManualImportItem>> getDownloadImportItems({
    required String downloadId,
    CancelToken? cancelToken,
  }) async {
    await gate.future;
    return super.getDownloadImportItems(downloadId: downloadId);
  }
}
