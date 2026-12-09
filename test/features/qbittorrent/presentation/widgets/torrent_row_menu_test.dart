import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_client.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/queue_order.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_row_menu.dart';

import '../../../../test_helpers/tooltip_finders.dart';

/// A service that records what the menu asked it to do.
class _RecordingQbittorrent extends QbittorrentService {
  _RecordingQbittorrent() : super(QbittorrentClient(url: 'https://qb.test'));

  final List<String> paused = [];
  final List<String> resumed = [];
  final List<String> rechecked = [];
  final List<String> reannounced = [];
  final List<(List<String>, bool)> removed = [];
  final List<QbittorrentQueueMove> moves = [];

  @override
  Future<void> pauseTorrents(List<String> hashes) async =>
      paused.addAll(hashes);

  @override
  Future<void> resumeTorrents(List<String> hashes) async =>
      resumed.addAll(hashes);

  @override
  Future<void> recheck(String hash) async => rechecked.add(hash);

  @override
  Future<void> reannounce(List<String> hashes) async =>
      reannounced.addAll(hashes);

  @override
  Future<void> moveInQueue(
    List<String> hashes,
    QbittorrentQueueMove move,
  ) async => moves.add(move);

  @override
  Future<void> deleteTorrents(
    List<String> hashes, {
    bool deleteFiles = false,
  }) async => removed.add((hashes, deleteFiles));
}

Torrent _torrent({String state = 'downloading'}) => Torrent.fromJson({
  'hash': 'abc123',
  'name': 'Big Buck Bunny',
  'state': state,
  'size': 1024 * 1024 * 1024,
  'progress': 0.4,
});

Future<_RecordingQbittorrent> _pump(
  WidgetTester tester, {
  String state = 'downloading',
  bool queueOrdering = false,
}) async {
  final service = _RecordingQbittorrent();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [qbittorrentServiceProvider.overrideWith((ref) => service)],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: TorrentRowMenu(
            torrent: _torrent(state: state),
            queueOrdering: queueOrdering,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return service;
}

void main() {
  // The queue's other three clients all act on a row in place; qBittorrent's
  // commands were only behind the torrent's page and its Actions tab.
  testWidgets('the row menu offers the four commands, Remove last', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
    await tester.pumpAndSettle();

    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Force recheck'), findsOneWidget);
    expect(find.text('Look for peers again'), findsOneWidget);
    expect(find.text('Remove…'), findsOneWidget);
  });

  testWidgets('a stopped torrent offers Resume', (tester) async {
    await _pump(tester, state: 'pausedDL');
    await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
    await tester.pumpAndSettle();

    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Stop'), findsNothing);
  });

  testWidgets('Stop stops that torrent, in place', (tester) async {
    final service = await _pump(tester);
    await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();

    expect(service.paused, ['abc123']);
    expect(find.text('Stopped'), findsOneWidget);
  });

  testWidgets('the commands reach the torrent the row is about', (
    tester,
  ) async {
    final service = await _pump(tester);
    await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Look for peers again'));
    await tester.pumpAndSettle();
    expect(service.reannounced, ['abc123']);

    await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Force recheck'));
    await tester.pumpAndSettle();
    expect(service.rechecked, ['abc123']);
  });

  testWidgets('Remove asks first, keeps the files, and says what it did', (
    tester,
  ) async {
    final service = await _pump(tester);
    await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove…'));
    await tester.pumpAndSettle();

    expect(find.text('Remove torrent?'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Remove torrent'), findsOneWidget);
    // The files are a separate, off-by-default choice, in the one dialog the
    // page and the selection bar open too.
    expect(
      find.widgetWithText(FilledButton, 'Remove torrent and files'),
      findsNothing,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Remove torrent'));
    await tester.pumpAndSettle();

    expect(service.removed.single.$1, ['abc123']);
    expect(service.removed.single.$2, isFalse);
    expect(find.text('Removed'), findsOneWidget);
  });

  // WebUI API: the four priority endpoints answer 409 when queueing is off, so
  // the moves appear only when the list proves the server has a queue to order.
  group('the queue moves', () {
    testWidgets('are offered when the server is ordering its queue', (
      tester,
    ) async {
      await _pump(tester, queueOrdering: true);
      await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
      await tester.pumpAndSettle();

      for (final label in const [
        'Move to top',
        'Move up',
        'Move down',
        'Move to bottom',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
    });

    testWidgets('are withheld when it is not', (tester) async {
      await _pump(tester);
      await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
      await tester.pumpAndSettle();

      expect(find.text('Move to top'), findsNothing);
      expect(find.text('Move up'), findsNothing);
      expect(find.text('Move down'), findsNothing);
      expect(find.text('Move to bottom'), findsNothing);
      // The rest of the menu is untouched by the condition.
      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Remove…'), findsOneWidget);
    });

    testWidgets('Move up moves that torrent, one call', (tester) async {
      final service = await _pump(tester, queueOrdering: true);
      await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move up'));
      await tester.pumpAndSettle();

      expect(service.moves, [QbittorrentQueueMove.up]);
      expect(find.text('Moved up one place'), findsOneWidget);
    });
  });

  testWidgets('ticking the files box changes the words and the write', (
    tester,
  ) async {
    final service = await _pump(tester);
    await tester.tap(find.byUiTooltip('Actions for Big Buck Bunny'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove…'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete files'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Remove torrent and files'),
    );
    await tester.pumpAndSettle();

    expect(service.removed.single.$1, ['abc123']);
    expect(service.removed.single.$2, isTrue);
    expect(find.text('Removed and files deleted'), findsOneWidget);
  });
}
