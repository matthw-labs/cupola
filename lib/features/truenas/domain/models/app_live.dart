import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// One app's figures from an `app.stats` frame: one element of the frame's
/// `fields` list (`plugins/apps/stats_util.py`, release/25.10.9 and
/// release/25.04.2.6). Rates are per second over the server's interval.
class TrueNasAppStats {
  const TrueNasAppStats({
    required this.appName,
    this.cpuPercent,
    this.memoryBytes,
    this.rxBytesPerSecond,
    this.txBytesPerSecond,
    this.blkioReadBytes,
    this.blkioWriteBytes,
  });

  final String appName;

  /// Percent of the whole machine, so it can pass 100 on a many-core host.
  final double? cpuPercent;
  final int? memoryBytes;

  /// Summed over the app's interfaces. Null when no interface carried a figure.
  final double? rxBytesPerSecond;
  final double? txBytesPerSecond;
  final int? blkioReadBytes;
  final int? blkioWriteBytes;

  /// Receive plus transmit, the figure the app page shows as its network rate.
  double? get networkBytesPerSecond {
    final rx = rxBytesPerSecond;
    final tx = txBytesPerSecond;
    if (rx == null && tx == null) return null;
    return (rx ?? 0) + (tx ?? 0);
  }

  /// Null when the element has no app name: nothing to attribute it to.
  static TrueNasAppStats? tryFromJson(Object? raw) {
    final json = mapOrNull(raw);
    if (json == null) return null;
    final name = stringOrNull(json['app_name'])?.trim();
    if (name == null || name.isEmpty) return null;

    final blkio = mapOrNull(json['blkio']);
    double? rx;
    double? tx;
    for (final network in _rows(json['networks'])) {
      final received = doubleOrNull(network['rx_bytes']);
      final sent = doubleOrNull(network['tx_bytes']);
      if (received != null) rx = (rx ?? 0) + received;
      if (sent != null) tx = (tx ?? 0) + sent;
    }
    return TrueNasAppStats(
      appName: name,
      cpuPercent: doubleOrNull(json['cpu_usage']),
      memoryBytes: intOrNull(json['memory']),
      rxBytesPerSecond: rx,
      txBytesPerSecond: tx,
      blkioReadBytes: intOrNull(blkio?['read']),
      blkioWriteBytes: intOrNull(blkio?['write']),
    );
  }

  /// The element of a frame's `fields` list for [appName], or null.
  static TrueNasAppStats? forApp(Object? fields, String appName) {
    if (fields is! List) return null;
    for (final item in fields) {
      final stats = tryFromJson(item);
      if (stats != null && stats.appName == appName) return stats;
    }
    return null;
  }
}

List<Map<String, dynamic>> _rows(Object? value) {
  if (value is! List) return const [];
  return [for (final item in value) ?mapOrNull(item)];
}

/// One line of `app.container_log_follow`: `fields` is `{data, timestamp}`
/// (`plugins/apps/logs.py`). [timestamp] is the line's own, null when the
/// server sent none.
class TrueNasLogLine {
  const TrueNasLogLine({required this.text, this.timestamp});

  final DateTime? timestamp;
  final String text;

  /// A warning or error level, by what the line says of it:
  ///  * a bracketed level in any case: `[warn]`, `[Warn]`, `[ERR]`;
  ///  * a bare level word in capitals only: `WARNING:`, `ERROR`, `FATAL`;
  ///  * a logfmt or JSON level in any case: `level=error`, `"level":"warn"`.
  /// A lowercase bare word never counts (`no error found` is not flagged), and
  /// neither does a word inside another (`errors`, `FATALITY`).
  bool get flagged =>
      _levelInAnyCase.hasMatch(text) || _levelInCapitals.hasMatch(text);

  /// Null when the frame carries no fields to read a line from.
  static TrueNasLogLine? tryFromFields(Object? fields) {
    final json = mapOrNull(fields);
    if (json == null) return null;
    final data = stringOrNull(json['data']) ?? '';
    return TrueNasLogLine(
      text: data.trimRight(),
      timestamp: _timestampOf(stringOrNull(json['timestamp'])),
    );
  }
}

const _levels = r'(?:wrn|warn|warning|err|error|ftl|fatal)';

/// The levels a line writes in brackets or as a logfmt or JSON value: any case.
final _levelInAnyCase = RegExp(
  '\\[$_levels\\]'
  '|(?<![A-Za-z0-9])level\\s*=\\s*"?$_levels(?![A-Za-z0-9])'
  '|"level"\\s*:\\s*"$_levels"',
  caseSensitive: false,
);

/// A bare level word, in capitals only: `WARNING: disk slow`, `FATAL`.
final _levelInCapitals = RegExp(
  r'(?<![A-Za-z0-9])(WRN|WARN|WARNING|ERR|ERROR|FTL|FATAL)(?![A-Za-z0-9])',
);

/// Docker stamps nanoseconds; Dart keeps six digits. Cut the rest so the line
/// keeps its time instead of losing it to a failed parse.
final _nanoseconds = RegExp(r'(\.\d{6})\d+');

DateTime? _timestampOf(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) return null;
  return DateTime.tryParse(text.replaceFirstMapped(_nanoseconds, (m) => m[1]!));
}

/// [lines] with [line] added at the end and the oldest dropped past [cap].
List<TrueNasLogLine> keepNewestLines(
  List<TrueNasLogLine> lines,
  TrueNasLogLine line, {
  required int cap,
}) {
  final next = [...lines, line];
  return next.length > cap ? next.sublist(next.length - cap) : next;
}

/// One row of a Logs page: a day heading, or a line.
sealed class TrueNasLogRow {
  const TrueNasLogRow();
}

/// The heading of a day: `Today`, or the day's name and date (`Fri 4 Dec`,
/// with the year when it is not this year).
final class TrueNasLogDayRow extends TrueNasLogRow {
  const TrueNasLogDayRow(this.label);

  final String label;
}

final class TrueNasLogLineRow extends TrueNasLogRow {
  const TrueNasLogLineRow(this.line);

  final TrueNasLogLine line;
}

/// The rows of a log, in order. A day heading goes before the first line of
/// each local day that is not today, and before today's first line when an
/// earlier day precedes it, so a log of today alone has no heading. A line
/// with no timestamp belongs to the day before it and never starts one.
List<TrueNasLogRow> logRows(
  List<TrueNasLogLine> lines, {
  required DateTime now,
}) {
  final clock = now.toLocal();
  final today = DateTime(clock.year, clock.month, clock.day);
  final rows = <TrueNasLogRow>[];
  DateTime? day;
  for (final line in lines) {
    final at = line.timestamp?.toLocal();
    if (at == null) {
      rows.add(TrueNasLogLineRow(line));
      continue;
    }
    final here = DateTime(at.year, at.month, at.day);
    if (here != day) {
      final isToday = here == today;
      // A first day that is today has nothing to set it apart from.
      if (day != null || !isToday) {
        rows.add(
          TrueNasLogDayRow(
            isToday ? 'Today' : formatShortDay(here, now: clock),
          ),
        );
      }
      day = here;
    }
    rows.add(TrueNasLogLineRow(line));
  }
  return rows;
}
