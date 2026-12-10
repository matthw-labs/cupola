import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

/// The disk and scrub words the Disks view, the disk page and the pool page
/// draw. Pure functions, so the words are tested without a widget.
///
/// `—` is an unknown figure (a source that did not answer), never a zero.

const _dash = '—';

/// A byte count as the page draws it (`4.0 TB`), or the unknown dash.
String sizeWord(int? bytes) =>
    bytes == null || bytes <= 0 ? _dash : formatBytes(bytes);

/// A disk's `type` as the server gives it: `HDD`, `SSD`. Empty for none.
String diskTypeWord(String raw) {
  final key = raw.trim().toUpperCase();
  return key.isEmpty ? '' : key;
}

/// `4.0 TB HDD · pool tank` for a disk in a pool, `2.0 TB HDD · unused` for
/// one in none. The size is the unknown dash when the server gave none.
String diskSummaryLine(TrueNasDisk disk) {
  final size = sizeWord(disk.sizeBytes);
  final type = diskTypeWord(disk.type);
  final place = disk.inPool ? 'pool ${disk.pool}' : 'unused';
  return [size, if (type.isNotEmpty) type, place].join(dotSeparator);
}

/// A count of errors in words: `1 error`, `8 errors`.
String errorCountWord(int errors) =>
    '$errors ${errors == 1 ? 'error' : 'errors'}';

/// The clause a disk with reported errors carries on its row:
/// `reported 1 error`, `reported 8 errors`.
String diskErrorsClause(int errors) => 'reported ${errorCountWord(errors)}';

/// The sentence that opens the fault card on a disk that reported uncorrectable
/// errors. [zfsCounted] is the read, write and checksum errors ZFS has counted
/// on the disk's vdev entry: `0` when ZFS counted none, null when the topology
/// carried no counters. A null count does not claim ZFS counted none.
String diskFaultSentence({required int reported, int? zfsCounted}) {
  final errors = reported == 1 ? 'error' : 'errors';
  if (zfsCounted == null) {
    return 'The disk reported $reported uncorrectable $errors. A scrub checks '
        'every block.';
  }
  if (zfsCounted == 0) {
    return 'The disk reported $reported uncorrectable $errors. ZFS has counted '
        'none on it, so no data is damaged. A scrub checks every block.';
  }
  return 'The disk reported $reported uncorrectable $errors and ZFS counted '
      '$zfsCounted on it. A scrub checks every block and repairs what it can '
      'from the other disks.';
}

/// A disk's spin-down setting: `Never` for `ALWAYS ON`, `After 30 min` for a
/// disk that sleeps after thirty idle minutes. Unknown when the server gave
/// none.
String diskSpinDownWord(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return _dash;
  if (value.toUpperCase() == 'ALWAYS ON') return 'Never';
  final minutes = int.tryParse(value);
  if (minutes == null) return value;
  return 'After ${formatTimeSpan(Duration(minutes: minutes))}';
}

/// A temperature in degrees Celsius: `34 °C`, or the unknown dash.
String temperatureWord(double? celsius) =>
    celsius == null ? _dash : withUnit(celsius.round(), '°C');

/// The two sentences a disk at or above its own critical threshold opens
/// with: `sdb is at 72 °C. The disk reports 70 °C as its limit.` They hold
/// when the reading equals the limit too. Only drawn for a hot
/// [TrueNasDiskTemperature].
String diskHotSentence(String disk, TrueNasDiskTemperature temperature) =>
    '$disk is at ${temperatureWord(temperature.celsius)}. The disk reports '
    '${temperatureWord(temperature.critical)} as its limit.';

/// The screen-reader label of a hot temperature: the figure, then what it is
/// measured against. The amber alone says nothing to a listener.
String hotTemperatureLabel(TrueNasDiskTemperature temperature) =>
    "${temperatureWord(temperature.celsius)}, at or above the disk's limit";

/// The span of a disk's last-seven-days range: `29 to 38 °C`, or the dash
/// when either end is unknown.
String temperatureRangeWord(double? min, double? max) =>
    min == null || max == null
    ? _dash
    : '${min.round()} to ${withUnit(max.round(), '°C')}';

/// A vdev's header: `mirror of 2`, `RAIDZ2 of 6`, `1 disk`, `3 disks`.
String vdevCountWord(String vdevType, int members) {
  final key = vdevType.trim().toUpperCase();
  if (key == 'DISK') return members == 1 ? '1 disk' : '$members disks';
  final name = key == 'MIRROR' ? 'mirror' : key;
  return '$name of $members';
}

/// The scrub card's title while it runs: `Scrubbing 42%`.
String scrubbingTitle(double? percent) =>
    percent == null ? 'Scrubbing' : 'Scrubbing ${formatPercent(percent)}';

/// The scrub card's title once paused: `Scrub stopped at 42%`. TrueNAS's own
/// word for a scan it paused is `Stopped` (design/system/words.md).
String scrubPausedTitle(double? percent) => percent == null
    ? 'Scrub stopped'
    : 'Scrub stopped at ${formatPercent(percent)}';

/// The dim line under a stopped scrub: what starting it again does. The
/// START call is not verified to pick a paused scrub up where it stopped,
/// so the words promise only that it starts again.
const scrubResumeHint = 'The scrub waits until you start it again.';

/// The line under a running scrub: `About 2 h left · no errors so far`. A
/// scrub that reports errors reads `· 3 errors so far`; the amber clause is the
/// caller's, so it can paint it alone.
String scrubEstimateWord(int? secondsLeft) => secondsLeft == null
    ? ''
    : 'About ${formatTimeSpan(Duration(seconds: secondsLeft))} left';

/// The errors a scrub has found so far, in words: `no errors so far`,
/// `3 errors so far`, or null when the count is unknown.
String? scrubErrorsWord(int? errors) {
  if (errors == null) return null;
  if (errors == 0) return 'no errors so far';
  return '$errors ${errors == 1 ? 'error' : 'errors'} so far';
}

/// The pool page's `Last scan` row for a scan that is no longer running: its
/// state word and the day it ended, `Finished Sun 7 Dec` (the year joins when
/// it is not this year). A stopped or canceled scan reads the same way. No
/// percentage: a finished scan's percentage means nothing. The day is left
/// out when the scan has no end time.
String lastScanWord(TrueNasPool pool) {
  final state = scanStateWord(pool.scanState ?? '').label;
  final ended = pool.scanEndedAt;
  if (ended == null) return state;
  return '$state ${formatShortDate(ended.toLocal().toIso8601String())}';
}

/// When a pool was last scrubbed, as a short date (`Tue 29 Sep`), or the word
/// `Never` when no scan has finished.
String lastScrubWord(TrueNasPool pool) {
  final ended = pool.scanEndedAt;
  if (ended == null) return 'Never';
  return formatShortDate(ended.toLocal().toIso8601String());
}

/// A topology member's state as a lower-case sentence word: `healthy`,
/// `has errors`, `degraded`. `online` is on the Never list, so ZFS's state
/// reads as the lexicon's word, lower-cased for a sentence.
String memberStateWord(TrueNasVdevMember member) =>
    zfsStateWord(member.status, errors: (member.errors ?? 0) > 0).toLowerCase();

/// The uncorrectable errors each disk reported, from the server's live alerts
/// (a dismissed alert is the operator's answer, so it does not count). A disk
/// with no such alert is absent from the map.
Map<String, int> reportedDiskErrors(Iterable<TrueNasAlert> alerts) => {
  for (final alert in alerts)
    if (!alert.dismissed)
      if (trueNasDiskErrors(alert) case (:final disk, :final errors))
        disk: errors,
};
