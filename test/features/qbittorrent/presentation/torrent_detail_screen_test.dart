import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_client.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/queue_order.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/torrent_detail_screen.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';

import '../../../test_helpers/settings_scope.dart';

const _json = {
  'hash': 'abc',
  'name': 'Big Buck Bunny',
  'state': 'downloading',
  'size': 1024 * 1024 * 1024,
  'progress': 0.4,
  'dl_limit': -1,
  'up_limit': -1,
};

/// A torrent whose own limits the page can read.
Torrent _torrent({int dlLimit = -1, int upLimit = -1}) =>
    Torrent.fromJson({..._json, 'dl_limit': dlLimit, 'up_limit': upLimit});

class _RecordingQbittorrent extends QbittorrentService {
  _RecordingQbittorrent() : super(QbittorrentClient(url: 'https://qb.test'));

  final List<int> downloadLimits = [];
  final List<int> uploadLimits = [];
  final List<QbittorrentQueueMove> moves = [];

  @override
  Future<void> moveInQueue(
    List<String> hashes,
    QbittorrentQueueMove move,
  ) async => moves.add(move);

  @override
  Future<void> setDownloadLimit(
    List<String> hashes,
    int limitBytesPerSecond,
  ) async {
    downloadLimits.add(limitBytesPerSecond);
  }

  @override
  Future<void> setUploadLimit(
    List<String> hashes,
    int limitBytesPerSecond,
  ) async {
    uploadLimits.add(limitBytesPerSecond);
  }
}

Future<_RecordingQbittorrent> _openActions(
  WidgetTester tester, {
  required Torrent torrent,
  bool queueing = false,
}) async {
  final service = _RecordingQbittorrent();
  tester.view.physicalSize = const Size(420, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => settingsWith(qbittorrentUrl: 'https://qb.test'),
        ),
        qbittorrentTorrentsProvider.overrideWith(
          (ref, hash) async => [torrent],
        ),
        // The page asks the whole list whether the server is ordering its
        // queue; the fake answer is the same torrent, with or without a place.
        allTorrentsProvider.overrideWith(
          (ref) async => [
            queueing ? Torrent.fromJson({..._json, 'priority': 2}) : torrent,
          ],
        ),
        qbittorrentServiceProvider.overrideWith((ref) => service),
        torrentDetailPollingProvider.overrideWith((ref, hash) {}),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const TorrentDetailScreen(hash: 'abc'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Actions'));
  await tester.pumpAndSettle();
  return service;
}

/// The dialog's one field, scoped to the dialog: the page behind it keeps its
/// own tree.
Finder _field() => find.descendant(
  of: find.byType(AlertDialog),
  matching: find.byType(TextField),
);

String _fieldText(WidgetTester tester) =>
    tester.widget<TextField>(_field()).controller!.text;

void main() {
  // The dialog used to start from 0 whatever the torrent was capped at, and
  // the comment beside it said qBittorrent did not expose the figure. It does:
  // `dl_limit` / `up_limit` are on `/torrents/info`, and the page already had
  // them in hand.
  testWidgets('the limit dialog starts from the torrent, and writes in bytes', (
    tester,
  ) async {
    final service = await _openActions(
      tester,
      torrent: _torrent(dlLimit: 1536 * 1024, upLimit: 512 * 1024),
    );

    await tester.tap(find.text('Download limit'));
    await tester.pumpAndSettle();
    expect(_fieldText(tester), '1536');

    await tester.enterText(_field(), '2048');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    // The API's bytes, from the dialog's KB/s, on the torrent the page is on.
    expect(service.downloadLimits, [2048 * 1024]);
    expect(service.uploadLimits, isEmpty);
  });

  testWidgets('a torrent with no limit opens the field empty', (tester) async {
    await _openActions(tester, torrent: _torrent());
    await tester.tap(find.text('Upload limit'));
    await tester.pumpAndSettle();

    // -1 is qB's "no limit" and 0 a cleared one: neither is a figure to type
    // back, and an empty field is the dialog's own "no limit".
    expect(_fieldText(tester), isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  // WebUI API: the four priority endpoints answer 409 when queueing is off, so
  // the page offers them only when the list shows the server has a queue.
  group('the queue moves', () {
    testWidgets('are offered when the list has a real position', (
      tester,
    ) async {
      await _openActions(tester, torrent: _torrent(), queueing: true);

      for (final label in const [
        'Move to top',
        'Move up',
        'Move down',
        'Move to bottom',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('are withheld when it has none', (tester) async {
      await _openActions(tester, torrent: _torrent());

      expect(find.text('Move to top'), findsNothing);
      expect(find.text('Move to bottom'), findsNothing);
      // The rest of the page is untouched by the condition.
      expect(find.text('Force recheck'), findsOneWidget);
    });

    testWidgets('Move to top moves this torrent', (tester) async {
      final service = await _openActions(
        tester,
        torrent: _torrent(),
        queueing: true,
      );

      await tester.tap(find.text('Move to top'));
      await tester.pumpAndSettle();

      expect(service.moves, [QbittorrentQueueMove.top]);
      expect(find.text('Moved to the top of the queue'), findsOneWidget);
    });
  });
}
