import 'package:cupola/core/utils/date_format.dart';

/// One line of a container's log, whoever sent it.
class LogLine {
  const LogLine({required this.text, this.timestamp});

  /// Splits the `2026-12-21T21:15:33.676376240Z text` Docker writes when it is
  /// asked for timestamps. A line without one keeps its whole text and has no
  /// time, rather than a time we made up.
  factory LogLine.stamped(String line) {
    final cut = line.indexOf(' ');
    final at = cut < 0 ? line : line.substring(0, cut);
    final timestamp = _dockerStamp.hasMatch(at) ? parseLogTimestamp(at) : null;
    return timestamp == null
        ? LogLine(text: line.trimRight())
        : LogLine(
            timestamp: timestamp,
            text: cut < 0 ? '' : line.substring(cut + 1).trimRight(),
          );
  }

  /// The line's own time, null when the server sent none.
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
}

final _dockerStamp = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d');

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

/// A log's own timestamp, null when it is missing or not one.
DateTime? parseLogTimestamp(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) return null;
  return DateTime.tryParse(text.replaceFirstMapped(_nanoseconds, (m) => m[1]!));
}

/// One row of a log page: a day heading, or a line.
sealed class LogRow {
  const LogRow();
}

/// The heading of a day: `Today`, or the day's name and date (`Fri 4 Dec`,
/// with the year when it is not this year).
final class LogDayRow extends LogRow {
  const LogDayRow(this.label);

  final String label;
}

final class LogLineRow extends LogRow {
  const LogLineRow(this.line);

  final LogLine line;
}

/// The rows of a log, in order. A day heading goes before the first line of
/// each local day that is not today, and before today's first line when an
/// earlier day precedes it, so a log of today alone has no heading. A line
/// with no timestamp belongs to the day before it and never starts one.
List<LogRow> logRows(List<LogLine> lines, {required DateTime now}) {
  final clock = now.toLocal();
  final today = DateTime(clock.year, clock.month, clock.day);
  final rows = <LogRow>[];
  DateTime? day;
  for (final line in lines) {
    final at = line.timestamp?.toLocal();
    if (at == null) {
      rows.add(LogLineRow(line));
      continue;
    }
    final here = DateTime(at.year, at.month, at.day);
    if (here != day) {
      final isToday = here == today;
      // A first day that is today has nothing to set it apart from.
      if (day != null || !isToday) {
        rows.add(
          LogDayRow(isToday ? 'Today' : formatShortDay(here, now: clock)),
        );
      }
      day = here;
    }
    rows.add(LogLineRow(line));
  }
  return rows;
}
