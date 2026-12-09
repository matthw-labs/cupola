import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/redirect_guard.dart';
import 'package:cupola/core/status/read_age.dart';
import 'package:cupola/core/status/read_clock.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/fault_band.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/domain/source_coverage.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/data/transmission_client.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/domain/transmission_queue_order.dart';
import 'package:cupola/features/transmission/presentation/transmission_actions.dart';
import 'package:cupola/features/transmission/presentation/transmission_overview_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_screen.dart';
import 'package:cupola/features/transmission/presentation/widgets/add_transmission_torrent.dart';
import 'package:cupola/features/transmission/presentation/widgets/transmission_actions_bar.dart';

import '../../../test_helpers/scripted_http_adapter.dart';
import '../../../test_helpers/settings_scope.dart';
import '../../../test_helpers/tooltip_finders.dart';

final _configured = settingsWith(
  transmissionUrl: 'https://transmission.test',
  transmissionUsername: 'user',
  transmissionPassword: 'secret',
);

/// Status 4 is downloading, 6 is seeding.
TransmissionTorrent _torrent(int id, {required int status}) {
  return TransmissionTorrent.fromJson({
    'id': id,
    'hashString': 'hash$id',
    'name': '${status == 4 ? 'Download' : 'Seed'} $id',
    'status': status,
    'percentDone': status == 4 ? 0.4 : 1.0,
    'totalSize': 1024 * 1024 * 1024,
    'sizeWhenDone': 1024 * 1024 * 1024,
    'leftUntilDone': status == 4 ? 512 * 1024 * 1024 : 0,
    'rateDownload': 0,
    'rateUpload': 0,
    'eta': -1,
    'uploadRatio': 1.0,
  });
}

List<Override> _ambient({Override? summary}) => [
  currentSettingsProvider.overrideWith((ref) => _configured),
  summary ??
      serviceSummaryProvider.overrideWith(
        (ref, service) async => ServiceSummary(
          service: service,
          status: ServiceSummaryStatus.online,
          host: 'transmission.test',
          version: '4.0.6',
        ),
      ),
  serviceKpiProvider.overrideWith((ref, service) async => const <ServiceKpi>[]),
  transmissionSessionProvider.overrideWith(
    (ref) async => TransmissionSession.fromJson(const {
      'version': '4.0.6',
      'rpc-version': 17,
    }),
  ),
];

/// The queue with the service band's own action drawn above it.
///
/// Add is a band action on every Transmission tab now, as it is on qBittorrent,
/// so a test that wants to add a torrent draws the band too: the screen alone
/// has no Add of its own.
Widget _withBand(Widget child) => Scaffold(
  body: Stack(
    children: [
      child,
      const Positioned(top: 0, right: 0, child: TransmissionActionsBar()),
    ],
  ),
);

Future<void> _pump(
  WidgetTester tester,
  List<Override> overrides, {
  Override? summary,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ..._ambient(summary: summary),
        ...overrides,
      ],
      child: MaterialApp(home: _withBand(const TransmissionScreen())),
    ),
  );
  await tester.pumpAndSettle();
}

/// A daemon that answers `torrent-get` with a fixed list.
class _ListingTransmission implements TransmissionClient {
  _ListingTransmission(this.list);

  final List<TransmissionTorrent> list;

  @override
  Future<List<TransmissionTorrent>> torrents({List<String>? ids}) async => list;

  @override
  Future<List<TransmissionTorrent>> torrentsSynced() => torrents();

