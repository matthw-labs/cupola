@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha1;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/presentation/deluge_overview_screen.dart';
import 'package:cupola/features/deluge/presentation/deluge_screen.dart';
import 'package:cupola/features/deluge/presentation/deluge_tab_screens.dart';
import 'package:cupola/features/deluge/presentation/deluge_torrent_detail_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

import '../test_helpers/settings_scope.dart';
import '../test_helpers/tooltip_finders.dart';

/// Taps through Deluge's own pages against the Docker instance from
/// docker-compose.e2e.yml, and asks the server, not the page, what each tap
/// did. The client's own calls are in deluge_e2e_test.dart.
/// Auto-skipped unless `--tags e2e --run-skipped`.
///
/// Nothing is downloaded: the one torrent names a tracker that cannot exist.
void main() {
  // Real time and real sockets: the pages poll, and the server answers when it
  // answers.
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  final address =
      Platform.environment['CUPOLA_DELUGE_URL'] ?? 'http://127.0.0.1:8112';
  final password = Platform.environment['CUPOLA_DELUGE_PASSWORD'] ?? 'deluge';

  testWidgets('the pages read a real Deluge, and their commands reach it', (
    tester,
  ) async {
    HttpOverrides.global = null;
    await tester.binding.setSurfaceSize(const Size(420, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final server = DelugeClient(url: address, password: password);
    addTearDown(server.close);
    final (:bytes, :hash, :name) = _torrent('cupola screens $pid');
    Future<DelugeTorrent?> held() async => [
      for (final torrent in await server.torrents())
        if (torrent.hash == hash) torrent,
    ].firstOrNull;

    await server.addTorrentFile(bytes, paused: true);
    addTearDown(() async {
      if (await held() != null) {
        await server.removeTorrents([hash], deleteLocalData: true);
      }
    });
    final before = await server.session();
    addTearDown(
      () =>
          server.setSessionPreferences(downloadLimitKb: before.downloadLimitKb),
    );

    Future<void> open(Widget page) => tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        retry: (_, _) => null,
        overrides: [
          currentSettingsProvider.overrideWith(
            (ref) => settingsWith(delugeUrl: address, delugePassword: password),
          ),
        ],
        child: MaterialApp(theme: AppTheme.darkTheme(), home: page),
      ),
    );
    Future<void> tap(Finder finder) async {
      await _until(tester, finder);
      await tester.tap(finder.last);
      await tester.pump(const Duration(milliseconds: 400));
    }

    Future<void> serverSays(
      String what,
      bool Function(DelugeTorrent? torrent) check,
    ) async {
      for (var i = 0; i < 20; i++) {
        if (check(await held())) return;
        await tester.pump(const Duration(milliseconds: 250));
      }
      fail('Deluge never said: $what');
    }

    // Queue: the row, and Start and Stop from its menu.
    await open(const DelugeScreen());
    await tap(find.byUiTooltip('Actions for $name'));
    await tap(find.text('Start'));
    await serverSays(
      'started',
      (torrent) => torrent!.state != DelugeState.paused,
    );
    await _until(tester, find.byUiTooltip('Actions for $name'));
    await tester.pump(const Duration(seconds: 4));
    await tap(find.byUiTooltip('Actions for $name'));
    await tap(find.text('Stop'));
    await serverSays(
      'stopped',
      (torrent) => torrent!.state == DelugeState.paused,
    );

    // The torrent's page: a file set aside, the tracker in its own tab.
    await open(DelugeTorrentDetailScreen(hash: hash));
    await tap(find.text('Files'));
    await tap(find.textContaining('b.srt'));
    await tap(find.text('Do not download'));
    await tester.pump(const Duration(seconds: 1));
    expect((await server.torrentFiles(hash)).map((file) => file.priority), [
      DelugeFilePriority.normal,
      DelugeFilePriority.skip,
    ]);
    await tap(find.text('Trackers'));
    await _until(tester, find.text('http://tracker.invalid/announce'));

    // Labels: the plugin is off in a new Deluge, and the page turns it on.
    await open(const DelugeLabelsScreen());
    await tester.pump(const Duration(seconds: 2));
    if (find.text('Turn on labels').evaluate().isNotEmpty) {
      await tap(find.text('Turn on labels'));
    }
    await _until(tester, find.text(name));
    expect((await server.snapshot()).labels, isNotNull);

    // Session: a limit written from its row.
    await open(const DelugeSessionScreen());
    await tap(find.text('Download limit'));
    await tester.enterText(find.byType(TextField).last, '4096');
    await tap(find.text('Save'));
    await tester.pump(const Duration(seconds: 1));
    expect((await server.session()).downloadLimitKb, 4096);

    // Overview: the torrent in its preview, the folder's space in Session.
    await open(const DelugeOverviewScreen());
    await _until(tester, find.textContaining(name));
    await _until(tester, find.textContaining('Free space'));

    // And out, from the queue.
    await open(const DelugeScreen());
    await tap(find.byUiTooltip('Actions for $name'));
    await tap(find.text('Remove…'));
    await tap(find.text('Remove torrent'));
    await serverSays('gone', (torrent) => torrent == null);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }, timeout: const Timeout(Duration(minutes: 2)));
}

/// Waits for [finder], for as long as a slow server is allowed to be.
Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsWidgets);
}

/// A two-file torrent made on the spot.
({Uint8List bytes, String hash, String name}) _torrent(String name) {
  String text(String value) => '${utf8.encode(value).length}:$value';
  final info = [
    ...utf8.encode(
      'd5:filesl'
      'd6:lengthi16000e4:pathl5:a.mkvee'
      'd6:lengthi300e4:pathl5:b.srteee'
      '4:name${text(name)}'
      '12:piece lengthi16384e'
      '6:pieces20:',
    ),
    ...sha1.convert(utf8.encode(name)).bytes,
    ...utf8.encode('e'),
  ];
  return (
    bytes: Uint8List.fromList([
      ...utf8.encode(
        'd8:announce${text('http://tracker.invalid/announce')}4:info',
      ),
      ...info,
      ...utf8.encode('e'),
    ]),
    hash: sha1.convert(info).toString(),
    name: name,
  );
}
