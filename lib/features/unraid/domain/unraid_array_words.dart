/// The words an Unraid slot's row and a parity check's card are drawn with.
///
/// Pure functions, so the sentences are tested without a widget, and the same
/// ones TrueNAS's disk and scrub cards use where the two servers are talking
/// about the same thing: a size through the shared byte ladder, an error count
/// as `reported 3 errors`, a scan's `no errors so far`. `—` is an unknown
/// figure, never a zero.
library;

import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';

/// A slot's capacity and device as its row's detail line prints them:
/// `18.0 TB · sdc`.
///
/// Empty when the array said neither, so a caller joins it into the status
/// clause only when there is something to say. The size is the unknown dash
/// when a device is named without one: `· sdc` alone would read as a device
/// with no size rather than as a size nobody sent.
String unraidDiskSizeLine(UnraidDisk disk) {
  final kilobytes = disk.sizeKilobytes;
  final device = disk.device.trim();
  if (kilobytes == null && device.isEmpty) return '';
  final size = kilobytes == null || kilobytes <= 0
      ? Lexicon.noFigure
      : formatBytes(kilobytes * 1024);
  return [size, if (device.isNotEmpty) device].join(dotSeparator);
}

/// The clause a drive that has logged unrecoverable errors carries:
/// `reported 1 error`, `reported 3 errors`. The caller paints it amber alone,
/// as TrueNAS's disk rows do.
String unraidDiskErrorsClause(int errors) =>
    'reported $errors ${errors == 1 ? 'error' : 'errors'}';

/// The parity card's title while a check runs: `Checking parity 42%`.
String unraidParityRunningTitle(UnraidParityCheck check) {
  final progress = check.progress;
  return progress == null
      ? 'Checking parity'
      : 'Checking parity ${formatPercent(progress)}';
}

/// The parity card's title while a check is paused: `Parity check stopped at
/// 42%`. `Stopped` is the app's word for a scan somebody paused, not a fault.
String unraidParityPausedTitle(UnraidParityCheck check) {
  final progress = check.progress;
  return progress == null
      ? 'Parity check stopped'
      : 'Parity check stopped at ${formatPercent(progress)}';
}

/// The title of a check that is not running: `Parity check`.
const unraidParityIdleTitle = 'Parity check';

/// The dim line under a paused check: what Resume does.
const unraidParityResumeHint = 'Resume picks it up where it stopped.';

/// The line under a running check: `146 MB/s` and nothing when Unraid reported
/// no speed. The errors are a clause of their own so the amber can be painted
/// on them alone.
String unraidParitySpeedWord(UnraidParityCheck check) {
  final speed = check.speed.trim();
  if (speed.isEmpty || speed == '0') return '';
  return withUnit(speed, 'MB/s');
}

/// The errors a check has found so far: `no errors so far`, `3 errors so far`,
/// or null when Unraid reported no count. The same words TrueNAS's scrub card
/// uses, so a scan reads the same on both servers.
String? unraidParityErrorsSoFar(int? errors) {
  if (errors == null) return null;
  if (errors == 0) return 'no errors so far';
  return '$errors ${errors == 1 ? 'error' : 'errors'} so far';
}

/// The errors a finished check found: `no errors`, `3 errors found`, or null
/// when the check reported no count.
String? unraidParityErrorsFound(int? errors) {
  if (errors == null) return null;
  if (errors == 0) return 'no errors';
  return '$errors ${errors == 1 ? 'error' : 'errors'} found';
}

/// SMART's verdict in words: `Passed`, `Unknown`, or null when Unraid sent no
/// status.
///
/// The enum has two values in both captures (`OK`, `UNKNOWN`), so this says
/// what the drive's self-check answered now; it is not a history and the page
/// does not draw it as one.
String? unraidSmartWord(String status) => switch (status.trim().toUpperCase()) {
  '' => null,
  'OK' => 'Passed',
  'UNKNOWN' => 'Unknown',
  // A value this app was not taught is still better shown than hidden.
  final other => other,
};

/// When and how long the last check ran: `Fri 5 Dec · 4 h 52 min`, with each
/// half dropped when Unraid did not send it.
///
/// Empty for a check that never ran: its row says so in words
/// ([unraidParityNeverRunWord]) rather than leaving a line of dashes.
String unraidParityLastRunWord(UnraidParityCheck check) {
  final date = check.date;
  final seconds = check.durationSeconds;
  return [
    if (date != null) formatShortDate(date.toLocal().toIso8601String()),
    if (seconds != null && seconds > 0)
      formatTimeSpan(Duration(seconds: seconds)),
  ].join(dotSeparator);
}

/// What a server that has never checked parity says instead of a date.
const unraidParityNeverRunWord = 'No check has run yet';

/// The Overview's one line about the check: `42%` while one runs, `3 errors
/// found` when the last one found errors, and null when there is nothing to
/// report. A parity slot is a disk; this is the check behind it.
String? unraidParityOverviewDetail(UnraidParityCheck? check) {
  if (check == null) return null;
  if (check.running) {
    final progress = check.progress;
    return progress == null ? 'running' : formatPercent(progress);
  }
  // `Stopped` is the app's word for a scan somebody paused, the same one
  // TrueNAS's scrub card says: it keeps its place and resumes.
  if (check.paused) return 'stopped';
  final errors = check.errors;
  if (errors == null || errors == 0) return null;
  return unraidParityErrorsFound(errors);
}
