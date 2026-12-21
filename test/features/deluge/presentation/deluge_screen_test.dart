import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/deluge_queue_order.dart';
import 'package:cupola/features/deluge/presentation/deluge_actions.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/deluge_screen.dart';
import 'package:cupola/features/deluge/presentation/widgets/add_deluge_torrent.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_actions_bar.dart';
import 'package:cupola/features/services/domain/source_coverage.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';

import '../../../test_helpers/deluge_page.dart';
import '../../../test_helpers/fake_deluge_web.dart';
import '../../../test_helpers/tooltip_finders.dart';

/// The queue with the band's own Add above it: the page alone has none.
const _queue = Scaffold(
  body: Stack(
    children: [
      DelugeScreen(),
      Positioned(top: 0, right: 0, child: DelugeActionsBar()),
    ],
  ),
);

String? _subtitleOf(WidgetTester tester, String title) => tester
    .widget<SectionHeader>(
      find.byWidgetPredicate((w) => w is SectionHeader && w.title == title),
    )
    .subtitle;

Finder _dialogField(int index) => find
    .descendant(of: find.byType(AlertDialog), matching: find.byType(TextField))
    .at(index);

Future<void> _openMenu(WidgetTester tester, String name) async {
  await tester.tap(find.byUiTooltip('Actions for $name'));
  await tester.pumpAndSettle();
}

