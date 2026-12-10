import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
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

TransmissionTorrentFile _file({
  int index = 0,
  String name = 'movie/a.mkv',
  int length = 2048,
  int bytesCompleted = 1024,
  int priority = 1,
  bool wanted = true,
}) => TransmissionTorrentFile(
  index: index,
  name: name,
  length: length,
  bytesCompleted: bytesCompleted,
  beginPiece: 0,
  endPiece: 3,
  priority: priority,
  wanted: wanted,
);

TransmissionTrackerStat _tracker({
  String announce = 'http://tracker.test/announce',
  String host = 'tracker.test',
  int tier = 0,
  bool isBackup = false,
  bool hasAnnounced = true,
  bool lastAnnounceSucceeded = false,
  String lastAnnounceResult = 'connection refused',
  int seederCount = 12,
  int leecherCount = -1,
  int downloadCount = -1,
}) => TransmissionTrackerStat.fromJson({
  'announce': announce,
  'scrape': 'http://tracker.test/scrape',
  'host': host,
  'sitename': 'tracker.test',
  'tier': tier,
  'isBackup': isBackup,
  'announceState': 0,
  'hasAnnounced': hasAnnounced,
  'lastAnnounceSucceeded': lastAnnounceSucceeded,
  'lastAnnounceResult': lastAnnounceResult,
  'lastAnnounceTime': hasAnnounced ? 1730000000 : 0,
  'nextAnnounceTime': 0,
  'lastAnnouncePeerCount': 12,
  'seederCount': seederCount,
  'leecherCount': leecherCount,
  'downloadCount': downloadCount,
  'hasScraped': false,
  'scrapeState': 0,
  'lastScrapeSucceeded': false,
  'lastScrapeResult': '',
  'lastScrapeTime': 0,
  'nextScrapeTime': 0,
});

class _RecordingTransmission extends TransmissionClient {
  _RecordingTransmission() : super(url: 'https://transmission.test');

  final List<List<String>> starts = [];
  final List<List<String>> stops = [];
  final List<List<String>> verifies = [];
  final List<(int?, int?)> limits = [];
  final List<(String, List<int>, bool)> wantedWrites = [];
  final List<(String, List<int>, TransmissionFilePriority)> priorityWrites = [];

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

  @override
  Future<void> setTorrentFilesWanted(
    String id,
    List<int> fileIndexes, {
    required bool wanted,
  }) async => wantedWrites.add((id, fileIndexes, wanted));

  @override
  Future<void> setTorrentFilePriority(
    String id,
    List<int> fileIndexes,
    TransmissionFilePriority priority,
  ) async => priorityWrites.add((id, fileIndexes, priority));
}

Future<_RecordingTransmission> _pump(
  WidgetTester tester, {
  required List<TransmissionTorrent> torrents,
  String id = 'abcdef0123456789',
  List<TransmissionTorrentFile> files = const [],
  List<TransmissionTrackerStat> trackers = const [],
  Object? filesError,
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
        transmissionTorrentFilesProvider.overrideWith((ref, id) async {
          if (filesError != null) throw filesError;
          return files;
        }),
        transmissionTorrentTrackersProvider.overrideWith(
          (ref, id) async => trackers,
        ),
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

  testWidgets('the detail poll refreshes Files under the canonical id, not '
      'the route id', (tester) async {
    // A deep link with an upper-case hash: Files reads by the torrent's own
    // lower-case rpcId, so the poll must tick that family. Polling by the
    // route id refreshed an instance nobody watches and Files froze.
    var fileReads = 0;
    final seenIds = <String>[];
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
          transmissionTorrentsProvider.overrideWith(
            (ref) async => [_torrent()],
          ),
          transmissionTorrentFilesProvider.overrideWith((ref, id) async {
            fileReads++;
            seenIds.add(id);
            return [_file()];
          }),
          transmissionTorrentTrackersProvider.overrideWith(
            (ref, id) async => const [],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const TransmissionTorrentDetailScreen(id: 'ABCDEF0123456789'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('movie/a.mkv'), findsOneWidget);
    final firstReads = fileReads;
    expect(seenIds, everyElement('abcdef0123456789'));

    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(fileReads, greaterThan(firstReads));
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

  testWidgets('the Files tab shows each file with its size, progress, '
      'priority and wanted state in words', (tester) async {
    await _pump(
      tester,
      torrents: [_torrent()],
      files: [
        _file(),
        _file(index: 1, name: 'movie/b.srt', priority: 0, wanted: false),
      ],
    );
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();

    expect(find.text('movie/a.mkv'), findsOneWidget);
    expect(find.text('High\u00A0\u00B7 Wanted'), findsOneWidget);
    expect(find.textContaining('50.0%', findRichText: true), findsWidgets);
    expect(find.text('movie/b.srt'), findsOneWidget);
    expect(find.text('Normal\u00A0\u00B7 Not wanted'), findsOneWidget);
  });

  testWidgets('tapping a file and picking Not wanted writes that index', (
    tester,
  ) async {
    final client = await _pump(
      tester,
      torrents: [_torrent()],
      files: [_file()],
    );
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('movie/a.mkv'));
    await tester.pumpAndSettle();
    expect(find.text('File'), findsOneWidget);

    await tester.tap(find.text('Not wanted'));
    await tester.pumpAndSettle();

    expect(client.wantedWrites, hasLength(1));
    expect(client.wantedWrites.single.$1, 'abcdef0123456789');
    expect(client.wantedWrites.single.$2, [0]);
    expect(client.wantedWrites.single.$3, isFalse);
    expect(client.priorityWrites, isEmpty);
  });

  testWidgets('tapping a file and picking a priority writes that index', (
    tester,
  ) async {
    final client = await _pump(
      tester,
      torrents: [_torrent()],
      files: [_file()],
    );
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('movie/a.mkv'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Low'));
    await tester.pumpAndSettle();

    expect(client.priorityWrites, hasLength(1));
    expect(client.priorityWrites.single.$1, 'abcdef0123456789');
    expect(client.priorityWrites.single.$2, [0]);
    expect(client.priorityWrites.single.$3, TransmissionFilePriority.low);
    expect(client.wantedWrites, isEmpty);
  });

  testWidgets('a failed files read is an inline failure with Retry', (
    tester,
  ) async {
    await _pump(
      tester,
      torrents: [_torrent()],
      filesError: const TransmissionException(
        'Transmission did not answer.',
        reason: ServiceFailureReason.unreachable,
      ),
    );
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();

    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('files are not shown'), findsOneWidget);
  });

  testWidgets('the Trackers tab shows the announce words and unknown '
      'counts as an em dash', (tester) async {
    await _pump(
      tester,
      torrents: [_torrent()],
      trackers: [
        _tracker(),
        _tracker(
          announce: 'http://backup.test/announce',
          host: 'backup.test',
          isBackup: true,
          hasAnnounced: false,
          lastAnnounceResult: '',
          seederCount: -1,
        ),
      ],
    );
    await tester.tap(find.text('Trackers'));
    await tester.pumpAndSettle();

    expect(find.text('http://tracker.test/announce'), findsOneWidget);
    expect(find.textContaining('Last announce failed'), findsWidgets);
    expect(find.text('connection refused'), findsOneWidget);
    // The known swarm figure stays a figure; the unknown ones read as the
    // em dash, never -1 or 0.
    expect(find.text('12'), findsWidgets);
    expect(find.text('-1'), findsNothing);
    expect(find.textContaining('Not announced yet'), findsOneWidget);
    expect(find.textContaining('Backup tracker'), findsOneWidget);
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
