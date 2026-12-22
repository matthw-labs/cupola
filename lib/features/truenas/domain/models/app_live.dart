import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/log_line.dart';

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
    for (final network in mapRows(json['networks'])) {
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

/// One line of `app.container_log_follow`: `fields` is `{data, timestamp}`
/// (`plugins/apps/logs.py`).
class TrueNasLogLine extends LogLine {
  const TrueNasLogLine({required super.text, super.timestamp});

  /// Null when the frame carries no fields to read a line from.
  static TrueNasLogLine? tryFromFields(Object? fields) {
    final json = mapOrNull(fields);
    if (json == null) return null;
    final data = stringOrNull(json['data']) ?? '';
    return TrueNasLogLine(
      text: data.trimRight(),
      timestamp: parseLogTimestamp(stringOrNull(json['timestamp'])),
    );
  }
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
