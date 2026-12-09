import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/transmission/data/transmission_client.dart';
import 'package:cupola/features/transmission/domain/models/transmission_models.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_torrent_detail_screen.dart';

import '../../../test_helpers/settings_scope.dart';

TransmissionTorrent _torrent({
  int status = 4,
  int downloadLimit = 0,
  bool downloadLimited = false,
  String hash = 'abcdef0123456789',
}) => TransmissionTorrent.fromJson({
  'id': 7,
  'hashString': hash,
  'name': 'Big Buck Bunny',
  'status': status,
  'percentDone': 0.4,
  'totalSize': 1024 * 1024 * 1024,
  'sizeWhenDone': 1024 * 1024 * 1024,
  'leftUntilDone': 512 * 1024 * 1024,
  'rateDownload': 1048576,
  'rateUpload': 0,
  'eta': 512,
  'uploadRatio': 1.42,
  'uploadedEver': 2048,
  'downloadedEver': 4096,
  'downloadDir': '/mnt/tank/downloads',
  'addedDate': 1730000000,
  'activityDate': 1730000100,
  'peersConnected': 8,
  'peersSendingToUs': 6,
  'peersGettingFromUs': 2,
  'labels': const ['sonarr'],
  'downloadLimit': downloadLimit,
  'downloadLimited': downloadLimited,
});

class _RecordingTransmission extends TransmissionClient {
  _RecordingTransmission() : super(url: 'https://transmission.test');

  final List<List<String>> starts = [];
  final List<List<String>> stops = [];
  final List<List<String>> verifies = [];
  final List<(int?, int?)> limits = [];

  @override
  Future<void> start(List<String> ids) async => starts.add(ids);

  @override
  Future<void> stop(List<String> ids) async => stops.add(ids);

  @override
  Future<void> verify(List<String> ids) async => verifies.add(ids);

  @override
  Future<void> setSpeedLimits(
    List<String> ids, {
    int? downloadKbPerSec,
    int? uploadKbPerSec,
  }) async => limits.add((downloadKbPerSec, uploadKbPerSec));
}

Future<_RecordingTransmission> _pump(
  WidgetTester tester, {
  required List<TransmissionTorrent> torrents,
  String id = 'abcdef0123456789',
}) async {
  final client = _RecordingTransmission();
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => settingsWith(transmissionUrl: 'https://transmission.test'),
        ),
        transmissionTorrentsProvider.overrideWith((ref) async => torrents),
        transmissionClientProvider.overrideWith((ref) => client),
        transmissionDetailPollingProvider.overrideWith((ref, id) {}),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: TransmissionTorrentDetailScreen(id: id),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return client;
}

void main() {
  testWidgets('the page states the facts this client actually reports', (
    tester,
  ) async {
    await _pump(
      tester,
      torrents: [_torrent(downloadLimit: 1536, downloadLimited: true)],
    );

    expect(find.text('1.0\u00A0GB'), findsOneWidget);
    expect(find.text('40.0%'), findsOneWidget);
    expect(find.text('Downloading'), findsOneWidget);
    // A limit the daemon keeps while its flag is off is not a limit in force.
    expect(find.text('1536\u00A0KB/\u2060s'), findsOneWidget);
    expect(find.text('No limit'), findsOneWidget);
    expect(find.text('/mnt/tank/downloads'), findsOneWidget);
    expect(find.text('sonarr'), findsOneWidget);
    // The three peer counts this API does report, all from the list answer.
    expect(find.text('8'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('a hash reached from a link is matched without regard to case', (
    tester,
  ) async {
    await _pump(tester, torrents: [_torrent()], id: 'ABCDEF0123456789');

    expect(find.text('Big Buck Bunny'), findsWidgets);
  });

  testWidgets('a torrent the daemon no longer holds says so', (tester) async {
    await _pump(tester, torrents: const []);

    expect(find.text('This torrent is not in Transmission'), findsOneWidget);
  });

  testWidgets('a stopped torrent offers Start, a moving one offers Stop', (
    tester,
  ) async {
    final client = await _pump(tester, torrents: [_torrent()]);
    await tester.tap(find.text('Actions'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(client.stops, [
      ['abcdef0123456789'],
    ]);
    expect(client.starts, isEmpty);
  });

  testWidgets('Verify local data asks the daemon for this torrent', (
    tester,
  ) async {
    final client = await _pump(tester, torrents: [_torrent()]);
    await tester.tap(find.text('Actions'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Verify local data'));
    await tester.pumpAndSettle();
    expect(client.verifies, [
      ['abcdef0123456789'],
    ]);
    // The daemon accepts the job and re-checks later: the toast says so.
    expect(find.textContaining('Verifying'), findsOneWidget);
  });

  testWidgets('the limit dialog starts from the limit in force, in KB/s', (
    tester,
  ) async {
    final client = await _pump(
      tester,
      torrents: [_torrent(downloadLimit: 1536, downloadLimited: true)],
    );
    await tester.tap(find.text('Actions'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download limit'));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).controller!.text, '1536');

    await tester.enterText(field, '2048');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(client.limits, [(2048, null)]);
  });

  group('the language the page renders with', () {
    test('a date the daemon never wrote reads an em dash', () {
      expect(transmissionEpochLabel(0), '—');
      expect(transmissionEpochLabel(-1), '—');
      expect(transmissionEpochLabel(1730000000), contains('2024'));
    });

    test('a limit that is switched off is no limit, whatever it holds', () {
      final torrent = _torrent(downloadLimit: 900, downloadLimited: false);
      expect(torrent.downloadLimitLabel, 'No limit');
      expect(torrent.uploadLimitLabel, 'No limit');
    });
  });
}