  @override
  void allowDeltaRead() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String? _subtitleOf(WidgetTester tester, String title) {
  return tester
      .widget<SectionHeader>(
        find.byWidgetPredicate((w) => w is SectionHeader && w.title == title),
      )
      .subtitle;
}

void main() {
  testWidgets('filter, search and sorting compose inside the selected group', (
    tester,
  ) async {
    await _pump(tester, [
      transmissionTorrentsProvider.overrideWith(
        (ref) async => [
          _torrent(10, status: 4),
          _torrent(2, status: 4),
          _torrent(3, status: 6),
        ],
      ),
    ]);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Downloading'));
    await tester.pumpAndSettle();
    expect(find.text('Seed 3'), findsNothing);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Sort'));
    await tester.pumpAndSettle();
    final sort = find.byType(DropdownButton<TransmissionQueueSort>);
    await tester.tap(sort);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Download 10'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.getTopLeft(find.text('Download 2')).dy,
      lessThan(tester.getTopLeft(find.text('Download 10')).dy),
    );

    await tester.enterText(find.byType(EditableText), 'download 10');
    await tester.pumpAndSettle();
    expect(find.text('Download 10'), findsOneWidget);
    expect(find.text('Download 2'), findsNothing);
  });

  testWidgets('a poll that times out over rows already read keeps them under '
      'one band, before the probe says so', (tester) async {
    var reads = 0;
    await _pump(tester, [
      transmissionTorrentsProvider.overrideWith((ref) async {
        reads++;
        if (reads == 1) return [_torrent(1, status: 4)];
        await Future<void>.delayed(const Duration(seconds: 10));
        throw DioException(
          requestOptions: RequestOptions(path: '/'),
          type: DioExceptionType.receiveTimeout,
        );
      }),
    ]);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(seconds: 3));
    }
    expect(find.text('Download 1'), findsOneWidget);
    expect(find.byType(FaultBand), findsOneWidget);
    expect(find.textContaining('not shown'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('the queue reads itself again every three seconds while it is '
      'on screen', (tester) async {
    var reads = 0;
    await _pump(tester, [
      transmissionTorrentsProvider.overrideWith((ref) async {
        reads++;
        return [_torrent(1, status: 4)];
      }),
    ]);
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

  group('transmissionTorrentCountLabel', () {
    test('states the count, and nothing while there is nothing to count', () {
      expect(transmissionTorrentCountLabel(null), isNull);
      expect(transmissionTorrentCountLabel(0), '0 torrents');
      expect(transmissionTorrentCountLabel(1), '1 torrent');
      expect(transmissionTorrentCountLabel(8), '8 torrents');
    });
  });

  // OPS-02. The Queue tab drew `take(5)` transfers and `take(10)` seeds with no
  // count and no way to reach the rest: eight downloads read as five.
  testWidgets('every transfer and every seed is reachable, with its count', (
    tester,
  ) async {
    final torrents = [
      for (var i = 1; i <= 8; i++) _torrent(i, status: 4),
      for (var i = 101; i <= 112; i++) _torrent(i, status: 6),
    ];
    await _pump(tester, [
      transmissionTorrentsProvider.overrideWith((ref) async => torrents),
    ]);

    expect(_subtitleOf(tester, 'Downloading'), '8 torrents');

    final list = find.byType(Scrollable).first;
    // The sixth to eighth transfers and the eleventh and twelfth seeds were
    // exactly the rows the old caps cut off.
    for (final name in ['Download 6', 'Download 8']) {
      await tester.scrollUntilVisible(find.text(name), 200, scrollable: list);
      expect(find.text(name), findsOneWidget);
    }
    await tester.scrollUntilVisible(
      find.byWidgetPredicate((w) => w is SectionHeader && w.title == 'Seeding'),
      200,
      scrollable: list,
    );
    expect(_subtitleOf(tester, 'Seeding'), '12 torrents');
    for (final name in ['Seed 111', 'Seed 112']) {
      await tester.scrollUntilVisible(find.text(name), 200, scrollable: list);
      expect(find.text(name), findsOneWidget);
    }
  });

  testWidgets('the rows are built lazily, not all at once', (tester) async {
    // A seedbox is two thousand seeds. Inside a `Column` every one was built
    // and laid out per rebuild; the sliver builds what is on screen.
    final torrents = [for (var i = 1; i <= 400; i++) _torrent(i, status: 6)];
    await _pump(tester, [
      transmissionTorrentsProvider.overrideWith((ref) async => torrents),
    ]);

    expect(_subtitleOf(tester, 'Seeding'), '400 torrents');
    expect(find.text('Seed 400', skipOffstage: false), findsNothing);
  });

  testWidgets('a list still loading states no count, never zero', (
    tester,
  ) async {
    final gate = Completer<List<TransmissionTorrent>>();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ..._ambient(),
          transmissionTorrentsProvider.overrideWith((ref) => gate.future),
        ],
        child: const MaterialApp(home: TransmissionScreen()),
      ),
    );
    await tester.pump();

    expect(_subtitleOf(tester, 'Queue'), isNull);
    expect(find.textContaining('0 torrents'), findsNothing);

    gate.complete([_torrent(1, status: 4)]);
    await tester.pumpAndSettle();
    expect(_subtitleOf(tester, 'Downloading'), '1 torrent');
    expect(
      find.byWidgetPredicate((w) => w is SectionHeader && w.title == 'Seeding'),
      findsNothing,
    );
  });

  // A daemon that stops answering leaves its last list under a band. The rows
  // used to go on printing what is left to download as if it were counting
  // down; they say how old the read is instead.
  group('a list read before the daemon stopped answering', () {
    final readAt = DateTime(2026, 10, 12, 9);
    final key = queueReadKey(
      ServiceKey.transmission,
      _configured.primaryOf(ServiceKey.transmission)!.id,
    );
    // The same text as `remainingLabel`: 512 MB of the first torrent left.
    const remaining = '512\u00A0MB';
    final probeDown = StateProvider<bool>((ref) => false);
    late DateTime now;

    Future<ProviderContainer> pumpDownloading(WidgetTester tester) async {
      now = readAt;
      final clock = ReadClock(now: () => now);
      final client = _ListingTransmission([_torrent(1, status: 4)]);
      await _pump(
        tester,
        [
          readClockProvider.overrideWithValue(clock),
          // This group fails the probe and keeps the list: the live poll would
          // read the list again past the failure.
          transmissionPollingProvider.overrideWith((ref) {}),
          transmissionClientProvider.overrideWithValue(client),
        ],
        summary: serviceSummaryProvider.overrideWith((ref, service) async {
          final down = ref.watch(probeDown);
          return ServiceSummary(
            service: service,
            status: down
                ? ServiceSummaryStatus.offline
                : ServiceSummaryStatus.online,
            host: 'transmission.test',
            version: down ? null : '4.0.6',
          );
        }),
      );
      return ProviderScope.containerOf(
        tester.element(find.byType(TransmissionScreen)),
      );
    }

    testWidgets('says how old it is where the figures stopped counting', (
      tester,
    ) async {
      final container = await pumpDownloading(tester);

      // Healthy: the row prints what is left, says nothing of its age, and the
      // page has no clock running.
      expect(find.text(remaining), findsOneWidget);
      expect(find.textContaining('as of'), findsNothing);
      expect(container.exists(minuteNowProvider), isFalse);
      expect(
        container.read(readClockProvider).at(key),
        readAt,
        reason: 'the list was noted when it came back',
      );

      // The probe fails with the list retained: the band goes up and the row
      // trades its remainder for the age of what it last read.
      now = readAt.add(const Duration(minutes: 6));
      container.read(probeDown.notifier).state = true;
      await tester.pumpAndSettle();
      expect(find.byType(FaultBand), findsOneWidget);
      expect(find.text('Download 1'), findsOneWidget);
      expect(find.text(remaining), findsNothing);
      expect(find.text('as of 6\u00A0min ago'), findsOneWidget);

      // And the age moves with the minutes.
      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('as of 7\u00A0min ago'), findsOneWidget);

      // Back: the remainder returns, the age goes, and so does the clock.
      container.read(probeDown.notifier).state = false;
      await tester.pumpAndSettle();
      expect(find.byType(FaultBand), findsNothing);
      expect(find.text(remaining), findsOneWidget);
      expect(find.textContaining('as of'), findsNothing);
      // The disposal the dropped watch scheduled runs a frame later.
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(container.exists(minuteNowProvider), isFalse);
    });

    testWidgets('says nothing of the age of a read nobody recorded', (
      tester,
    ) async {
      // A list that did not come through the provider that notes it (a
      // test override, say) has no age to claim: the row stays as it was.
      now = readAt;
      await _pump(
        tester,
        [
          readClockProvider.overrideWithValue(ReadClock(now: () => now)),
          transmissionTorrentsProvider.overrideWith(
            (ref) async => [_torrent(1, status: 4)],
          ),
        ],
        summary: serviceSummaryProvider.overrideWith(
          (ref, service) async => ServiceSummary(
            service: service,
            status: ServiceSummaryStatus.offline,
            host: 'transmission.test',
            version: null,
          ),
        ),
      );

      expect(find.byType(FaultBand), findsOneWidget);
      expect(find.text(remaining), findsOneWidget);
      expect(find.textContaining('as of'), findsNothing);
    });
  });