void main() {
  test('delugeTorrentCountLabel states the count, and nothing while there is '
      'nothing to count', () {
    expect(delugeTorrentCountLabel(null), isNull);
    expect(delugeTorrentCountLabel(0), '0 torrents');
    expect(delugeTorrentCountLabel(1), '1 torrent');
    expect(delugeTorrentCountLabel(8), '8 torrents');
  });

  testWidgets('filter, search and sorting compose inside the selected group', (
    tester,
  ) async {
    await pumpDelugePage(
      tester,
      delugeHolding([
        delugeRow(10),
        delugeRow(2),
        delugeRow(3, state: 'Seeding'),
      ]),
      _queue,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Downloading'));
    await tester.pumpAndSettle();
    expect(find.text('Seed 3'), findsNothing);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Sort'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<DelugeQueueSort>));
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
    await closeDelugePage(tester);
  });

  testWidgets('every torrent is reachable, counted, and built as it is '
      'scrolled to', (tester) async {
    await pumpDelugePage(
      tester,
      delugeHolding([
        for (var i = 1; i <= 8; i++) delugeRow(i),
        for (var i = 101; i <= 250; i++) delugeRow(i, state: 'Seeding'),
      ]),
      _queue,
    );

    expect(_subtitleOf(tester, 'Downloading'), '8 torrents');
    expect(find.text('Seed 250', skipOffstage: false), findsNothing);
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Download 8'),
      200,
      scrollable: list,
    );
    await tester.scrollUntilVisible(
      find.byWidgetPredicate((w) => w is SectionHeader && w.title == 'Seeding'),
      200,
      scrollable: list,
    );
    expect(_subtitleOf(tester, 'Seeding'), '150 torrents');
    await closeDelugePage(tester);
  });

  testWidgets('the queue reads itself again every three seconds while it is '
      'on screen', (tester) async {
    final web = delugeHolding([delugeRow(1)]);
    await pumpDelugePage(tester, web, _queue);
    final first = web.to('web.update_ui').length;

    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(web.to('web.update_ui').length, greaterThan(first));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    final left = web.calls.length;
    await tester.pump(const Duration(seconds: 6));
    expect(web.calls, hasLength(left));
  });

  testWidgets('a row opens its torrent\'s own page', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => _queue),
        GoRoute(
          path: '${ServiceRoutes.delugeTorrentBase}/:hash',
          builder: (_, state) => Text('page ${state.pathParameters['hash']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: delugeOverrides(delugeHolding([delugeRow(1)])),
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download 1'));
    await tester.pumpAndSettle();

    expect(find.text('page hash1'), findsOneWidget);
    await closeDelugePage(tester);
  });

  group('the row menu', () {
    testWidgets('stops a running torrent and starts a stopped one', (
      tester,
    ) async {
      final web = delugeHolding([
        delugeRow(1),
        delugeRow(2, name: 'Halted', state: 'Paused'),
      ]);
      await pumpDelugePage(tester, web, _queue);

      await _openMenu(tester, 'Download 1');
      expect(find.text('Start'), findsNothing);
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(web.to('core.pause_torrents').single.params, [
        ['hash1'],
      ]);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await _openMenu(tester, 'Halted');
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(web.to('core.resume_torrents').single.params, [
        ['hash2'],
      ]);
      await closeDelugePage(tester);
    });

    testWidgets('removing keeps the files unless their box is ticked, and the '
        'button says which', (tester) async {
      final web = delugeHolding([delugeRow(1)])
        ..on('core.remove_torrents', const <Object?>[]);
      await pumpDelugePage(tester, web, _queue);

      await _openMenu(tester, 'Download 1');
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
      expect(find.text('Remove Download 1?'), findsOneWidget);
      await tester.tap(find.text('Remove torrent'));
      await tester.pumpAndSettle();
      expect(web.to('core.remove_torrents').single.params, [
        ['hash1'],
        false,
      ]);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await _openMenu(tester, 'Download 1');
      await tester.tap(find.text('Remove…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Also delete the downloaded files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove and delete files'));
      await tester.pumpAndSettle();
      expect(web.to('core.remove_torrents').last.params, [
        ['hash1'],
        true,
      ]);
      await closeDelugePage(tester);
    });

    testWidgets('a limit starts from the one in force and is written alone', (
      tester,
    ) async {
      final web = delugeHolding([
        delugeRow(1, more: const {'max_download_speed': 1500.0}),
      ]);
      await pumpDelugePage(tester, web, _queue);

      await _openMenu(tester, 'Download 1');
      await tester.tap(find.text('Download limit'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(_dialogField(0)).controller!.text,
        '1500',
      );
      await tester.enterText(_dialogField(0), '2000');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(web.to('core.set_torrent_options').single.params, [
        ['hash1'],
        {'max_download_speed': 2000},
      ]);
      await closeDelugePage(tester);
    });
  });

  group('Add torrent', () {
    Future<FakeDelugeWeb> open(WidgetTester tester, FakeDelugeWeb web) async {
      await pumpDelugePage(tester, web, _queue);
      await tester.tap(find.byUiTooltip('Add torrent'));
      await tester.pumpAndSettle();
      return web;
    }

    Future<void> add(WidgetTester tester, FakeDelugeWeb web) async {
      await open(tester, web);
      await tester.enterText(_dialogField(0), 'magnet:?xt=urn:btih:aa');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
    }

    testWidgets('an added torrent is the only one called added', (
      tester,
    ) async {
      final web = delugeHolding([])..on('core.add_torrent_magnet', 'aa');
      await add(tester, web);

      expect(find.text('Torrent added'), findsOneWidget);
      await closeDelugePage(tester);
    });

    testWidgets('a refused link says so, in the daemon words', (tester) async {
      final web = delugeHolding([])
        ..on(
          'core.add_torrent_magnet',
          const DelugeReply.error(
            'Failure: [Failure instance: Traceback (failure with no frames): '
            "<class 'deluge.error.AddTorrentError'>: Unable to add magnet, "
            'invalid magnet info\n]',
            code: 4,
          ),
        );
      await add(tester, web);

      expect(
        find.textContaining('Deluge refused the torrent\nUnable to add magnet'),
        findsOneWidget,
      );
      expect(find.textContaining('Torrent added'), findsNothing);
      await closeDelugePage(tester);
    });

    testWidgets('a duplicate is not reported as added', (tester) async {
      final web = delugeHolding([])
        ..on(
          'core.add_torrent_magnet',
          const DelugeReply.error(
            'Failure: [Failure instance: Traceback (failure with no frames): '
            "<class 'deluge.error.AddTorrentError'>: Torrent already in "
            'session (aa).\n]',
            code: 4,
          ),
        );
      await add(tester, web);

      expect(find.textContaining('Already in Deluge'), findsOneWidget);
      expect(find.textContaining('Torrent added'), findsNothing);
      await closeDelugePage(tester);
    });

    testWidgets('a request turned away says nothing was added', (tester) async {
      final web = delugeHolding([]);
      await open(tester, web);
      web
        ..password = 'changed'
        ..restart();
      await tester.enterText(_dialogField(0), 'magnet:?xt=urn:btih:aa');
      web.on(
        'core.add_torrent_magnet',
        const DelugeReply.error('Not authenticated', code: 1),
      );
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('The torrent was not added\n'),
        findsOneWidget,
      );
      await closeDelugePage(tester);
    });

    testWidgets('the folder and the label travel with the torrent', (
      tester,
    ) async {
      final web =
          delugeHolding(
              [],
              labels: const ['movies', 'tv'],
              config: const {'download_location': '/mnt/tank/movies'},
            )
            ..on('core.add_torrent_magnet', 'aa')
            ..on('label.get_labels', const ['movies', 'tv']);
      await pumpDelugePage(tester, web, _queue);
      // The settings were read before the form opens, as the band's own menu
      // does.
      await ProviderScope.containerOf(
        tester.element(find.byType(DelugeScreen)),
      ).read(delugeSessionProvider.future);
      await tester.tap(find.byUiTooltip('Add torrent'));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(_dialogField(1)).controller!.text,
        '/mnt/tank/movies',
      );
      await tester.enterText(_dialogField(0), 'magnet:?xt=urn:btih:aa');
      await tester.enterText(_dialogField(2), 'tv');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(web.to('core.add_torrent_magnet').single.params, [
        'magnet:?xt=urn:btih:aa',
        containsPair('download_location', '/mnt/tank/movies'),
      ]);
      expect(web.to('label.set_torrent').single.params, ['aa', 'tv']);
      expect(find.text('Torrent added'), findsOneWidget);
      await closeDelugePage(tester);
    });

    testWidgets('a label Deluge would refuse is stopped in the form', (
      tester,
    ) async {
      final web = delugeHolding([], labels: const ['tv']);
      await open(tester, web);
      await tester.enterText(_dialogField(0), 'magnet:?xt=urn:btih:aa');
      await tester.enterText(_dialogField(2), 'sci fi');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(web.to('core.add_torrent_magnet'), isEmpty);
      await closeDelugePage(tester);
    });

    testWidgets('without the Label plugin there is no label to ask for', (
      tester,
    ) async {
      await open(tester, delugeHolding([], labels: null));

      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        findsNWidgets(2),
      );
      await closeDelugePage(tester);
    });

    testWidgets('a file handed over is named, and Add sends it', (
      tester,
    ) async {
      final web = delugeHolding([])..on('core.add_torrent_file', 'aa');
      final bytes = Uint8List.fromList(utf8.encode('d4:infoe'));
      await pumpDelugePage(
        tester,
        web,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showDelugeAddTorrent(
                context,
                ref,
                file: bytes,
                name: 'Sintel.torrent',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Sintel.torrent'), findsOneWidget);
      expect(find.text('Choose a .torrent file'), findsNothing);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(
        web.to('core.add_torrent_file').single.params,
        contains(base64Encode(bytes)),
      );
      await closeDelugePage(tester);
    });

    testWidgets('an add re-reads the queue the Home and Activity draw', (
      tester,
    ) async {
      var queueReads = 0;
      final web = delugeHolding([])..on('core.add_torrent_magnet', 'aa');
      await pumpDelugePage(
        tester,
        web,
        const Stack(children: [_queue, _QueueWatcher()]),
        overrides: [
          servicesQueueProvider.overrideWith((ref) async {
            queueReads++;
            return (
              items: const <ServiceQueueItem>[],
              coverage: SourceCoverage.none,
            );
          }),
        ],
      );
      final before = queueReads;
      expect(before, greaterThan(0));

      await tester.tap(find.byUiTooltip('Add torrent'));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField(0), 'magnet:?xt=urn:btih:aa');
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();

      expect(queueReads, greaterThan(before));
      await closeDelugePage(tester);
    });
  });

  group('DelugeAddReport.from', () {
    test('a timeout does not claim the torrent was added or not', () {
      final report = DelugeAddReport.from(
        error: const DelugeException(
          'The connection timed out',
          reason: ServiceFailureReason.timeout,
        ),
      );
      expect(report.verdict, DelugeAddVerdict.unconfirmed);
      expect(report.message, contains('Check the queue'));
    });

    test('a host that never answered is a torrent not added, and so is a Web '
        'UI with no daemon behind it', () {
      for (final error in const [
        DelugeException(
          'Connection refused',
          reason: ServiceFailureReason.unreachable,
        ),
        DelugeDaemonDetached(),
      ]) {
        final report = DelugeAddReport.from(error: error);
        expect(report.verdict, DelugeAddVerdict.notSent);
        expect(report.message, 'The torrent was not added');
        expect(report.detail, error.message);
      }
    });

    test('a torrent that went in without its label is in, and says so', () {
      final report = DelugeAddReport.from(
        outcome: const DelugeAddOutcome(hash: 'aa', labelFailure: 'No route'),
      );
      expect(report.verdict, DelugeAddVerdict.addedWithoutLabel);
      expect(report.message, 'Torrent added without its label');
      expect(report.detail, 'No route');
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
