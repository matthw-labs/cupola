import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_torrent_tile.dart';

DelugeTorrent _torrent(String state, [Map<String, Object?> more = const {}]) =>
    DelugeTorrent.fromJson('hash', {
      'name': 'Ubuntu 24.04 LTS',
      'state': state,
      'message': 'OK',
      'progress': 42.0,
      'total_size': 1024 * 1024 * 1024,
      'total_remaining': 512 * 1024 * 1024,
      'download_payload_rate': state == 'Downloading' ? 1024 : 0,
      'upload_payload_rate': state == 'Downloading' ? 256 : 0,
      'eta': 3600,
      'ratio': 1.5,
      'num_peers': 2,
      ...more,
    }, readAt: 0);

Future<DownloadQueueTile> _plateFor(
  WidgetTester tester,
  DelugeTorrent torrent, {
  String? trouble,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      home: Scaffold(
        body: ListView(
          children: [
            DelugeTorrentTile.preview(
              torrent: torrent,
              trouble: trouble ?? torrent.warning,
            ),
          ],
        ),
      ),
    ),
  );
  return tester.widget<DownloadQueueTile>(find.byType(DownloadQueueTile));
}

void main() {
  // The app's own words for Deluge's states, and the tone each takes: red is
  // for a connection that did not answer, and never one of these.
  testWidgets('every state has its word and its tone', (tester) async {
    for (final (state, more, label, tone) in [
      (
        'Downloading',
        const <String, Object?>{},
        'Downloading',
        StatusTone.info,
      ),
      ('Queued', const <String, Object?>{}, 'Queued', StatusTone.info),
      ('Checking', const <String, Object?>{}, 'Checking', StatusTone.info),
      ('Seeding', const {'is_finished': true}, 'Seeding', StatusTone.success),
      ('Paused', const <String, Object?>{}, 'Stopped', StatusTone.neutral),
      (
        'Error',
        const {'message': 'No space left on device'},
        'No space left on device',
        StatusTone.warning,
      ),
    ]) {
      final plate = await _plateFor(tester, _torrent(state, more));
      expect(plate.statusLabel, label);
      expect(plate.statusTone, tone, reason: state);
    }
  });

  testWidgets('a stuck download says so in amber, and keeps the bar where it '
      'stopped', (tester) async {
    final plate = await _plateFor(
      tester,
      _torrent('Downloading', const {'download_payload_rate': 0}),
      trouble: 'Stuck',
    );
    expect(plate.statusLabel, 'Stuck');
    expect(plate.statusTone, StatusTone.warning);
    expect(plate.progress, closeTo(0.42, 0.001));
  });

  testWidgets('the second line is what is left and for how long, or the '
      'ratio once there is nothing left', (tester) async {
    final coming = await _plateFor(tester, _torrent('Downloading'));
    expect(coming.subtitle, startsWith('512\u00A0MB'));
    expect(coming.subtitle, contains('\u00A0· '));

    final done = await _plateFor(
      tester,
      _torrent('Seeding', const {'is_finished': true}),
    );
    expect(done.subtitle, 'Ratio 1.50');
  });

  testWidgets('a torrent with nothing to measure gets no bar', (tester) async {
    for (final torrent in [
      _torrent('Queued'),
      _torrent('Error', const {'message': 'x'}),
      _torrent('Seeding', const {'is_finished': true, 'progress': 100.0}),
      // A magnet still fetching its file list.
      _torrent('Downloading', const {'total_size': 0, 'progress': 0.0}),
    ]) {
      expect((await _plateFor(tester, torrent)).progress, isNull);
    }
    // Stopped, the bar is where it was stopped.
    for (final state in ['Downloading', 'Paused']) {
      expect(
        (await _plateFor(tester, _torrent(state))).progress,
        closeTo(0.42, 0.001),
        reason: state,
      );
    }
  });

  testWidgets('the transfer arrows are spelt out for a screen reader, and a '
      'rate of zero is not drawn', (tester) async {
    final plate = await _plateFor(tester, _torrent('Downloading'));
    expect(
      [for (final metric in plate.metrics) metric.spoken],
      [startsWith('downloading at '), startsWith('uploading at ')],
    );
    expect((await _plateFor(tester, _torrent('Paused'))).metrics, isEmpty);
  });
}