  // The add flow ignored whether the add had worked and printed "Torrent
  // added" after the failure toast, for a refused link and a dead daemon alike.
  group('Add torrent', () {
    Future<void> add(WidgetTester tester, List<ScriptedReply> replies) async {
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://transmission.test',
          followRedirects: false,
          validateStatus: allowRedirectStatus,
        ),
      )..httpClientAdapter = ScriptedHttpAdapter(replies);
      await _pump(tester, [
        transmissionTorrentsProvider.overrideWith((ref) async => const []),
        transmissionClientProvider.overrideWith(
          (ref) =>
              TransmissionClient(url: 'https://transmission.test', dio: dio),
        ),
      ]);
      await tester.tap(find.byUiTooltip('Add torrent'));
      await tester.pumpAndSettle();
      // The first field is the link; the folder and the labels follow it.
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        'magnet:?xt=urn:btih:aa',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
    }

    testWidgets('a refused link says so, in the daemon words', (tester) async {
      await add(tester, const [
        ScriptedReply(body: {'result': 'invalid or corrupt torrent file'}),
      ]);

      expect(
        find.text(
          'Transmission refused the torrent\ninvalid or corrupt torrent file',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Torrent added'), findsNothing);
    });

    testWidgets('a duplicate is not reported as added', (tester) async {
      await add(tester, const [
        ScriptedReply(
          body: {
            'result': 'success',
            'arguments': {
              'torrent-duplicate': {
                'id': 4,
                'hashString': 'aa',
                'name': 'Sintel',
              },
            },
          },
        ),
      ]);

      expect(find.text('Already in Transmission\nSintel'), findsOneWidget);
      expect(find.textContaining('Torrent added'), findsNothing);
    });

    testWidgets('a request turned away says nothing was added', (tester) async {
      await add(tester, const [ScriptedReply(statusCode: 401)]);

      expect(
        find.text(
          'The torrent was not added\n'
          'Transmission rejected the username or password.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Torrent added'), findsNothing);
    });

    testWidgets('an added torrent is the only one called added', (
      tester,
    ) async {
      await add(tester, const [
        ScriptedReply(
          body: {
            'result': 'success',
            'arguments': {
              'torrent-added': {'id': 5, 'hashString': 'aa', 'name': 'Sintel'},
            },
          },
        ),
      ]);

      expect(find.text('Torrent added'), findsOneWidget);
    });
  });

