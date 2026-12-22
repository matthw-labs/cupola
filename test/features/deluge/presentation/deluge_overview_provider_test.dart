import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/presentation/deluge_overview_provider.dart';

final _now = DateTime(2026, 12, 21, 21);

DelugeTorrent _torrent(
  String name, {
  String state = 'Seeding',
  Map<String, Object?> more = const {},
}) => DelugeTorrent.fromJson('hash-$name', {
  'name': name,
  'state': state,
  'message': 'OK',
  'progress': state == 'Downloading' ? 40.0 : 100.0,
  'total_size': 1024 * 1024 * 1024,
  'is_finished': state != 'Downloading',
  'ratio': 1.4,
  'num_peers': 1,
  ...more,
}, readAt: _now.millisecondsSinceEpoch ~/ 1000);

DelugeSession _session([Map<String, dynamic> config = const {}]) =>
    DelugeSession.fromConfig(
      {
        'download_location': '/downloads',
        'max_download_speed': -1.0,
        'max_upload_speed': 500.0,
        ...config,
      },
      version: '2.2.0',
      activePort: 58291,
    );

DelugeSessionFact _fact(
  String label, {
  Map<String, dynamic> stats = const {'free_space': 5 * 1024 * 1024 * 1024},
  Map<String, dynamic> totals = const {},
  DelugeSession? session,
}) => delugeSessionFacts(
  session ?? _session(),
  stats: DelugeStats.fromJson(stats),
  totals: DelugeSessionTotals.fromJson(totals),
).singleWhere((fact) => fact.label == label);

