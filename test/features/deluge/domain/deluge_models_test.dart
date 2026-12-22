import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/domain/models/deluge_models.dart';

import '../../../test_helpers/fake_deluge_web.dart';

const _readAt = 1797890000;

DelugeTorrent _torrent(Map<String, Object?> fields) => DelugeTorrent.fromJson(
  'abc',
  {'name': 'A torrent', 'state': 'Downloading', ...fields},
  readAt: _readAt,
);

void main() {
  group('a torrent off a real 2.2.0', () {
    late Map<String, DelugeTorrent> torrents;

    setUpAll(() {
      final ui = delugeFixture('update_ui') as Map<String, dynamic>;
      torrents = {
        for (final MapEntry(:key, :value) in (ui['torrents'] as Map).entries)
          '${(value as Map)['name']}': DelugeTorrent.fromJson(
            '$key',
            value.cast<String, dynamic>(),
            readAt: _readAt,
          ),
      };
    });

    test('percent becomes a fraction', () {
      expect(torrents['pack']!.progress, 1);
      expect(torrents['show']!.progress, closeTo(0.2022, 0.0001));
    });

    test('an age becomes a date, and "never" stays never', () {
      expect(torrents['show']!.lastTransferDate, _readAt - 315);
      expect(torrents['pack']!.lastTransferDate, 0);
    });

    test('no estimate is not "arriving now"', () {
      // On the wire it is 0.
      expect(torrents['show']!.eta, -1);
      expect(torrents['show']!.etaLabel, 'Unknown');
    });

    test('a magnet without its metadata says what it is doing', () {
      final magnet = torrents['Some Magnet']!;
      expect(magnet.fetchesMetadata, isTrue);
      expect(magnet.stateLabel, 'Fetching metadata');
    });

    test('no label is no label', () {
      expect(torrents['pack']!.label, 'movies');
      expect(torrents['solo.iso']!.label, isEmpty);
    });

    test('its limits are KiB per second, with -1 for none', () {
      expect(torrents['pack']!.downloadLimitKb, 100);
      expect(torrents['pack']!.downloadLimitLabel, '100\u00A0KB/\u2060s');
      expect(torrents['show']!.downloadLimitLabel, 'No limit');
    });
  });

  group('the state in words', () {
    test('the two waits of the one word Queued are told apart', () {
      expect(
        _torrent({'state': 'Queued', 'is_finished': true}).stateLabel,
        'Queued to seed',
      );
      expect(
        _torrent({'state': 'Queued', 'total_size': 5}).stateLabel,
        'Queued',
      );
    });

    test('a stop is Stopped, never Paused', () {
      expect(_torrent({'state': 'Paused'}).stateLabel, 'Stopped');
    });

    test('a state this app has no name for is not a fault', () {
      final torrent = _torrent({'state': 'Pondering', 'total_size': 5});
      expect(torrent.state, DelugeState.unknown);
      expect(torrent.warning, isNull);
      expect(torrent.isIncoming, isFalse);
    });
  });

  group('what went wrong', () {
    test("an error carries the daemon's sentence", () {
      expect(
        _torrent({'state': 'Error', 'message': 'No space left'}).warning,
        'No space left',
      );
      expect(_torrent({'state': 'Error', 'message': 'OK'}).warning, 'Error');
    });

    test('a dead tracker is not a fault while bytes or peers are there', () {
      const failed = {
        'tracker_status': 'Error: Host not found',
        'total_size': 5,
      };
      expect(_torrent(failed).warning, 'Tracker error: Host not found');
      expect(_torrent({...failed, 'num_seeds': 1}).warning, isNull);
      expect(
        _torrent({...failed, 'download_payload_rate': 100}).warning,
        isNull,
      );
      expect(_torrent({...failed, 'state': 'Paused'}).warning, isNull);
    });

    test('a seeding torrent needs its tracker only when it is private', () {
      const seeding = {
        'state': 'Seeding',
        'is_finished': true,
        'tracker_status': 'Error: unregistered torrent',
        'total_size': 5,
      };
      expect(_torrent(seeding).warning, isNull);
      expect(
        _torrent({...seeding, 'private': true}).warning,
        'Tracker error: unregistered torrent',
      );
    });
  });

  group('the ratio', () {
    test('is a figure, infinite or unknown', () {
      expect(_torrent({'ratio': 1.236}).ratioLabel, '1.24');
      expect(_torrent({'ratio': -1.0, 'total_uploaded': 10}).ratioLabel, '∞');
      expect(_torrent({'ratio': -1.0}).ratioLabel, '—');
    });
  });

  group('files', () {
    test('padding is not a file, and the rest keep their index', () {
      final files = delugeFilesFromJson(const {
        'files': [
          {'index': 0, 'path': 'pack/a.mkv', 'size': 10},
          {'index': 1, 'path': 'pack/.pad/54', 'size': 54},
          {'index': 2, 'path': 'pack/b.srt', 'size': 3},
        ],
        'file_progress': [1.0, 0.0, 0.5],
        'file_priorities': [7, 0, 1],
      });

      expect(files.map((f) => f.index), [0, 2]);
      expect(files.map((f) => f.priority), [
        DelugeFilePriority.high,
        DelugeFilePriority.low,
      ]);
      expect(files.last.progress, 0.5);
    });

    test('a magnet without metadata has none', () {
      expect(delugeFilesFromJson(const {'files': []}), isEmpty);
      expect(delugeFilesFromJson(const {}), isEmpty);
    });
  });

  group('the settings', () {
    test('a daemon with no limit says -1, not 0', () {
      final session = DelugeSession.fromConfig(
        (delugeFixture('config_values') as Map).cast<String, dynamic>(),
        version: '2.2.0',
        activePort: 51765,
      );
      expect(session.downloadLimitKb, -1);
      expect(session.maxConnections, 200);
      expect(session.maxConnectionsPerTorrent, -1);
      expect(session.randomPort, isTrue);
      expect(session.activePort, 51765);
      expect(session.stopSeedRatio, 2.0);
    });

    test('a key the daemon does not know is unknown, not off', () {
      final session = DelugeSession.fromConfig(const {});
      expect(session.maxActiveSeeding, isNull);
      expect(session.encryptionIn, isNull);
      expect(session.listenPort, isNull);
    });

    test('every key asked for is one a real daemon answers', () {
      final config = delugeFixture('config_values') as Map;
      expect(config.keys.toSet(), DelugeSession.configKeys.toSet());
    });
  });
}