  group('the add request', () {
    TransmissionClient clientWith(ScriptedHttpAdapter adapter) =>
        TransmissionClient(
          url: 'https://transmission.test',
          dio: Dio(
            BaseOptions(
              baseUrl: 'https://transmission.test',
              followRedirects: false,
              validateStatus: allowRedirectStatus,
            ),
          )..httpClientAdapter = adapter,
        );

    List<TransmissionLabelTally> labelsOf(List<String> names) => [
      for (final name in names) TransmissionLabelTally(label: name, count: 2),
    ];

    /// One of the dialog's fields, in order: the link, the folder, the labels.
    /// Scoped to the dialog because the queue behind it has a search field of
    /// its own.
    Finder dialogField(int index) => find
        .descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        )
        .at(index);

    test('labels are the picked ones, then the typed ones, trimmed and '
        'unique', () {
      expect(
        transmissionAddLabels(
          picked: const ['movies', '4k'],
          typed: ' italian ,movies,, ',
        ),
        ['movies', '4k', 'italian'],
      );
      expect(transmissionAddLabels(picked: const [], typed: '   '), isEmpty);
    });

    testWidgets('the folder and the labels travel with the torrent', (
      tester,
    ) async {
      final adapter = ScriptedHttpAdapter(const [
        ScriptedReply(
          body: {
            'result': 'success',
            'arguments': {
              'torrent-added': {'id': 5, 'hashString': 'aa', 'name': 'Sintel'},
            },
          },
        ),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          // Spelled out rather than [_ambient]: the session below replaces
          // the one that list already names.
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _configured),
            serviceSummaryProvider.overrideWith(
              (ref, service) async => ServiceSummary(
                service: service,
                status: ServiceSummaryStatus.online,
                host: 'transmission.test',
                version: '4.0.6',
              ),
            ),
            serviceKpiProvider.overrideWith(
              (ref, service) async => const <ServiceKpi>[],
            ),
            transmissionTorrentsProvider.overrideWith((ref) async => const []),
            transmissionLabelsProvider.overrideWith(
              (ref) async => labelsOf(['movies', '4k']),
            ),
            transmissionSessionProvider.overrideWith(
              (ref) async => TransmissionSession.fromJson(const {
                'version': '4.0.6',
                'rpc-version': 17,
                'download-dir': '/downloads/movies',
              }),
            ),
            transmissionClientProvider.overrideWith(
              (ref) => clientWith(adapter),
            ),
          ],
          child: MaterialApp(home: _withBand(const TransmissionScreen())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byUiTooltip('Add torrent'));
      await tester.pumpAndSettle();

      // The save path starts where the daemon downloads: the folder the user
      // would otherwise have to open Transmission to remember.
      expect(
        tester.widget<TextField>(dialogField(1)).controller!.text,
        '/downloads/movies',
      );
      await tester.enterText(dialogField(0), 'magnet:?xt=urn:btih:aa');
      // One of the queue's own labels, and one that is new.
      await tester.tap(find.widgetWithText(FilterChip, 'movies'));
      await tester.pumpAndSettle();
      await tester.enterText(dialogField(2), 'italian');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      final arguments =
          (adapter.lastRequest.body as Map<String, dynamic>)['arguments']
              as Map<String, dynamic>;
      expect(arguments['download-dir'], '/downloads/movies');
      expect(arguments['labels'], ['movies', 'italian']);
      expect(find.text('Torrent added'), findsOneWidget);
    });

    testWidgets('an add re-reads the queue the Home and Activity draw', (
      tester,
    ) async {
      var queueReads = 0;
      final adapter = ScriptedHttpAdapter(const [
        ScriptedReply(
          body: {
            'result': 'success',
            'arguments': {
              'torrent-added': {'id': 5, 'hashString': 'aa', 'name': 'Sintel'},
            },
          },
        ),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            ..._ambient(),
            transmissionTorrentsProvider.overrideWith((ref) async => const []),
            transmissionClientProvider.overrideWith(
              (ref) => clientWith(adapter),
            ),
            // The Home reads the queue rather than watching it, so the only
            // way a torrent added here is on it before the next poll is this
            // read.
            servicesQueueProvider.overrideWith((ref) async {
              queueReads++;
              return (
                items: const <ServiceQueueItem>[],
                coverage: SourceCoverage.none,
              );
            }),
          ],
          child: MaterialApp(
            home: _withBand(
              const Stack(children: [TransmissionScreen(), _QueueWatcher()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final before = queueReads;
      expect(before, greaterThan(0));

      await tester.tap(find.byUiTooltip('Add torrent'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextField),
            )
            .first,
        'magnet:?xt=urn:btih:aa',
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(queueReads, greaterThan(before));
    });
  });

  testWidgets('a row opens its torrent\'s own page', (tester) async {
    // The route the row pushes is qBittorrent's shape, under the Queue branch,
    // and it resolves from the hash alone: the stand-in here draws what the
    // path carried, so a wrong id would land on the wrong page.
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => _withBand(const TransmissionScreen()),
        ),
        GoRoute(
          path: '${ServiceRoutes.transmissionTorrentBase}/:hash',
          builder: (_, state) => Text('page ${state.pathParameters['hash']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ..._ambient(),
          transmissionTorrentsProvider.overrideWith(
            (ref) async => [_torrent(1, status: 4)],
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download 1'));
    await tester.pumpAndSettle();

    expect(find.text('page hash1'), findsOneWidget);
  });

  group('per-torrent speed limits', () {
    testWidgets('the menu starts from the limit in force and writes it in '
        'KB/s', (tester) async {
      final adapter = ScriptedHttpAdapter(const [
        ScriptedReply(body: {'result': 'success', 'arguments': {}}),
      ]);
      final limited = TransmissionTorrent.fromJson({
        'id': 1,
        'hashString': 'hash1',
        'name': 'Download 1',
        'status': 4,
        'percentDone': 0.4,
        'totalSize': 1024 * 1024 * 1024,
        'leftUntilDone': 512 * 1024 * 1024,
        'downloadLimit': 1500,
        'downloadLimited': true,
        'uploadLimit': 500,
        'uploadLimited': false,
      });
      await _pump(tester, [
        transmissionTorrentsProvider.overrideWith((ref) async => [limited]),
        transmissionClientProvider.overrideWith(
          (ref) => TransmissionClient(
            url: 'https://transmission.test',
            dio: Dio(
              BaseOptions(
                baseUrl: 'https://transmission.test',
                followRedirects: false,
                validateStatus: allowRedirectStatus,
              ),
            )..httpClientAdapter = adapter,
          ),
        ),
      ]);

      await tester.tap(find.byUiTooltip('Actions for Download 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download limit'));
      await tester.pumpAndSettle();

      // The limit in force, in this API's KB/s.
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(field).controller!.text, '1500');
      await tester.enterText(field, '2000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final body = adapter.lastRequest.body as Map<String, dynamic>;
      expect(body['method'], 'torrent-set');
      final arguments = body['arguments'] as Map<String, dynamic>;
      expect(arguments['ids'], ['hash1']);
      expect(arguments['downloadLimit'], 2000);
      expect(arguments['downloadLimited'], isTrue);
      // Only the half that was asked for is written.
      expect(arguments.containsKey('uploadLimit'), isFalse);
    });

    testWidgets('a limit that is switched off starts the field empty', (
      tester,
    ) async {
      final stored = TransmissionTorrent.fromJson({
        'id': 1,
        'hashString': 'hash1',
        'name': 'Download 1',
        'status': 4,
        'downloadLimit': 1500,
        'downloadLimited': false,
      });
      await _pump(tester, [
        transmissionTorrentsProvider.overrideWith((ref) async => [stored]),
      ]);
      await tester.tap(find.byUiTooltip('Actions for Download 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download limit'));
      await tester.pumpAndSettle();
      // Transmission keeps the number while the flag is false: printing it
      // would claim a ceiling that is not being applied.
      expect(
        tester
            .widget<TextField>(
              find.descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(TextField),
              ),
            )
            .controller!
            .text,
        isEmpty,
      );
    });
  });

  group('TransmissionAddReport.from', () {
    test('a timeout does not claim the torrent was added or not', () {
      final report = TransmissionAddReport.from(
        error: const TransmissionException(
          'The connection timed out',
          reason: ServiceFailureReason.timeout,
        ),
      );

      expect(report.verdict, TransmissionAddVerdict.unconfirmed);
      expect(report.message, contains('Check the queue'));
    });

    test('a host that never answered is a torrent not added', () {
      final report = TransmissionAddReport.from(
        error: const TransmissionException(
          'Connection refused',
          reason: ServiceFailureReason.unreachable,
        ),
      );

      expect(report.verdict, TransmissionAddVerdict.notSent);
      expect(report.message, 'The torrent was not added');
      expect(report.detail, 'Connection refused');
    });
  });
}

/// Watches the queue the Home draws, so a test can see it re-read.
class _QueueWatcher extends ConsumerWidget {
  const _QueueWatcher();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(servicesQueueProvider);
    return const SizedBox.shrink();
  }
}
