/// The words of a TrueNAS alert about a disk, on its card in Needs you: what
/// the errors mean for the disk's pool, the pool's evidence, and the scrub
/// that repairs it.
library;

import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/features/activity/domain/fault_fact.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';

/// What [disk]'s errors mean: `sdd could not read some data by itself. A
/// scrub repairs it from the other disks.`, or that its pool is not healthy
/// either, in the pool's own state word ([TrueNasPool.stateWord]) so the
/// sentence agrees with the fact cell beside it: an ONLINE pool with errors
/// reads `has errors`, never `online`.
String diskErrorsExplanation(String disk, TrueNasPool pool) {
  final word = pool.stateWord;
  final lowered = word.isEmpty
      ? word
      : word[0].toLowerCase() + word.substring(1);
  if (pool.healthy) {
    return '$disk could not read some data by itself. A scrub repairs it '
        'from the other disks.';
  }
  // `Has errors` is a verb phrase already; the rest are adjectives.
  return lowered == 'has errors'
      ? '$disk could not read some data by itself, and pool ${pool.name} '
            'has errors.'
      : '$disk could not read some data by itself, and pool ${pool.name} '
            'is $lowered.';
}

/// The facts the card stands on: the pool's state (green when healthy, amber
/// when not), when it was last scrubbed, and the errors counted on [disk].
/// A scrub that never finished, or a pool that does not say, reads an em
/// dash, never a made-up day.
List<FaultFact> poolEvidence(String disk, TrueNasPool pool, {DateTime? now}) {
  final member = pool.memberNamed(disk);
  final errors = member?.errors;
  final ended = pool.scanEndedAt;
  final lastWasScrub = (pool.scanFunction?.toUpperCase() ?? 'SCRUB') == 'SCRUB';
  // The disk this card is about counts against the pool: `Healthy` in green
  // beside `ZFS errors 8` was two answers on one card.
  final sound = pool.healthy && !(member?.troubled ?? false);
  return [
    (
      label: 'Pool',
      value: zfsStateWord(pool.status, errors: !sound && _online(pool)),
      tone: sound ? StatusTone.success : StatusTone.warning,
    ),
    (
      label: lastWasScrub ? 'Last scrub' : 'Last resilver',
      value: ended == null || pool.isScanning
          ? '\u2014'
          : formatShortDay(ended.toLocal(), now: now),
      tone: null,
    ),
    if (member != null)
      (
        label: 'ZFS errors',
        value: errors == null ? '\u2014' : '$errors',
        tone: null,
      ),
  ];
}

bool _online(TrueNasPool pool) => pool.status.trim().toUpperCase() == 'ONLINE';

/// The scrub's button: `Start scrub`. The pool is named on the line above
/// the headline; in the button a pool called `other` read as "scrub something
/// else". Its spoken label names it ([scrubSpoken]).
String scrubLabel(TrueNasPool pool) => 'Start scrub';

/// What the scrub's button says to a screen reader: `Scrub tank`.
String scrubSpoken(TrueNasPool pool) => 'Scrub ${pool.name}';

/// The scan that runs, under the card: `Scrubbing tank · 2% · about 9 h
/// left`, `Resilvering tank · 40%`.
String scanningLine(TrueNasPool pool) {
  final verb = pool.scanFunction?.toUpperCase() == 'RESILVER'
      ? 'Resilvering'
      : 'Scrubbing';
  final percent = pool.scanPercentage;
  final left = pool.scanSecondsLeft;
  return [
    '$verb ${pool.name}',
    if (percent != null) formatPercent(percent.floor()),
    if (left != null && left > 0)
      'about ${formatTimeSpan(Duration(seconds: left))} left',
  ].join(dotSeparator);
}

/// The confirmation a scrub asks: it reads the whole pool, for hours.
typedef ScrubConfirmation = ({String title, String message, String confirm});

ScrubConfirmation scrubConfirmation(TrueNasPool pool) => (
  title: 'Scrub ${pool.name}?',
  message:
      'A scrub reads every block of ${pool.name} and repairs what it can from '
      'the other disks. It can take hours and adds disk load, but is safe to '
      'run.',
  confirm: 'Scrub ${pool.name}',
);
