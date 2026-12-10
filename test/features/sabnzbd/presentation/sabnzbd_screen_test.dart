import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/status/read_age.dart';
import 'package:cupola/core/status/read_clock.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/core/widgets/fault_band.dart';
import 'package:cupola/core/widgets/not_configured_placeholder.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/service_offline_state.dart';
import 'package:cupola/features/sabnzbd/data/sabnzbd_client.dart';
import 'package:cupola/features/sabnzbd/domain/models/sabnzbd_models.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_screen.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/settings_scope.dart';

final _configured = settingsWith(
  sabnzbdUrl: 'http://sab.local:8080',
  sabnzbdApiKey: 'key',
);

SabnzbdQueue _queue({
  bool paused = false,
  List<SabnzbdQueueSlot> slots = const [],
  int? reportedSlots,
}) => SabnzbdQueue(
  paused: paused,
  status: paused ? 'Paused' : 'Downloading',
  kbPerSec: 2048,
  mbLeft: 1500,
  mb: 3000,
  timeLeft: '0:12:30',
  slots: slots,
  reportedSlots: reportedSlots,
);

SabnzbdQueueSlot _slot({
  double mbLeft = 1024,
  double? mb,
  String id = '1',
  String filename = 'Dune.Part.Two.2024.2160p',
  String status = 'Downloading',
}) => SabnzbdQueueSlot(
  nzoId: 'SABnzbd_nzo_$id',
  filename: filename,
  status: status,
  percentage: 50,
  category: 'movies',
  timeLeft: '0:12:30',
  mbLeft: mbLeft,
  mb: mb,
);

/// Records the `limit` every queue request asked for.
class _RecordingSabnzbd implements SabnzbdClient {
  final limits = <int>[];