void main() {
  group('delugeTransferring', () {
    test('ranks what cannot go on, then transfers, then what uploads, then '
        'the rest', () {
      final ranked = delugeTransferring(now: _now, [
        _torrent('idle seed'),
        _torrent('uploading', more: const {'upload_payload_rate': 900}),
        _torrent('downloading', state: 'Downloading'),
        _torrent('broken', state: 'Error', more: const {'message': 'No space'}),
        _torrent(
          'stuck',
          state: 'Downloading',
          more: const {
            'download_payload_rate': 0,
            'time_since_transfer': 7200,
            'active_time': 7200,
          },
        ),
      ]);

      expect(
        [for (final t in ranked) t.name],
        ['broken', 'stuck', 'downloading', 'uploading', 'idle seed'],
      );
    });

    test('keeps the daemon\'s own queue inside a rank, and names the finished '
        'ones, which sit outside it, in one order', () {
      final ranked = delugeTransferring(now: _now, [
        _torrent('second', state: 'Downloading', more: const {'queue': 1}),
        _torrent('first', state: 'Downloading', more: const {'queue': 0}),
        _torrent('b seed', more: const {'queue': -1}),
        _torrent('a seed', more: const {'queue': -1}),
      ]);

      expect(
        [for (final t in ranked) t.name],
        ['first', 'second', 'a seed', 'b seed'],
      );
    });

    test('caps the sample', () {
      expect(
        delugeTransferring(now: _now, [
          for (var i = 0; i < 9; i++) _torrent('$i'),
        ]),
        hasLength(delugeTransferringLimit),
      );
    });
  });

  test('the transfer line counts downloads and seeds apart, and a source that '
      'did not answer reads a dash', () {
    expect(delugeTransferringSubtitle(null), '—');
    expect(
      delugeTransferringSubtitle(const []),
      '0 downloading\u00A0· 0 seeding',
    );
    expect(
      delugeTransferringSubtitle([
        _torrent('a', state: 'Downloading'),
        _torrent('b'),
        _torrent('c'),
        _torrent('d', state: 'Paused'),
      ]),
      '1 downloading\u00A0· 2 seeding',
    );
  });

  group('delugeLabelTallies', () {
    DelugeSnapshot snapshot(List<String>? labels, List<String> worn) =>
        DelugeSnapshot(
          torrents: [
            for (final (i, label) in worn.indexed)
              _torrent('$i', more: {'label': label}),
          ],
          stats: DelugeStats.fromJson(const {}),
          labels: labels,
        );

    test('a plugin that is off is not a daemon with no labels', () {
      expect(delugeLabelTallies(snapshot(null, ['movies'])), isNull);
      expect(delugeLabelTallies(snapshot(const [], [''])), isEmpty);
    });

    test('a label nobody wears is still a label; busiest first, then by '
        'name', () {
      expect(
        delugeLabelTallies(
          snapshot(const ['zeta', 'books', 'movies'], ['movies', '', 'movies']),
        ),
        const [
          DelugeLabelTally(label: 'movies', count: 2),
          DelugeLabelTally(label: 'books', count: 0),
          DelugeLabelTally(label: 'zeta', count: 0),
        ],
      );
    });

    test('a count is spoken as a noun', () {
      expect(
        const DelugeLabelTally(label: 'tv', count: 1).spoken,
        'tv, 1 torrent',
      );
      expect(
        const DelugeLabelTally(label: 'tv', count: 4).spoken,
        'tv, 4 torrents',
      );
    });
  });

  group('delugeSessionFacts', () {
    test('the session totals lead, as the other torrent clients\' do', () {
      final facts = delugeSessionFacts(
        _session(),
        stats: DelugeStats.fromJson(const {}),
        totals: DelugeSessionTotals.fromJson(const {
          'total_payload_download': 2 * 1024 * 1024 * 1024,
          'total_payload_upload': 1024 * 1024 * 1024,
        }),
      );
      expect(
        [for (final fact in facts.take(3)) fact.titleLine],
        [
          'Downloaded this session\u00A0· 2.0\u00A0GB',
          'Uploaded this session\u00A0· 1.0\u00A0GB',
          'Session ratio\u00A0· 0.50',
        ],
      );
    });

    test('a limit is a choice, printed in Deluge\'s unit and never an '
        'alarm', () {
      expect(_fact('Download limit').value, 'Not limited');
      expect(_fact('Upload limit').value, '500\u00A0KB/\u2060s');
      expect(_fact('Upload limit').tone, StatusTone.neutral);
    });

    test('nobody having called yet is not a closed port', () {
      final quiet = _fact('Incoming connections');
      expect(quiet.value, 'None yet');
      expect(quiet.detail, 'port 58291');
      expect(quiet.tone, StatusTone.neutral);
      expect(
        _fact(
          'Incoming connections',
          stats: const {'has_incoming_connections': 1},
        ).value,
        'Arriving',
      );
    });

    test('free space nobody measured is a dash, a full disk is a fault', () {
      final unknown = _fact('Free space', stats: const {});
      expect(unknown.value, '—');
      expect(unknown.tone, StatusTone.neutral);

      final full = _fact('Free space', stats: const {'free_space': 0});
      expect(full.value, isNot('—'));
      expect(full.tone, StatusTone.warning);
      expect(full.detail, '/downloads');
    });

    test('a daemon that named no folder says so', () {
      expect(
        _fact(
          'Free space',
          session: _session(const {'download_location': ''}),
        ).detail,
        'download folder unknown',
      );
    });
  });

  group('delugeFinishedToday', () {
    final now = DateTime(2026, 10, 12, 9);
    int seconds(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;
    DelugeTorrent done(String name, DateTime? at) =>
        _torrent(name, more: {'completed_time': at == null ? 0 : seconds(at)});

    test('takes the local calendar day, newest first, and never an unfinished '
        'one', () {
      final items = delugeFinishedToday([
        done('just after midnight', DateTime(2026, 10, 12, 0, 1)),
        done('last night', DateTime(2026, 10, 11, 23, 59)),
        done('this morning', DateTime(2026, 10, 12, 8)),
        done('never', null),
      ], now: now);

      expect(
        [for (final item in items) item.name],
        ['this morning', 'just after midnight'],
      );
    });

    test('caps the rows', () {
      expect(
        delugeFinishedToday([
          for (var i = 0; i < 6; i++) done('$i', DateTime(2026, 10, 12, i)),
        ], now: now),
        hasLength(delugeFinishedTodayLimit),
      );
    });

    test('a row is size, age and what it does now, with its ratio', () {
      final item = delugeFinishedToday([
        done('Sintel', DateTime(2026, 10, 12, 7)),
      ], now: now).single;

      expect(item.detail, contains('seeding'));
      expect(item.ratioLabel, 'ratio 1.40');
      expect(item.tone, StatusTone.success);
      expect(item.spoken, startsWith('Sintel, '));
    });
  });
}
