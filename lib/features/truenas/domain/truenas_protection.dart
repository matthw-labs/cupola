import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/features/truenas/domain/models/data_protection.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/truenas_disk_words.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

/// Data protection in words: what a task's cron says, how long a snapshot
/// keeps, how a run ended, and whether a pool was scrubbed in time. Pure, so
/// every branch is a test with a fixed clock.

const _dayNames = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];

/// A cron day token as an index from 0 (Sunday) to 6, or null when it is not
/// one: `0`–`7` (7 is Sunday too), or `sun`…`sat` in either case.
int? _dayIndex(String token) {
  final t = token.trim().toLowerCase();
  const names = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];
  final named = names.indexOf(t);
  if (named >= 0) return named;
  final n = int.tryParse(t);
  if (n == null || n < 0 || n > 7) return null;
  return n == 7 ? 0 : n;
}

/// The cron's `HH:MM` for a minute and an hour, or null when either is not a
/// single number.
String? _clock(String minute, String hour) {
  final m = int.tryParse(minute);
  final h = int.tryParse(hour);
  if (m == null || h == null || m < 0 || m > 59 || h < 0 || h > 23) {
    return null;
  }
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

String _ordinal(int n) {
  final teen = n % 100;
  if (teen >= 11 && teen <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// Joins day names the way a sentence does: `A`, `A and B`, `A, B and C`.
String _joinNames(List<String> names) {
  if (names.length <= 1) return names.join();
  return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// TrueNAS's cron object in words: `Every day at 03:00`, `Weekdays at 00:00`,
/// `Every hour at :15`. Null for no schedule; anything the list below does not
/// name reads `Custom schedule`, never the cron text.
String? scheduleWords(Map<String, dynamic>? schedule) {
  if (schedule == null) return null;
  String field(String key) => (schedule[key] ?? '*').toString().trim();

  final minute = field('minute');
  final hour = field('hour');
  final dom = field('dom');
  final month = field('month');
  final dow = field('dow');
  final begin = field('begin');
  final end = field('end');

  String? core;
  if (month != '*') {
    core = null;
  } else if (hour == '*' && dom == '*' && dow == '*') {
    if (minute == '0') {
      core = 'Every hour';
    } else if (int.tryParse(minute) != null) {
      core = 'Every hour at :${minute.padLeft(2, '0')}';
    } else if (minute.startsWith('*/')) {
      final n = int.tryParse(minute.substring(2));
      if (n != null && n > 0) core = 'Every $n minutes';
    }
  } else if (hour.startsWith('*/') &&
      dom == '*' &&
      dow == '*' &&
      int.tryParse(minute) != null) {
    final n = int.tryParse(hour.substring(2));
    if (n != null && n > 0) {
      core = minute == '0'
          ? 'Every $n hours'
          : 'Every $n hours at :${minute.padLeft(2, '0')}';
    }
  } else {
    final clock = _clock(minute, hour);
    if (clock != null) core = _dayPart(dom, dow, clock);
  }

  core ??= 'Custom schedule';
  if (core == 'Custom schedule') return core;
  final from = begin == '*' ? '00:00' : begin;
  final to = end == '*' ? '23:59' : end;
  if (from == '00:00' && to == '23:59') return core;
  return '$core between $from and $to';
}

/// The day part of a schedule with one clock time: every day, a weekday, a
/// day set, or a day of the month. Null for anything else.
String? _dayPart(String dom, String dow, String clock) {
  if (dom == '*' && dow == '*') return 'Every day at $clock';

  if (dom == '*') {
    if (dow == '1-5') return 'Weekdays at $clock';
    final tokens = dow.split(',').map((t) => t.trim()).toList();
    final days = <int>[];
    for (final token in tokens) {
      final day = _dayIndex(token);
      if (day == null) return null;
      if (!days.contains(day)) days.add(day);
    }
    days.sort();
    final weekend = days.length == 2 && days[0] == 0 && days[1] == 6;
    if (weekend) return 'Weekends at $clock';
    final names = [for (final d in days) _dayNames[d]];
    if (names.length == 1) return 'Every ${names.first} at $clock';
    return 'Every ${_joinNames(names)} at $clock';
  }

  final monthDay = int.tryParse(dom);
  if (monthDay != null && dow == '*' && monthDay >= 1 && monthDay <= 31) {
    return 'Every month on the ${_ordinal(monthDay)} at $clock';
  }
  return null;
}

/// The plural of each retention unit, as a sentence writes it.
const _plurals = {
  'hour': 'hours',
  'day': 'days',
  'week': 'weeks',
  'month': 'months',
  'year': 'years',
};

/// `Off`, in the lower case a sentence wants.
String _offWord() => 'off';

/// A snapshot task's retention in words: `kept 2 weeks`, `kept 1 day`. Null
/// when either the value or the unit is missing.
String? retentionWords(int? value, String? unit) {
  if (value == null || unit == null || unit.trim().isEmpty) return null;
  final word = switch (unit.trim().toUpperCase()) {
    'HOUR' => 'hour',
    'DAY' => 'day',
    'WEEK' => 'week',
    'MONTH' => 'month',
    'YEAR' => 'year',
    final other => other.toLowerCase(),
  };
  final plural = value == 1 ? word : _plurals[word] ?? word;
  return 'kept $value $plural';
}

/// The state a row shows, before the words. Each one has its tone and its
/// label; the labels are in [ProtectionOutcome].
enum ProtectionState {
  succeeded,
  taken,
  failed,
  running,
  waiting,
  stopped,
  off,
  notRun,
  unknown,
  scrubbing,
  clean,
  foundErrors,
  neverScrubbed,
  notScrubbed,
  finishedUnknownErrors,
}

/// A row's outcome: its words, its tone, and the time it words carry, when
/// there is one. [text] joins them: `Succeeded 3 h ago`.
class ProtectionOutcome {
  const ProtectionOutcome({
    required this.state,
    required this.label,
    this.tone,
    this.at,
    this.days,
  });

  final ProtectionState state;
  final String label;
  final StatusTone? tone;
  final DateTime? at;

  /// The days a pool has gone unscrubbed, for [ProtectionState.notScrubbed].
  final int? days;

  /// The label, with the time after it when the outcome has one.
  String text({DateTime? now}) {
    final time = at;
    if (time == null) return label;
    return '$label ${formatRelativeDateTime(time, now: now)}';
  }
}

/// A task's outcome. A disabled task reads `Off` whatever ran before. A
/// snapshot task that finished reads `Taken`; anything else `Succeeded`.
ProtectionOutcome protectionOutcome(TrueNasProtectionTask task) {
  if (!task.enabled) {
    return ProtectionOutcome(
      state: ProtectionState.off,
      label: 'Off',
      tone: StateWord.stopped.tone,
    );
  }
  final raw = task.rawState?.trim().toUpperCase();
  switch (raw) {
    case null || '':
      return ProtectionOutcome(
        state: ProtectionState.notRun,
        label: 'Not run yet',
        tone: StateWord.stopped.tone,
      );
    case 'FINISHED' || 'SUCCESS':
      final snapshot = task.kind == TrueNasTaskKind.snapshot;
      return ProtectionOutcome(
        state: snapshot ? ProtectionState.taken : ProtectionState.succeeded,
        label: snapshot ? 'Taken' : 'Succeeded',
        tone: StatusTone.success,
        at: task.at,
      );
    case 'ERROR' || 'FAILED':
      return ProtectionOutcome(
        state: ProtectionState.failed,
        label: StateWord.failed.label,
        tone: StateWord.failed.tone,
        at: task.at,
      );
    case 'RUNNING':
      return const ProtectionOutcome(
        state: ProtectionState.running,
        label: 'In progress',
        tone: StatusTone.info,
      );
    case 'WAITING' || 'PENDING' || 'HOLD':
      return const ProtectionOutcome(
        state: ProtectionState.waiting,
        label: 'Waiting',
        tone: StatusTone.info,
      );
    case 'ABORTED':
      return ProtectionOutcome(
        state: ProtectionState.stopped,
        label: StateWord.stopped.label,
        tone: StateWord.stopped.tone,
        at: task.at,
      );
    default:
      return ProtectionOutcome(
        state: ProtectionState.unknown,
        label: trueNasSentenceCase(raw),
        at: task.at,
      );
  }
}

/// The threshold TrueNAS uses when a pool has no scrub task that says one.
const defaultScrubThresholdDays = 35;

/// A pool's scrub in words, from its last scan when that scan was a scrub. A
/// resilver is never a scrub. [task] is the pool's scrub task, when it has
/// one: its threshold replaces 35 days and its enabled flag decides whether a
/// pool never scrubbed is overdue.
///
/// Order: a paused scrub; a running scrub; then overdue (the last finished
/// scrub is older than the threshold, whatever the last result was); then the
/// last result.
ProtectionOutcome scrubOutcome(
  TrueNasPool pool, {
  DateTime? now,
  TrueNasProtectionTask? task,
}) {
  final clock = (now ?? DateTime.now()).toUtc();
  final isScrub = pool.scanFunction?.trim().toUpperCase() == 'SCRUB';
  final scanState = pool.scanState?.trim().toUpperCase();

  // ZFS keeps `SCANNING` while a scrub is paused, so the pause flag is the
  // only signal: a paused scrub is stopped, not scrubbing.
  if (isScrub && pool.scrubPaused) {
    return ProtectionOutcome(
      state: ProtectionState.stopped,
      label: scrubPausedTitle(pool.scanPercentage),
      tone: StateWord.stopped.tone,
    );
  }

  if (isScrub && pool.isScanning) {
    final pct = pool.scanPercentage;
    return ProtectionOutcome(
      state: ProtectionState.scrubbing,
      label: pct == null
          ? 'Scrubbing'
          : 'Scrubbing\u00A0· ${formatPercent(pct)}',
      tone: StatusTone.info,
    );
  }

  final lastScrub = isScrub ? pool.scanEndedAt : null;
  final lastFinished = isScrub && scanState == 'FINISHED'
      ? pool.scanEndedAt
      : null;
  final threshold = task?.threshold ?? defaultScrubThresholdDays;

  if (lastFinished != null) {
    final age = clock.difference(lastFinished.toUtc());
    if (age > Duration(days: threshold)) {
      final days = age.inDays;
      return ProtectionOutcome(
        state: ProtectionState.notScrubbed,
        label: 'Not scrubbed for $days days',
        tone: StateWord.failed.tone,
        days: days,
      );
    }
  }

  if (lastScrub == null) {
    // Never scrubbed: amber when nothing will scrub it on a schedule.
    final scheduled = task != null && task.enabled;
    return ProtectionOutcome(
      state: ProtectionState.neverScrubbed,
      label: 'Never scrubbed',
      tone: scheduled ? StateWord.stopped.tone : StateWord.failed.tone,
    );
  }

  if (scanState == 'FINISHED') {
    final errors = pool.scanErrors;
    if (errors == null) {
      // TrueNAS gave no error count: finished, but not known clean.
      return ProtectionOutcome(
        state: ProtectionState.finishedUnknownErrors,
        label: 'Finished',
        tone: StateWord.stopped.tone,
        at: lastScrub,
      );
    }
    if (errors > 0) {
      return ProtectionOutcome(
        state: ProtectionState.foundErrors,
        label: errors == 1 ? 'Found 1 error' : 'Found $errors errors',
        tone: StateWord.failed.tone,
        at: lastScrub,
      );
    }
    return ProtectionOutcome(
      state: ProtectionState.clean,
      label: 'Clean',
      tone: StatusTone.success,
      at: lastScrub,
    );
  }

  if (scanState == 'CANCELED' || scanState == 'CANCELLED') {
    return ProtectionOutcome(
      state: ProtectionState.stopped,
      label: StateWord.stopped.label,
      tone: StateWord.stopped.tone,
      at: lastScrub,
    );
  }

  return ProtectionOutcome(
    state: ProtectionState.neverScrubbed,
    label: 'Never scrubbed',
    tone: StateWord.stopped.tone,
  );
}

/// The sentence at the top of Protection: a bold lead and the rest, which the
/// screen sets apart. Null unless every read answered.
class ProtectionSummary {
  const ProtectionSummary({required this.lead, required this.rest});

  final String lead;
  final String rest;

  @override
  String toString() => '$lead$rest';
}

/// Names a few tasks in a sentence: `a.`, `a and b.`, `a, b and 1 more.`
String _names(List<String> titles) {
  if (titles.length <= 2) return _joinNames(titles);
  return '${titles[0]}, ${titles[1]} and ${titles.length - 2} more';
}

/// A count or a figure stays on its word's line: `1 off`, `41 days`.
String _glued(String text) =>
    text.replaceAllMapped(RegExp(r'(\d) '), (m) => '${m[1]}\u00A0');

/// The summary over [tasks] (every kind, a null list for a read that did not
/// answer) and [pools]. Null when any read is missing.
ProtectionSummary? protectionSummary({
  required Map<TrueNasTaskKind, List<TrueNasProtectionTask>?> tasks,
  required List<TrueNasPool>? pools,
  DateTime? now,
}) {
  if (pools == null) return null;
  final all = <TrueNasProtectionTask>[];
  for (final kind in TrueNasTaskKind.values) {
    final list = tasks[kind];
    if (list == null) return null;
    all.addAll(list);
  }
  final reference = now ?? DateTime.now();

  // A scrub task is not a row of the lead: its pool is.
  final runnable = all
      .where((t) => t.kind != TrueNasTaskKind.scrub)
      .toList(growable: false);
  final outcomes = {for (final t in runnable) t: protectionOutcome(t)};

  final failed = [
    for (final t in runnable)
      if (outcomes[t]!.state == ProtectionState.failed) t.title,
  ];
  final running = [
    for (final t in runnable)
      if (outcomes[t]!.state == ProtectionState.running) t.title,
  ];
  // A run that finished: a task that succeeded or was taken, or a scheduled
  // pool's last scrub that finished.
  // A pool's scrub counts only when the pool has a scrub task: a scrub run by
  // hand is not one of the tasks this sentence talks about.
  final scrubTasks = {
    for (final t in tasks[TrueNasTaskKind.scrub]!)
      if (t.poolName != null) t.poolName!: t,
  };
  final ranTimes = <DateTime?>[
    for (final t in runnable)
      if (outcomes[t]!.state == ProtectionState.succeeded ||
          outcomes[t]!.state == ProtectionState.taken)
        outcomes[t]!.at,
    for (final pool in pools)
      if (scrubTasks.containsKey(pool.name) &&
          pool.scanFunction?.trim().toUpperCase() == 'SCRUB' &&
          pool.scanState?.trim().toUpperCase() == 'FINISHED')
        pool.scanEndedAt,
  ];

  String lead;
  String rest;
  if (all.isEmpty) {
    lead = 'No tasks yet.';
    rest = ' Snapshots, replication and scrubs are set up in TrueNAS for now.';
  } else if (failed.isNotEmpty) {
    lead = failed.length == 1
        ? '1 task failed.'
        : '${failed.length} tasks failed.';
    rest = ' ${_names(failed)}.';
  } else if (running.isNotEmpty) {
    lead = 'In progress:';
    rest = ' ${_names(running)}.';
  } else if (ranTimes.isNotEmpty) {
    // Everything ran only when every enabled task has a run. One still waiting,
    // stopped or never run leaves the failures out and says so.
    final enabledNotRan = [
      for (final t in runnable)
        if (t.enabled &&
            outcomes[t]!.state != ProtectionState.succeeded &&
            outcomes[t]!.state != ProtectionState.taken)
          t,
    ];
    lead = enabledNotRan.isEmpty ? 'Everything ran.' : 'Nothing failed.';
    final newest = ranTimes.whereType<DateTime>().fold<DateTime?>(
      null,
      (best, at) => best == null || at.isAfter(best) ? at : best,
    );
    rest = newest == null
        ? ''
        : ' The last run finished ${formatRelativeDateTime(newest, now: reference)}.';
  } else {
    lead = 'Nothing has run yet.';
    rest = '';
  }

  // Pools: overdue ones name their days; never scrubbed without a task too.
  final overdue = <String>[];
  final overdueDays = <int>[];
  final overdueThresholds = <int>[];
  final never = <String>[];
  for (final pool in pools) {
    final task = scrubTasks[pool.name];
    final outcome = scrubOutcome(pool, now: reference, task: task);
    if (outcome.state == ProtectionState.notScrubbed) {
      overdue.add(pool.name);
      overdueDays.add(outcome.days ?? 0);
      overdueThresholds.add(task?.threshold ?? defaultScrubThresholdDays);
    } else if (outcome.state == ProtectionState.neverScrubbed &&
        (task == null || !task.enabled)) {
      never.add(pool.name);
    }
  }
  if (overdue.length == 1) {
    rest +=
        ' Pool ${overdue.first} has not been scrubbed for '
        '${overdueDays.first} days.';
  } else if (overdue.length > 1) {
    // The smallest threshold applies to every overdue pool, so the figure
    // holds for all of them whatever each pool's own task says.
    final smallest = overdueThresholds.reduce((a, b) => a < b ? a : b);
    final days = smallest == 1 ? '1 day' : '$smallest days';
    rest += ' ${overdue.length} pools have not been scrubbed for over $days.';
  }
  if (never.length == 1) {
    rest += ' Pool ${never.first} has never been scrubbed.';
  } else if (never.length > 1) {
    rest += ' ${never.length} pools have never been scrubbed.';
  }

  final off = all.where((t) => !t.enabled).length;
  if (off > 0) rest += ' $off ${_offWord()}.';

  return ProtectionSummary(lead: _glued(lead), rest: _glued(rest));
}
