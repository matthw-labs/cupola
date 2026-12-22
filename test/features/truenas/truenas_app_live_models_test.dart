import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';

import '../../test_helpers/fixtures.dart';

void main() {
  group('TrueNasAppStats, from the app.stats frame', () {
    final fields = jsonFixtureMap(
      'truenas/app_stats_event.json',
    )['params']['fields'];

    test('reads one app of the list by name', () {
      final stats = TrueNasAppStats.forApp(fields, 'jellyfin')!;
      expect(stats.appName, 'jellyfin');
      expect(stats.cpuPercent, closeTo(3.4167, 1e-9));
      expect(stats.memoryBytes, 642252800);
      expect(stats.blkioReadBytes, 10485760);
      expect(stats.blkioWriteBytes, 2097152);
    });

    test('sums the rates over every interface, and receive plus transmit', () {
      final stats = TrueNasAppStats.forApp(fields, 'jellyfin')!;
      expect(stats.rxBytesPerSecond, 1048576 + 2048);
      expect(stats.txBytesPerSecond, 65536 + 1024);
      expect(stats.networkBytesPerSecond, 1048576 + 2048 + 65536 + 1024);
    });

    test('a stopped app with no interface has no network figure', () {
      final stats = TrueNasAppStats.forApp(fields, 'plex')!;
      expect(stats.rxBytesPerSecond, isNull);
      expect(stats.txBytesPerSecond, isNull);
      expect(stats.networkBytesPerSecond, isNull);
    });

    test('an app the list does not name is null, not a zero', () {
      expect(TrueNasAppStats.forApp(fields, 'sonarr'), isNull);
      expect(TrueNasAppStats.forApp(null, 'jellyfin'), isNull);
    });

    test('a figure the element lacks is null, and the rest still reads', () {
      final stats = TrueNasAppStats.tryFromJson({
        'app_name': 'bare',
        'cpu_usage': 12,
        'networks': [
          {'interface_name': 'eth0', 'rx_bytes': 5},
        ],
      })!;
      expect(stats.cpuPercent, 12.0);
      expect(stats.memoryBytes, isNull);
      expect(stats.blkioReadBytes, isNull);
      expect(stats.rxBytesPerSecond, 5);
      expect(stats.txBytesPerSecond, isNull);
    });

    test('an element with no app name is no stats at all', () {
      expect(TrueNasAppStats.tryFromJson({'cpu_usage': 1}), isNull);
      expect(TrueNasAppStats.tryFromJson('not a map'), isNull);
    });
  });

  group('TrueNasLogLine, from the container_log_follow frame', () {
    final fields = jsonFixtureMap(
      'truenas/container_log_follow_event.json',
    )['params']['fields'];

    test('reads the text and cuts nanoseconds to microseconds', () {
      final line = TrueNasLogLine.tryFromFields(fields)!;
      expect(line.text, '[WRN] Slow metadata lookup took 4s');
      expect(line.timestamp, DateTime.utc(2026, 12, 7, 21, 41, 7, 123, 456));
    });

    test('a line with no timestamp keeps its text', () {
      final line = TrueNasLogLine.tryFromFields({
        'data': 'plain line   ',
        'timestamp': null,
      })!;
      expect(line.text, 'plain line');
      expect(line.timestamp, isNull);
    });

    test('a frame with no fields is no line', () {
      expect(TrueNasLogLine.tryFromFields(null), isNull);
      expect(TrueNasLogLine.tryFromFields('text'), isNull);
    });

    test('a level is flagged by how the line writes it', () {
      bool flagged(String text) => TrueNasLogLine(text: text).flagged;
      // Bracketed, any case.
      expect(flagged('[Warn] disk slow'), isTrue);
      expect(flagged('[warn] disk slow'), isTrue);
      expect(flagged('[ERR] failed'), isTrue);
      // logfmt and JSON, any case.
      expect(flagged('ts=1 level=error msg=failed'), isTrue);
      expect(flagged('ts=1 level=warn msg=slow'), isTrue);
      expect(flagged('{"level":"error","msg":"failed"}'), isTrue);
      // Bare, in capitals only.
      expect(flagged('WARNING: disk slow'), isTrue);
      expect(flagged('ERROR failed'), isTrue);
      // Lowercase bare words never count.
      expect(flagged('no error found'), isFalse);
      expect(flagged('warning: lowercase is prose'), isFalse);
      expect(flagged('level=info msg="no error found"'), isFalse);
    });

    test('a warning or error level is flagged as a whole token', () {
      bool flagged(String text) => TrueNasLogLine(text: text).flagged;
      for (final text in [
        '[WRN] disk slow',
        '[WARN] disk slow',
        'WARNING: disk slow',
        '[ERR] failed',
        'ERROR failed',
        '[FTL] gone',
        'FATAL gone',
        '[err] lower case',
      ]) {
        expect(flagged(text), isTrue, reason: text);
      }
      for (final text in [
        'errors counted: 0',
        'warned about nothing',
        'FATALITY averted',
        'all good',
        '',
      ]) {
        expect(flagged(text), isFalse, reason: text);
      }
    });
  });

  test('a container row keeps the id the Logs page is keyed by', () {
    final app = TrueNasApp.fromJson({
      'name': 'jellyfin',
      'state': 'RUNNING',
      'active_workloads': {
        'container_details': [
          {'id': 'c1f0', 'service_name': 'jellyfin', 'image': 'jellyfin:1'},
          {'service_name': 'sidecar', 'image': 'busybox'},
        ],
      },
    });
    expect(app.containers[0].id, 'c1f0');
    expect(app.containers[1].id, isNull);
  });

  test('a log keeps its newest lines and drops the oldest past the cap', () {
    var lines = const <TrueNasLogLine>[];
    for (var i = 0; i < 1005; i++) {
      lines = keepNewestLines(
        lines,
        TrueNasLogLine(text: 'line $i'),
        cap: 1000,
      );
    }
    expect(lines, hasLength(1000));
    expect(lines.first.text, 'line 5');
    expect(lines.last.text, 'line 1004');
  });

  test('a replay marker empties the log, so the replayed tail shows once', () {
    var lines = const <TrueNasLogLine>[];
    Map<String, dynamic> line(String text) => {
      'msg': 'added',
      'fields': {'data': text, 'timestamp': null},
    };
    for (final text in ['a', 'b', 'c']) {
      lines = logLinesAfterFrame(lines, line(text), cap: 1000);
    }
    expect([for (final l in lines) l.text], ['a', 'b', 'c']);

    // The reconnect: the marker, then the tail replayed by the server.
    lines = logLinesAfterFrame(lines, {'msg': 'resubscribed'}, cap: 1000);
    expect(lines, isEmpty);
    for (final text in ['a', 'b', 'c', 'd']) {
      lines = logLinesAfterFrame(lines, line(text), cap: 1000);
    }
    expect([for (final l in lines) l.text], ['a', 'b', 'c', 'd']);
  });

  test('a frame that is not a line leaves the lines as they are', () {
    final lines = [const TrueNasLogLine(text: 'kept')];
    final same = logLinesAfterFrame(lines, {'msg': 'added'}, cap: 1000);
    expect(identical(same, lines), isTrue);
  });

  group('logRows, the day headings of a log', () {
    final now = DateTime(2026, 12, 8, 10);
    TrueNasLogLine at(DateTime? when, String text) =>
        TrueNasLogLine(text: text, timestamp: when);
    List<String> shape(List<LogRow> rows) => [
      for (final row in rows)
        switch (row) {
          LogDayRow(:final label) => 'day:$label',
          LogLineRow(:final line) => 'line:${line.text}',
        },
    ];

    test('a log of today alone has no day heading', () {
      final rows = logRows([
        at(DateTime(2026, 12, 8, 9), 'a'),
        at(DateTime(2026, 12, 8, 9, 1), 'b'),
      ], now: now);
      expect(shape(rows), ['line:a', 'line:b']);
    });

    test('two old days then today: three headings, the last Today', () {
      final rows = logRows([
        at(DateTime(2026, 12, 4, 12, 6, 33), 'old one'),
        at(DateTime(2026, 12, 4, 12, 7), 'old two'),
        at(DateTime(2026, 12, 5, 9), 'older'),
        at(DateTime(2026, 12, 8, 8), 'today'),
      ], now: now);
      expect(shape(rows), [
        'day:Fri 4 Dec',
        'line:old one',
        'line:old two',
        'day:Sat 5 Dec',
        'line:older',
        'day:Today',
        'line:today',
      ]);
      expect(rows.whereType<LogDayRow>(), hasLength(3));
    });

    test('a line with no timestamp never starts a day of its own', () {
      final rows = logRows([
        at(DateTime(2026, 12, 4, 12), 'a'),
        at(null, 'no time'),
        at(DateTime(2026, 12, 4, 13), 'b'),
      ], now: now);
      expect(shape(rows), [
        'day:Fri 4 Dec',
        'line:a',
        'line:no time',
        'line:b',
      ]);
    });

    test('an untimed line before the first dated line gets no heading', () {
      final rows = logRows([
        at(null, 'early'),
        at(DateTime(2026, 12, 8, 9), 'today'),
      ], now: now);
      expect(shape(rows), ['line:early', 'line:today']);
    });
  });
}
