import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/deluge/domain/deluge_tone.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';

DelugeTorrent _torrent(
  String state, [
  Map<String, Object?> fields = const {},
]) => DelugeTorrent.fromJson('abc', {
  'name': 'A torrent',
  'state': state,
  'total_size': 1024,
  ...fields,
}, readAt: 1797890000);

DelugeTracker _tracker(Map<String, Object?> fields) =>
    DelugeTracker.fromJson({'url': 'https://t.example/announce', ...fields});

void main() {
  group('a torrent', () {
    test('seeding is the one state that reads green', () {
      expect(delugeTorrentTone(_torrent('Seeding')), StatusTone.success);
    });

    test('work in flight, and waiting for it, are blue', () {
      for (final state in [
        'Downloading',
        'Checking',
        'Allocating',
        'Moving',
        'Queued',
      ]) {
        expect(delugeTorrentTone(_torrent(state)), StatusTone.info);
      }
    });

    test('a deliberate stop is backlog, never a fault', () {
      expect(delugeTorrentTone(_torrent('Paused')), StatusTone.neutral);
    });

    test('a state with no name claims nothing', () {
      expect(delugeTorrentTone(_torrent('Pondering')), StatusTone.neutral);
    });

    test('an error and a dead tracker are amber', () {
      expect(
        delugeTorrentTone(_torrent('Error', {'message': 'No space left'})),
        StatusTone.warning,
      );
      expect(
        delugeTorrentTone(
          _torrent('Downloading', {'tracker_status': 'Error: timed out'}),
        ),
        StatusTone.warning,
      );
    });

    test('no state is ever red: the daemon answered', () {
      for (final state in DelugeState.values) {
        expect(
          delugeTorrentTone(_torrent(state.wire)),
          isNot(StatusTone.error),
          reason: state.name,
        );
      }
    });
  });

  group('a tracker', () {
    test('that failed is amber, that answered is green', () {
      expect(delugeTrackerTone(_tracker({'fails': 2})), StatusTone.warning);
      expect(
        delugeTrackerTone(_tracker({'verified': true})),
        StatusTone.success,
      );
    });

    test('announcing now is blue, before the first announce neutral', () {
      expect(delugeTrackerTone(_tracker({'updating': true})), StatusTone.info);
      expect(delugeTrackerTone(_tracker({})), StatusTone.neutral);
    });
  });
}
