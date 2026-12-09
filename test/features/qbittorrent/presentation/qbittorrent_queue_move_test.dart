import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_client.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/queue_order.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_actions.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';

class _QueueService extends QbittorrentService {
  _QueueService({this.error})
    : super(QbittorrentClient(url: 'https://qb.test'));

  /// What the write throws, when it does.
  final Object? error;
  final List<QbittorrentQueueMove> moves = [];

  @override
  Future<void> moveInQueue(
    List<String> hashes,
    QbittorrentQueueMove move,
  ) async {
    moves.add(move);
    if (error case final error?) throw error;
  }
}

DioException _refused(int status) => DioException(
  requestOptions: RequestOptions(path: '/api/v2/torrents/increasePrio'),
  response: Response<void>(
    requestOptions: RequestOptions(path: '/api/v2/torrents/increasePrio'),
    statusCode: status,
  ),
);

/// The runner, driven from a real context, over a list something watches: the
/// read-back can only be seen when the read has a listener, as it has on the
/// queue and the torrent's page.
Future<({_QueueService service, List<int> reads})> _pump(
  WidgetTester tester, {
  Object? error,
}) async {
  final service = _QueueService(error: error);
  final reads = <int>[];
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        qbittorrentServiceProvider.overrideWith((ref) => service),
        allTorrentsProvider.overrideWith((ref) async {
          reads.add(1);
          return <Torrent>[];
        }),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              ref.watch(allTorrentsProvider);
              return TextButton(
                onPressed: () => runTorrentQueueMove(
                  context,
                  ref,
                  action: (service) =>
                      service.moveInQueue(['abc'], QbittorrentQueueMove.up),
                  successMessage: 'Moved up one place',
                ),
                child: const Text('Move up'),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (service: service, reads: reads);
}

void main() {
  testWidgets('a move says what it did, and the list is read again', (
    tester,
  ) async {
    final harness = await _pump(tester);
    final before = harness.reads.length;

    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();

    expect(harness.service.moves, [QbittorrentQueueMove.up]);
    expect(find.text('Moved up one place'), findsOneWidget);
    expect(harness.reads.length, greaterThan(before));
  });

  // WebUI API, the four priority sections: "409 | Torrent queueing is not
  // enabled". That is a setting, not a fault: it reads calm, names the setting,
  // and offers no Retry (a move sent twice moves a torrent two places).
  testWidgets('the 409 names qBittorrent\'s queueing setting, calmly', (
    tester,
  ) async {
    final harness = await _pump(tester, error: _refused(409));
    final before = harness.reads.length;

    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('qBittorrent is not ordering its queue'),
      findsOneWidget,
    );
    expect(find.textContaining('Torrent queueing'), findsOneWidget);
    expect(find.textContaining('Could not move the torrent'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    // Read again: the controls ask the list whether queueing is on.
    expect(harness.reads.length, greaterThan(before));
  });

  testWidgets('a failure that may have landed is read back and not resent', (
    tester,
  ) async {
    final harness = await _pump(tester, error: _refused(500));
    final before = harness.reads.length;

    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not move the torrent'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(harness.service.moves, [QbittorrentQueueMove.up]);
    expect(harness.reads.length, greaterThan(before));
  });
}
