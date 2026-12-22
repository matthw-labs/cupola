import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/deluge/presentation/deluge_torrent_detail_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import '../../../test_helpers/deluge_page.dart';
import '../../../test_helpers/fake_deluge_web.dart';

const _phone = Size(420, 1400);

/// The files and trackers of a real 2.2.0, for any torrent asked about.
FakeDelugeWeb _web(List<MapEntry<String, Object?>> torrents) =>
    delugeHolding(torrents)..reply('core.get_torrent_status', (call) {
      final keys = call.params[1]! as List;
      return delugeFixture(
        keys.contains('trackers') ? 'torrent_trackers' : 'torrent_files',
      );
    });

Future<void> _open(
  WidgetTester tester,
  FakeDelugeWeb web, {
  String hash = 'hash1',
  String? tab,
}) async {
  await pumpDelugePage(
    tester,
    web,
    DelugeTorrentDetailScreen(hash: hash),
    size: _phone,
  );
  if (tab != null) {
    await tester.tap(find.text(tab));
    await tester.pumpAndSettle();
  }
}

/// The value drawn beside [label] on the Info tab.
Finder _valueOf(String label, String value) => find.ancestor(
  of: find.text(value),
  matching: find.ancestor(of: find.text(label), matching: find.byType(Row)),
);

void main() {
  test('a date that never came is a dash, not 1 January 1970', () {
    expect(delugeEpochLabel(0), '—');
    expect(delugeEpochLabel(1730000000), isNot('—'));
  });

  testWidgets('Info says what the list has no room for', (tester) async {
    await _open(
      tester,
      _web([
        delugeRow(
          1,
          name: 'Big Buck Bunny',
          more: const {
            'download_location': '/mnt/tank/downloads',
            'label': 'movies',
            'max_download_speed': 1500.0,
            'num_seeds': 6,
            'total_seeds': 40,
            'tracker_host': 'tracker.test',
          },
        ),
      ]),
    );

    expect(_valueOf('State', 'Downloading'), findsOneWidget);
    expect(_valueOf('Download folder', '/mnt/tank/downloads'), findsOneWidget);
    expect(_valueOf('Label', 'movies'), findsOneWidget);
    expect(_valueOf('Download limit', '1500\u00A0KB/\u2060s'), findsOneWidget);
    expect(_valueOf('Upload limit', 'No limit'), findsOneWidget);
    expect(_valueOf('Completed on', '—'), findsOneWidget);
    await closeDelugePage(tester);
  });

  testWidgets('a stuck torrent says so where Deluge says Downloading', (
    tester,
  ) async {
    await _open(
      tester,
      _web([
        delugeRow(
          1,
          more: const {
            'download_payload_rate': 0,
            'time_since_transfer': 7200,
            'active_time': 7200,
          },
        ),
      ]),
    );
    expect(_valueOf('State', 'Stuck'), findsOneWidget);
    await closeDelugePage(tester);
  });

  testWidgets('a hash copied in capitals finds its torrent', (tester) async {
    final web = _web([delugeRow(1, name: 'Big Buck Bunny')]);
    await _open(tester, web, hash: 'HASH1', tab: 'Files');

    expect(find.text('Big Buck Bunny'), findsWidgets);
    // Asked, and asked again, by the daemon's own spelling of it.
    final before = web.to('core.get_torrent_status').length;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    final asked = web.to('core.get_torrent_status');
    expect(asked.length, greaterThan(before));
    expect({for (final call in asked) call.params.first}, {'hash1'});
    await closeDelugePage(tester);
  });

  testWidgets('a torrent that is gone says so and keeps the way back', (
    tester,
  ) async {
    await _open(tester, _web([]));
    expect(find.text('This torrent is not in Deluge'), findsOneWidget);
    await closeDelugePage(tester);
  });

  testWidgets('not set up, the page asks nothing', (tester) async {
    final web = _web([]);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...delugeOverrides(web).skip(1),
          currentSettingsProvider.overrideWith((ref) => const SettingsModel()),
        ],
        child: const MaterialApp(home: DelugeTorrentDetailScreen(hash: 'a')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NotConfiguredPlaceholder), findsOneWidget);
    expect(web.calls, isEmpty);
  });

  testWidgets('a file\'s sheet has Deluge\'s four priorities, and writes the '
      'whole list with one changed', (tester) async {
    final web = _web([delugeRow(1)]);
    await _open(tester, web, tab: 'Files');

    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Do not download').last);
    await tester.pumpAndSettle();

    final [hashes, options] = web.to('core.set_torrent_options').single.params;
    expect(hashes, ['hash1']);
    // By index, which is not the order the rows are drawn in.
    final priorities = (options! as Map)['file_priorities'] as List;
    expect(priorities, unorderedEquals([0, 4, 4]));
    expect(find.text('This file will not download'), findsOneWidget);
    await closeDelugePage(tester);
  });

  testWidgets('a tracker is its address, its state and its tier', (
    tester,
  ) async {
    await _open(tester, _web([delugeRow(1)]), tab: 'Trackers');

    expect(find.textContaining('Tier 0'), findsWidgets);
    expect(find.text('Next announce'), findsWidgets);
    await closeDelugePage(tester);
  });

  group('Actions', () {
    testWidgets('each command is one call on this torrent', (tester) async {
      final web = _web([delugeRow(1)]);
      await _open(tester, web, tab: 'Actions');

      for (final (label, method) in [
        ('Stop', 'core.pause_torrents'),
        ('Verify local data', 'core.force_recheck'),
        ('Look for peers again', 'core.force_reannounce'),
        ('Move to top', 'core.queue_top'),
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(web.to(method).single.params, [
          ['hash1'],
        ], reason: label);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      await closeDelugePage(tester);
    });

    testWidgets('the hash is copied, whole', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _open(tester, _web([delugeRow(1)]), tab: 'Actions');
      await tester.tap(find.text('Copy hash'));
      await tester.pumpAndSettle();

      expect(copied, 'hash1');
      await closeDelugePage(tester);
    });

    testWidgets('removing asks about the files, then goes back to the '
        'queue', (tester) async {
      final web = _web([delugeRow(1)])
        ..on('core.remove_torrents', const <Object?>[]);
      await tester.binding.setSurfaceSize(_phone);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, _) => TextButton(
              onPressed: () =>
                  context.push(ServiceRoutes.delugeTorrent('hash1')),
              child: const Text('the queue'),
            ),
          ),
          GoRoute(
            path: '${ServiceRoutes.delugeTorrentBase}/:hash',
            builder: (_, state) =>
                DelugeTorrentDetailScreen(hash: state.pathParameters['hash']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: delugeOverrides(web),
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('the queue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Actions'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Remove torrent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Also delete the downloaded files'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove and delete files'));
      await tester.pumpAndSettle();

      expect(web.to('core.remove_torrents').single.params, [
        ['hash1'],
        true,
      ]);
      expect(find.text('the queue'), findsOneWidget);
      expect(find.byType(DelugeTorrentDetailScreen), findsNothing);
      await closeDelugePage(tester);
    });
  });
}