  @override
  Future<SabnzbdQueue> getQueue({int limit = 50}) async {
    limits.add(limit);
    return _queue();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A SABnzbd that answers the queue with a fixed one.
class _ListingSabnzbd implements SabnzbdClient {
  _ListingSabnzbd(this.queue);

  final SabnzbdQueue queue;

  @override
  Future<SabnzbdQueue> getQueue({int limit = 50}) async => queue;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records what a bulk selection asked SABnzbd to do, one call per verb.
class _BulkSabnzbd implements SabnzbdClient {
  final paused = <List<String>>[];
  final resumed = <List<String>>[];
  final deleted = <({List<String> ids, bool deleteFiles})>[];
  List<String>? deleteResult;

  @override
  Future<List<String>> pauseJobs(List<String> nzoIds) async {
    paused.add(nzoIds);
    return nzoIds;
  }

  @override
  Future<List<String>> resumeJobs(List<String> nzoIds) async {
    resumed.add(nzoIds);
    return nzoIds;
  }

  @override
  Future<List<String>> deleteJobs(
    List<String> nzoIds, {
    bool deleteFiles = false,
  }) async {
    deleted.add((ids: nzoIds, deleteFiles: deleteFiles));
    return deleteResult ?? nzoIds;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records what a job delete asked SABnzbd to do.
class _DeletingSabnzbd implements SabnzbdClient {
  final deletes = <({String id, bool deleteFiles})>[];

  @override
  Future<void> deleteJob(String nzoId, {bool deleteFiles = false}) async {
    deletes.add((id: nzoId, deleteFiles: deleteFiles));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String? _queueSubtitle(WidgetTester tester) => tester
    .widget<SectionHeader>(
      find.byWidgetPredicate((w) => w is SectionHeader && w.title == 'Queue'),
    )
    .subtitle;

/// The dashboard's ambient dependencies, stubbed so the screen under test is
/// the only thing doing any work.
List<Override> _ambient() => [
  serviceSummaryProvider.overrideWith(
    (ref, service) async => ServiceSummary(
      service: service,
      status: ServiceSummaryStatus.online,
      host: 'sab.local:8080',
      version: '4.2.0',
    ),
  ),
  serviceKpiProvider.overrideWith((ref, service) async => const <ServiceKpi>[]),
  sabnzbdHistoryProvider.overrideWith(
    (ref) async => const <SabnzbdHistorySlot>[],
  ),
];

void main() {
  testWidgets('the queue reads itself again every three seconds while it is '
      'on screen', (tester) async {
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => _configured),
          ..._ambient(),
          sabnzbdQueueProvider.overrideWith((ref) async {
            reads++;
            return _queue(paused: false);
          }),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
        child: const MaterialApp(home: SabnzbdScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final first = reads;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(reads, greaterThan(first));
    // Leaving the page drops the watch, and the timer with it.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    final after = reads;
    await tester.pump(const Duration(seconds: 6));
    expect(reads, after);
  });

  testWidgets('an unconfigured SABnzbd renders the shared placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: const MaterialApp(home: SabnzbdScreen()),
      ),
    );

    // The private copy this replaced was one of four near-identical cards; the
    // shared widget is the state's single home.
    expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
  });

  testWidgets('the pause toggle is inert until the queue state is known', (
    tester,
  ) async {
    // Regression: `queueAsync.asData?.value.paused ?? false` meant an
    // already-paused queue rendered "Pause all" for the whole first load, and a
    // tap in that window sent pause() to a queue that was already paused.
    final gate = Completer<SabnzbdQueue>();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => _configured),
          ..._ambient(),
          sabnzbdQueueProvider.overrideWith((ref) => gate.future),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
        child: const MaterialApp(home: SabnzbdScreen()),
      ),
    );
    await tester.pump();

    final options = find.byType(PopupMenuButton<bool>);
    expect(tester.widget<PopupMenuButton<bool>>(options).enabled, isFalse);

    // Once the queue answers, the toggle tells the truth and becomes live.
    gate.complete(_queue(paused: true));
    await tester.pumpAndSettle();

    expect(tester.widget<PopupMenuButton<bool>>(options).enabled, isTrue);
    await tester.tap(options);
    await tester.pumpAndSettle();
    expect(find.text('Resume all'), findsOneWidget);
  });

  testWidgets('a queue row states how big the job is, not only what is left', (
    tester,
  ) async {
    // The gap this row carried: `1.0 GB` on its own reads identically on a
    // download a third of the way in and on one about to finish, and it did
    // not even say it was a remainder. `mode=queue` returns `mb` on every slot
    // beside `mbleft`, so the second figure was a parse away.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => _configured),
          ..._ambient(),
          sabnzbdQueueProvider.overrideWith(
            (ref) async => _queue(slots: [_slot(mbLeft: 1024, mb: 4096)]),
          ),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
        child: const MaterialApp(home: SabnzbdScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Downloading\u00A0· 12\u00A0min\u00A0· 1.0\u00A0GB left of 4.0\u00A0GB',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a job someone paused reads the app\'s word, Stopped', (
    tester,
  ) async {
    // SABnzbd says `Paused`, a word the brand book bans: the app's word for a
    // job stopped on purpose is `Stopped`, as the Overview and NZBGet say.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => _configured),
          ..._ambient(),
          sabnzbdQueueProvider.overrideWith(
            (ref) async => _queue(
              slots: [_slot(mbLeft: 1024, mb: 4096, status: 'Paused')],
            ),
          ),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
        child: const MaterialApp(home: SabnzbdScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Paused'), findsNothing);
    expect(
      find.text(
        'Stopped\u00A0· 12\u00A0min\u00A0· 1.0\u00A0GB left of 4.0\u00A0GB',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a failed job with no reason is amber, labelled Failed, under '
      'Needs you', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => _configured),
          ..._ambient(),
          sabnzbdQueueProvider.overrideWith(
            (ref) async =>
                _queue(slots: [_slot(mbLeft: 0, mb: 4096, status: 'Failed')]),
          ),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
        child: const MaterialApp(home: SabnzbdScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (w) => w is SectionHeader && w.title == 'Needs you',
      ),
      findsOneWidget,
    );
    final tile = tester.widget<DownloadQueueTile>(
      find.byWidgetPredicate(
        (w) => w is DownloadQueueTile && w.statusLabel == 'Failed',
      ),
    );
    expect(tile.statusTone, StatusTone.warning);
  });

  testWidgets('a slot with no total drops the clause instead of faking it', (
    tester,
  ) async {
    // Never `of 0 B`, never a dash mid-sentence. A server that did not answer
    // leaves the row saying exactly what it does know.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentSettingsProvider.overrideWith((ref) => _configured),
          ..._ambient(),
          sabnzbdQueueProvider.overrideWith(
            (ref) async => _queue(slots: [_slot(mbLeft: 1024)]),
          ),
          sabnzbdCategoriesProvider.overrideWith(
            (ref) async => const <String>[],
          ),
        ],
        child: const MaterialApp(home: SabnzbdScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Downloading\u00A0· 12\u00A0min\u00A0· 1.0\u00A0GB left'),
      findsOneWidget,
    );
    expect(find.textContaining('of 0\u00A0B'), findsNothing);
    expect(find.textContaining('—'), findsNothing);
  });

  // OPS-02. The Queue tab drew `take(5)` slots with no count and no way to
  // reach the rest, over a provider that itself asked for a 50-slot page.
  group('the Queue tab is the whole queue', () {
    test('the queue provider asks SABnzbd for every job, not a page', () async {
      final client = _RecordingSabnzbd();
      final container = ProviderContainer(
        overrides: [
          // The queue provider resolves which connection it reads for the read
          // clock, so a container that runs it needs settings.
          currentSettingsProvider.overrideWith((ref) => _configured),
          sabnzbdClientProvider.overrideWithValue(client),
        ],
      );
      addTearDown(container.dispose);

      await container.read(sabnzbdQueueProvider.future);

      // SABnzbd's `queue_info` admits every job when `limit` is zero.
      expect(client.limits, [SabnzbdClient.wholeQueue]);
      expect(SabnzbdClient.wholeQueue, 0);
    });

    test('the header count reads the server, and never passes off a page', () {
      expect(sabnzbdQueueCountLabel(null), isNull);
      expect(sabnzbdQueueCountLabel(_queue()), '0 jobs');
      expect(sabnzbdQueueCountLabel(_queue(slots: [_slot()])), '1 job');
      expect(
        sabnzbdQueueCountLabel(
          _queue(
            slots: [
              _slot(),
              _slot(id: '2'),
            ],
            reportedSlots: 2,
          ),
        ),
        '2 jobs',
      );
      // A server that sent fewer slots than it counted is drawn as what it is.
      expect(
        sabnzbdQueueCountLabel(_queue(slots: [_slot()], reportedSlots: 12)),
        '1 of 12 jobs shown',
      );
    });

    testWidgets('every job is a reachable row, and the header counts them', (
      tester,
    ) async {
      final slots = [
        for (var i = 1; i <= 8; i++) _slot(id: '$i', filename: 'Job.$i'),
      ];
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            ..._ambient(),
            sabnzbdQueueProvider.overrideWith(
              (ref) async => _queue(slots: slots, reportedSlots: 8),
            ),
            sabnzbdCategoriesProvider.overrideWith(
              (ref) async => const <String>[],
            ),
          ],
          child: const MaterialApp(home: SabnzbdScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(_queueSubtitle(tester), '8 jobs');
      final list = find.byType(Scrollable).first;
      // The sixth to eighth jobs are the rows the old cap cut off.
      for (final name in ['Job.6', 'Job.7', 'Job.8']) {
        await tester.scrollUntilVisible(find.text(name), 200, scrollable: list);
        expect(find.text(name), findsOneWidget);
      }
    });

    testWidgets('a queue still loading states no count, never zero', (
      tester,
    ) async {
      final gate = Completer<SabnzbdQueue>();
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            ..._ambient(),
            sabnzbdQueueProvider.overrideWith((ref) => gate.future),
            sabnzbdCategoriesProvider.overrideWith(
              (ref) async => const <String>[],
            ),
          ],
          child: const MaterialApp(home: SabnzbdScreen()),
        ),
      );
      await tester.pump();

      expect(_queueSubtitle(tester), isNull);
      expect(find.textContaining('0 jobs'), findsNothing);

      gate.complete(_queue());
      await tester.pumpAndSettle();
      expect(_queueSubtitle(tester), '0 jobs');
    });

    testWidgets('the capped history block is gone from the Queue tab', (
      tester,
    ) async {
      // It was a ten-row copy of the History tab, capped without saying so.
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            ..._ambient(),
            sabnzbdQueueProvider.overrideWith((ref) async => _queue()),
            sabnzbdCategoriesProvider.overrideWith(
              (ref) async => const <String>[],
            ),
          ],
          child: const MaterialApp(home: SabnzbdScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is SectionHeader && w.title == 'History',
        ),
        findsNothing,
      );
    });
  });

  group('a probe that fails', () {
    List<Override> silent() => [
      serviceSummaryProvider.overrideWith(
        (ref, service) async => ServiceSummary(
          service: service,
          status: ServiceSummaryStatus.offline,
          host: 'sab.local:8080',
          version: null,
        ),
      ),
      serviceKpiProvider.overrideWith(
        (ref, service) async => const <ServiceKpi>[],
      ),
      sabnzbdHistoryProvider.overrideWith(
        (ref) async => const <SabnzbdHistorySlot>[],
      ),
      sabnzbdCategoriesProvider.overrideWith((ref) async => const <String>[]),
    ];

    testWidgets('over a queue already read is a band, and the queue stays', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            ...silent(),
            sabnzbdQueueProvider.overrideWith(
              (ref) async => _queue(slots: [_slot(filename: 'Job.1')]),
            ),
          ],
          child: const MaterialApp(home: SabnzbdScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FaultBand), findsOneWidget);
      expect(find.byType(ServiceOfflineState), findsNothing);
      expect(find.text('Job.1'), findsOneWidget);
    });

    // The rows kept under the band used to go on printing what is left as if
    // it were counting down; they say how old the read is instead.
    group('a queue read before the failure', () {
      final readAt = DateTime(2026, 10, 12, 9);
      final key = queueReadKey(
        ServiceKey.sabnzbd,
        _configured.primaryOf(ServiceKey.sabnzbd)!.id,
      );
      const eta = '12\u00A0min';
      final probeDown = StateProvider<bool>((ref) => false);
      late DateTime now;

      Future<ProviderContainer> pumpScreen(
        WidgetTester tester, {
        required bool recorded,
      }) async {
        now = readAt;
        final queue = _queue(slots: [_slot(mb: 4096)]);
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              currentSettingsProvider.overrideWith((ref) => _configured),
              readClockProvider.overrideWithValue(ReadClock(now: () => now)),
              // This group fails the probe and keeps the list: the live poll would
              // read the list again past the failure.
              sabnzbdPollingProvider.overrideWith((ref) {}),
              // A queue that came through the provider that notes it, or one
              // handed in whole, which nothing recorded.
              if (recorded)
                sabnzbdClientProvider.overrideWithValue(_ListingSabnzbd(queue))
              else
                sabnzbdQueueProvider.overrideWith((ref) async => queue),
              serviceSummaryProvider.overrideWith((ref, service) async {
                final down = ref.watch(probeDown);
                return ServiceSummary(
                  service: service,
                  status: down
                      ? ServiceSummaryStatus.offline
                      : ServiceSummaryStatus.online,
                  host: 'sab.local:8080',
                  version: down ? null : '4.2.0',
                );
              }),
              serviceKpiProvider.overrideWith(
                (ref, service) async => const <ServiceKpi>[],
              ),
              sabnzbdHistoryProvider.overrideWith(
                (ref) async => const <SabnzbdHistorySlot>[],
              ),
              sabnzbdCategoriesProvider.overrideWith(
                (ref) async => const <String>[],
              ),
            ],
            child: const MaterialApp(home: SabnzbdScreen()),
          ),
        );
        await tester.pumpAndSettle();
        return ProviderScope.containerOf(
          tester.element(find.byType(SabnzbdScreen)),
        );
      }

      testWidgets('says how old it is where the figures stopped counting', (
        tester,
      ) async {
        final container = await pumpScreen(tester, recorded: true);

        // Healthy: the row counts down, says nothing of its age, and the page
        // has no clock running.
        expect(find.textContaining(eta), findsOneWidget);
        expect(find.textContaining('as of'), findsNothing);
        expect(container.exists(minuteNowProvider), isFalse);
        expect(
          container.read(readClockProvider).at(key),
          readAt,
          reason: 'the queue was noted when it came back',
        );

        // The probe fails with the queue retained: the band goes up and the
        // row trades its countdown for the age of what it last read.
        now = readAt.add(const Duration(minutes: 6));
        container.read(probeDown.notifier).state = true;
        await tester.pumpAndSettle();
        expect(find.byType(FaultBand), findsOneWidget);
        expect(find.text('Dune.Part.Two.2024.2160p'), findsOneWidget);
        expect(find.textContaining(eta), findsNothing);
        // The state stays: it is still what SABnzbd last said.
        expect(
          find.text('Downloading\u00A0· as of 6\u00A0min ago'),
          findsOneWidget,
        );

        // And the age moves with the minutes.
        now = now.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
        expect(
          find.text('Downloading\u00A0· as of 7\u00A0min ago'),
          findsOneWidget,
        );

        // Back: the countdown returns, the age goes, and so does the clock.
        container.read(probeDown.notifier).state = false;
        await tester.pumpAndSettle();
        expect(find.byType(FaultBand), findsNothing);
        expect(find.textContaining(eta), findsOneWidget);
        expect(find.textContaining('as of'), findsNothing);
        // The disposal the dropped watch scheduled runs a frame later.
        await tester.pump(const Duration(milliseconds: 1));
        await tester.pump(const Duration(milliseconds: 1));
        expect(container.exists(minuteNowProvider), isFalse);
      });

      testWidgets('says nothing of the age of a read nobody recorded', (
        tester,
      ) async {
        final container = await pumpScreen(tester, recorded: false);
        container.read(probeDown.notifier).state = true;
        await tester.pumpAndSettle();

        expect(find.byType(FaultBand), findsOneWidget);
        expect(find.textContaining(eta), findsOneWidget);
        expect(find.textContaining('as of'), findsNothing);
      });
    });

    testWidgets('with nothing read yet is the whole page', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            ...silent(),
            sabnzbdQueueProvider.overrideWith(
              (ref) async => throw Exception('connection refused'),
            ),
          ],
          child: const MaterialApp(home: SabnzbdScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ServiceOfflineState), findsOneWidget);
      expect(find.byType(FaultBand), findsNothing);
    });
  });

  group('deleting a job', () {
    Future<_DeletingSabnzbd> pumpAndOpen(WidgetTester tester) async {
      final client = _DeletingSabnzbd();
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            ..._ambient(),
            sabnzbdClientProvider.overrideWith((ref) => client),
            sabnzbdQueueProvider.overrideWith(
              (ref) async => _queue(slots: [_slot()]),
            ),
            sabnzbdCategoriesProvider.overrideWith(
              (ref) async => const <String>[],
            ),
          ],
          child: const MaterialApp(home: SabnzbdScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message ?? '').startsWith('Actions for '),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove job'));
      await tester.pumpAndSettle();
      return client;
    }

    testWidgets('asks first, and Cancel sends nothing', (tester) async {
      // It fired on the menu tap, one row below Pause, and "Removed" was
      // the only word about it.
      final client = await pumpAndOpen(tester);

      expect(find.text('Remove this job?'), findsOneWidget);
      expect(
        find.textContaining(
          'Dune.Part.Two.2024.2160p leaves the SABnzbd queue',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(client.deletes, isEmpty);
      expect(find.text('Removed'), findsNothing);
    });

    testWidgets('keeps the downloaded files unless asked to delete them', (
      tester,
    ) async {
      final client = await pumpAndOpen(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Remove job'));
      await tester.pumpAndSettle();

      expect(client.deletes, [(id: 'SABnzbd_nzo_1', deleteFiles: false)]);
      expect(find.text('Removed'), findsOneWidget);
    });

    testWidgets('the files go only when the box is ticked', (tester) async {
      final client = await pumpAndOpen(tester);
      await tester.tap(find.text('Also delete downloaded files'));
      await tester.pumpAndSettle();
      // Ticking the box rewrites the verb, so the button says what goes.
      expect(find.widgetWithText(FilledButton, 'Remove job'), findsNothing);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Remove job and files'),
      );
      await tester.pumpAndSettle();

      expect(client.deletes, [(id: 'SABnzbd_nzo_1', deleteFiles: true)]);
      expect(find.text('Removed and files deleted'), findsOneWidget);
    });
  });

  group('selecting jobs', () {
    Future<_BulkSabnzbd> pumpWithTwoJobs(WidgetTester tester) async {
      // Both rows on screen at once: the list is lazy, so a row below the
      // fold is not in the tree to long-press or tap.
      tester.view.physicalSize = const Size(1170, 3600);
      tester.view.devicePixelRatio = 3;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final client = _BulkSabnzbd();
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            ..._ambient(),
            sabnzbdClientProvider.overrideWith((ref) => client),
            sabnzbdQueueProvider.overrideWith(
              (ref) async => _queue(
                slots: [
                  _slot(id: '1', filename: 'Job.one'),
                  _slot(id: '2', filename: 'Job.two'),
                ],
              ),
            ),
            sabnzbdCategoriesProvider.overrideWith(
              (ref) async => const <String>[],
            ),
          ],
          child: const MaterialApp(home: SabnzbdScreen()),
        ),
      );
      await tester.pumpAndSettle();
      return client;
    }

    Future<void> selectTwo(WidgetTester tester) async {
      final tiles = find.byType(DownloadQueueTile);
      await tester.longPress(tiles.at(0));
      await tester.pump();
      await tester.tap(tiles.at(1));
      await tester.pump();
    }

    testWidgets('a long press starts a selection the bar then acts on as '
        'one set', (tester) async {
      final client = await pumpWithTwoJobs(tester);
      await selectTwo(tester);

      expect(find.text('2 selected'), findsOneWidget);
      // While selecting, a row's own menu steps aside.
      expect(
        find.byWidgetPredicate(
          (w) => w is Tooltip && (w.message ?? '').startsWith('Actions for '),
        ),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('sabnzbd-selection-stop')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(client.paused, [
        ['SABnzbd_nzo_1', 'SABnzbd_nzo_2'],
      ]);
      expect(find.text('Jobs stopped'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sabnzbd-selection-resume')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(client.resumed, [
        ['SABnzbd_nzo_1', 'SABnzbd_nzo_2'],
      ]);
    });

    testWidgets('removing the selection asks first, carries the files '
        'choice, and clears on success', (tester) async {
      final client = await pumpWithTwoJobs(tester);
      await selectTwo(tester);

      await tester.tap(find.byKey(const ValueKey('sabnzbd-selection-remove')));
      await tester.pumpAndSettle();

      expect(find.text('Remove 2 jobs?'), findsOneWidget);
      await tester.tap(find.text('Also delete downloaded files'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Remove jobs'), findsNothing);
      await tester.tap(
        find.widgetWithText(FilledButton, 'Remove jobs and files'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(client.deleted, hasLength(1));
      expect(client.deleted.single.ids, ['SABnzbd_nzo_1', 'SABnzbd_nzo_2']);
      expect(client.deleted.single.deleteFiles, isTrue);
      expect(find.text('2 selected'), findsNothing);
    });

    testWidgets('a partial remove says so and keeps the jobs it did not '
        'reach selected', (tester) async {
      final client = await pumpWithTwoJobs(tester);
      client.deleteResult = ['SABnzbd_nzo_1'];
      await selectTwo(tester);

      await tester.tap(find.byKey(const ValueKey('sabnzbd-selection-remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove jobs'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Removed 1 of 2 jobs'), findsOneWidget);
      expect(find.text('Removed'), findsNothing);
      expect(find.text('1 selected'), findsOneWidget);
    });

    testWidgets('Cancel on the confirmation sends nothing', (tester) async {
      final client = await pumpWithTwoJobs(tester);
      await selectTwo(tester);

      await tester.tap(find.byKey(const ValueKey('sabnzbd-selection-remove')));
      await tester.pumpAndSettle();
      // The dialog's Cancel, not the selection bar's behind it.
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();

      expect(client.deleted, isEmpty);
      expect(find.text('2 selected'), findsOneWidget);
    });
  });
}
