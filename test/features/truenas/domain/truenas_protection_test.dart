import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/truenas/domain/models/data_protection.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/truenas_protection.dart';

import '../../../test_helpers/fixtures.dart';

/// The app's words put a no-break space between a number and its unit.
String _plain(String text) => text.replaceAll('\u00A0', ' ');

/// A fixed clock: every relative word in these tests reads from it.
final _now = DateTime.utc(2026, 1, 10, 12);

Map<String, dynamic> _cron({
  String minute = '0',
  String hour = '0',
  String dom = '*',
  String month = '*',
  String dow = '*',
  String? begin,
  String? end,
}) => {
  'minute': minute,
  'hour': hour,
  'dom': dom,
  'month': month,
  'dow': dow,
  'begin': ?begin,
  'end': ?end,
};

TrueNasProtectionTask _task(
  TrueNasTaskKind kind, {
  bool enabled = true,
  String? rawState,
  DateTime? at,
  int? threshold,
}) {
  final json = <String, dynamic>{'id': 1, 'name': 'task', 'enabled': enabled};
  if (rawState != null) {
    json[kind == TrueNasTaskKind.cloudSync || kind == TrueNasTaskKind.rsync
        ? 'job'
        : 'state'] = {
      'state': rawState,
      if (at != null) 'datetime': {r'$date': at.millisecondsSinceEpoch},
      if (at != null) 'time_finished': {r'$date': at.millisecondsSinceEpoch},
    };
  }
  if (threshold != null) json['threshold'] = threshold;
  return TrueNasProtectionTask.fromJson(kind, json);
}

TrueNasPool _pool({
  String name = 'tank',
  String? function,
  String? state,
  DateTime? endedAt,
  int? percentage,
  int? errors,
  bool? paused,
}) {
  final scan = <String, dynamic>{};
  if (function != null) scan['function'] = function;
  if (state != null) scan['state'] = state;
  if (endedAt != null) {
    scan['end_time'] = {r'$date': endedAt.millisecondsSinceEpoch};
  }
  if (percentage != null) scan['percentage'] = percentage;
  if (errors != null) scan['errors'] = errors;
  if (paused != null) scan['pause'] = paused;
  return TrueNasPool.fromJson({
    'id': 1,
    'name': name,
    'status': 'ONLINE',
    'healthy': true,
    if (scan.isNotEmpty) 'scan': scan,
  });
}

Map<TrueNasTaskKind, List<TrueNasProtectionTask>?> _tasks({
  List<TrueNasProtectionTask> replication = const [],
  List<TrueNasProtectionTask> snapshot = const [],
  List<TrueNasProtectionTask> cloudSync = const [],
  List<TrueNasProtectionTask> rsync = const [],
  List<TrueNasProtectionTask> scrub = const [],
}) => {
  TrueNasTaskKind.snapshot: snapshot,
  TrueNasTaskKind.replication: replication,
  TrueNasTaskKind.cloudSync: cloudSync,
  TrueNasTaskKind.rsync: rsync,
  TrueNasTaskKind.scrub: scrub,
};

void main() {
  group('scheduleWords', () {
    final cases = <(Map<String, dynamic>?, String?)>[
      (_cron(hour: '3'), 'Every day at 03:00'),
      (_cron(hour: '*'), 'Every hour'),
      (_cron(minute: '15', hour: '*'), 'Every hour at :15'),
      (_cron(minute: '*/15', hour: '*'), 'Every 15 minutes'),
      (_cron(hour: '*/2'), 'Every 2 hours'),
      (_cron(minute: '30', hour: '*/3'), 'Every 3 hours at :30'),
      (_cron(dow: '0'), 'Every Sunday at 00:00'),
      (_cron(dow: '7'), 'Every Sunday at 00:00'),
      (_cron(dow: 'SUN'), 'Every Sunday at 00:00'),
      (_cron(dow: 'mon,wed'), 'Every Monday and Wednesday at 00:00'),
      (_cron(dow: '1,3,5'), 'Every Monday, Wednesday and Friday at 00:00'),
      (_cron(dow: '1-5'), 'Weekdays at 00:00'),
      (_cron(dow: '0,6'), 'Weekends at 00:00'),
      (_cron(dow: 'sat,sun'), 'Weekends at 00:00'),
      (_cron(dom: '1'), 'Every month on the 1st at 00:00'),
      (_cron(dom: '2'), 'Every month on the 2nd at 00:00'),
      (_cron(dom: '3'), 'Every month on the 3rd at 00:00'),
      (_cron(dom: '4'), 'Every month on the 4th at 00:00'),
      (_cron(dom: '11'), 'Every month on the 11th at 00:00'),
      (_cron(dom: '12'), 'Every month on the 12th at 00:00'),
      (_cron(dom: '13'), 'Every month on the 13th at 00:00'),
      (_cron(dom: '21'), 'Every month on the 21st at 00:00'),
      (_cron(dom: '22'), 'Every month on the 22nd at 00:00'),
      (_cron(dom: '23'), 'Every month on the 23rd at 00:00'),
      (_cron(dom: '31'), 'Every month on the 31st at 00:00'),
      (
        _cron(hour: '9', begin: '08:00', end: '18:00'),
        'Every day at 09:00 between 08:00 and 18:00',
      ),
      (_cron(hour: '3', begin: '00:00', end: '23:59'), 'Every day at 03:00'),
      (_cron(hour: '3', month: '3'), 'Custom schedule'),
      (_cron(hour: '3', dow: '1,3-5'), 'Custom schedule'),
      (_cron(minute: '0,30', hour: '3'), 'Custom schedule'),
      (_cron(dom: '40'), 'Custom schedule'),
      (const <String, dynamic>{}, 'Custom schedule'),
      (null, null),
    ];
    for (final (schedule, words) in cases) {
      test('${schedule ?? 'no schedule'} reads ${words ?? 'nothing'}', () {
        expect(scheduleWords(schedule), words);
      });
    }
  });

  group('retentionWords', () {
    test('reads the value and the unit, singular and plural', () {
      expect(retentionWords(2, 'WEEK'), 'kept 2 weeks');
      expect(retentionWords(1, 'DAY'), 'kept 1 day');
      expect(retentionWords(6, 'MONTH'), 'kept 6 months');
      expect(retentionWords(1, 'HOUR'), 'kept 1 hour');
      expect(retentionWords(1, 'YEAR'), 'kept 1 year');
    });

    test('is null when the value or the unit is missing', () {
      expect(retentionWords(null, 'DAY'), isNull);
      expect(retentionWords(2, null), isNull);
      expect(retentionWords(2, ' '), isNull);
    });
  });

  group('protectionOutcome', () {
    test('a disabled task reads Off, whatever ran before', () {
      final outcome = protectionOutcome(
        _task(
          TrueNasTaskKind.replication,
          enabled: false,
          rawState: 'FINISHED',
          at: _now,
        ),
      );
      expect(outcome.label, 'Off');
      expect(outcome.tone, StateWord.stopped.tone);
      expect(_plain(outcome.text(now: _now)), 'Off');
    });

    test('a replication that finished reads Succeeded with its time', () {
      final outcome = protectionOutcome(
        _task(
          TrueNasTaskKind.replication,
          rawState: 'FINISHED',
          at: _now.subtract(const Duration(hours: 3)),
        ),
      );
      expect(outcome.label, 'Succeeded');
      expect(outcome.tone, StatusTone.success);
      expect(_plain(outcome.text(now: _now)), 'Succeeded 3 h ago');
    });

    test('SUCCESS reads as finished too', () {
      final outcome = protectionOutcome(
        _task(TrueNasTaskKind.cloudSync, rawState: 'SUCCESS', at: _now),
      );
      expect(outcome.label, 'Succeeded');
      expect(outcome.tone, StatusTone.success);
    });

    test('a snapshot task that finished reads Taken', () {
      final outcome = protectionOutcome(
        _task(
          TrueNasTaskKind.snapshot,
          rawState: 'FINISHED',
          at: _now.subtract(const Duration(minutes: 20)),
        ),
      );
      expect(outcome.label, 'Taken');
      expect(outcome.tone, StatusTone.success);
      expect(_plain(outcome.text(now: _now)), 'Taken 20 min ago');
    });

    test('ERROR and FAILED read Failed in the amber fault', () {
      for (final raw in ['ERROR', 'FAILED']) {
        final outcome = protectionOutcome(
          _task(
            TrueNasTaskKind.rsync,
            rawState: raw,
            at: _now.subtract(const Duration(hours: 2)),
          ),
        );
        expect(outcome.label, 'Failed', reason: raw);
        expect(outcome.tone, StateWord.failed.tone, reason: raw);
        expect(_plain(outcome.text(now: _now)), 'Failed 2 h ago', reason: raw);
      }
    });

    test('RUNNING reads In progress in blue, with no time', () {
      final outcome = protectionOutcome(
        _task(TrueNasTaskKind.replication, rawState: 'RUNNING', at: _now),
      );
      expect(outcome.label, 'In progress');
      expect(outcome.tone, StatusTone.info);
      expect(_plain(outcome.text(now: _now)), 'In progress');
    });

    test('WAITING, PENDING and HOLD read Waiting in blue, with no time', () {
      for (final raw in ['WAITING', 'PENDING', 'HOLD']) {
        final outcome = protectionOutcome(
          _task(TrueNasTaskKind.replication, rawState: raw, at: _now),
        );
        expect(outcome.label, 'Waiting', reason: raw);
        expect(outcome.tone, StatusTone.info, reason: raw);
        expect(_plain(outcome.text(now: _now)), 'Waiting', reason: raw);
      }
    });

    test('ABORTED reads Stopped in the neutral tone, with its time', () {
      final outcome = protectionOutcome(
        _task(
          TrueNasTaskKind.replication,
          rawState: 'ABORTED',
          at: _now.subtract(const Duration(days: 1)),
        ),
      );
      expect(outcome.label, 'Stopped');
      expect(outcome.tone, StateWord.stopped.tone);
      expect(_plain(outcome.text(now: _now)), 'Stopped 1 day ago');
    });

    test('no state reads Not run yet, neutral, with no time', () {
      final outcome = protectionOutcome(_task(TrueNasTaskKind.replication));
      expect(outcome.label, 'Not run yet');
      expect(outcome.tone, StateWord.stopped.tone);
      expect(_plain(outcome.text(now: _now)), 'Not run yet');
    });

    test('an unknown state reads sentence case, with no tone', () {
      final outcome = protectionOutcome(
        _task(TrueNasTaskKind.replication, rawState: 'QUEUED_UP', at: _now),
      );
      expect(outcome.label, 'Queued up');
      expect(outcome.tone, isNull);
    });
  });

  group('scrubOutcome', () {
    test('a running scrub reads its percentage in blue', () {
      final outcome = scrubOutcome(
        _pool(function: 'SCRUB', state: 'SCANNING', percentage: 42),
        now: _now,
      );
      expect(outcome.label, 'Scrubbing\u00A0· 42%');
      expect(outcome.tone, StatusTone.info);
    });

    test('a paused scrub reads stopped in the neutral tone, not scrubbing', () {
      final outcome = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'SCANNING',
          percentage: 42,
          paused: true,
        ),
        now: _now,
      );
      expect(outcome.state, ProtectionState.stopped);
      expect(outcome.label, 'Scrub stopped at 42%');
      expect(outcome.tone, StateWord.stopped.tone);
    });

    test('a paused scrub with no percentage reads stopped alone', () {
      final outcome = scrubOutcome(
        _pool(function: 'SCRUB', state: 'PAUSED'),
        now: _now,
      );
      expect(outcome.state, ProtectionState.stopped);
      expect(outcome.label, 'Scrub stopped');
      expect(outcome.tone, StateWord.stopped.tone);
    });

    test('a finished scrub with no reported error count is not clean', () {
      final outcome = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 2)),
        ),
        now: _now,
      );
      expect(outcome.state, ProtectionState.finishedUnknownErrors);
      expect(outcome.label, 'Finished');
      expect(outcome.tone, StateWord.stopped.tone);
      expect(_plain(outcome.text(now: _now)), 'Finished 2 days ago');
    });

    test('a resilver is never a scrub', () {
      final outcome = scrubOutcome(
        _pool(
          function: 'RESILVER',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 1)),
        ),
        now: _now,
      );
      expect(outcome.label, 'Never scrubbed');
    });

    test('a clean scrub reads Clean with its end time', () {
      final outcome = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 2)),
          errors: 0,
        ),
        now: _now,
      );
      expect(outcome.label, 'Clean');
      expect(outcome.tone, StatusTone.success);
      expect(_plain(outcome.text(now: _now)), 'Clean 2 days ago');
    });

    test('errors found by the scan read Found in the amber fault', () {
      final two = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 2)),
          errors: 3,
        ),
        now: _now,
      );
      expect(two.label, 'Found 3 errors');
      expect(two.tone, StateWord.failed.tone);

      final one = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 2)),
          errors: 1,
        ),
        now: _now,
      );
      expect(one.label, 'Found 1 error');
    });

    test(
      'a canceled scrub reads Stopped in the neutral tone, with its time',
      () {
        final outcome = scrubOutcome(
          _pool(
            function: 'SCRUB',
            state: 'CANCELED',
            endedAt: _now.subtract(const Duration(days: 3)),
          ),
          now: _now,
        );
        expect(outcome.label, 'Stopped');
        expect(outcome.tone, StateWord.stopped.tone);
        expect(_plain(outcome.text(now: _now)), 'Stopped 3 days ago');
      },
    );

    test('never scrubbed reads neutral with a scheduled task', () {
      final outcome = scrubOutcome(
        _pool(),
        now: _now,
        task: _task(TrueNasTaskKind.scrub, threshold: 35),
      );
      expect(outcome.label, 'Never scrubbed');
      expect(outcome.tone, StateWord.stopped.tone);
    });

    test('never scrubbed with no enabled scrub task is amber', () {
      final none = scrubOutcome(_pool(), now: _now);
      expect(none.label, 'Never scrubbed');
      expect(none.tone, StateWord.failed.tone);

      final paused = scrubOutcome(
        _pool(),
        now: _now,
        task: _task(TrueNasTaskKind.scrub, enabled: false),
      );
      expect(paused.tone, StateWord.failed.tone);
    });

    test(
      'a finished scrub older than 35 days is overdue, whatever it found',
      () {
        final outcome = scrubOutcome(
          _pool(
            function: 'SCRUB',
            state: 'FINISHED',
            endedAt: _now.subtract(const Duration(days: 41)),
            errors: 3,
          ),
          now: _now,
        );
        expect(outcome.label, 'Not scrubbed for 41 days');
        expect(outcome.tone, StateWord.failed.tone);
        expect(outcome.days, 41);
      },
    );

    test('exactly 35 days is not overdue; 36 is', () {
      final at35 = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 35)),
          errors: 0,
        ),
        now: _now,
      );
      expect(at35.label, 'Clean');

      final at36 = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 36)),
          errors: 0,
        ),
        now: _now,
      );
      expect(at36.label, 'Not scrubbed for 36 days');
    });

    test("a scrub task's threshold replaces 35 days", () {
      final task = _task(TrueNasTaskKind.scrub, threshold: 60);
      final fresh = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 41)),
          errors: 0,
        ),
        now: _now,
        task: task,
      );
      expect(fresh.state, ProtectionState.clean);

      final overdue = scrubOutcome(
        _pool(
          function: 'SCRUB',
          state: 'FINISHED',
          endedAt: _now.subtract(const Duration(days: 61)),
          errors: 0,
        ),
        now: _now,
        task: task,
      );
      expect(overdue.label, 'Not scrubbed for 61 days');
    });
  });

  group('protectionSummary', () {
    final ranYesterday = _task(
      TrueNasTaskKind.replication,
      rawState: 'FINISHED',
      at: _now.subtract(const Duration(hours: 3)),
    );

    test('is null unless every read answered', () {
      expect(
        protectionSummary(tasks: _tasks(), pools: null, now: _now),
        isNull,
      );
      final partial = _tasks()..[TrueNasTaskKind.cloudSync] = null;
      expect(
        protectionSummary(tasks: partial, pools: const [], now: _now),
        isNull,
      );
    });

    test('no tasks at all', () {
      final summary = protectionSummary(
        tasks: _tasks(),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), 'No tasks yet.');
      expect(
        _plain(summary.rest),
        ' Snapshots, replication and scrubs are set up in TrueNAS for now.',
      );
    });

    test('one task failed names it', () {
      final failed = _task(
        TrueNasTaskKind.replication,
        rawState: 'ERROR',
        at: _now,
      );
      final summary = protectionSummary(
        tasks: _tasks(replication: [failed]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), '1 task failed.');
      expect(_plain(summary.rest), ' task.');
    });

    test('two failed tasks name both, joined by and', () {
      final a = TrueNasProtectionTask.fromJson(TrueNasTaskKind.replication, {
        'id': 1,
        'name': 'flash-to-other',
        'state': {'state': 'ERROR'},
        'enabled': true,
      });
      final b = TrueNasProtectionTask.fromJson(TrueNasTaskKind.cloudSync, {
        'id': 2,
        'description': 'Photos to B2',
        'job': {'state': 'FAILED'},
        'enabled': true,
      });
      final summary = protectionSummary(
        tasks: _tasks(replication: [a], cloudSync: [b]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), '2 tasks failed.');
      expect(_plain(summary.rest), ' flash-to-other and Photos to B2.');
    });

    test('three or more failed tasks name two and count the rest', () {
      TrueNasProtectionTask named(int id, String name) =>
          TrueNasProtectionTask.fromJson(TrueNasTaskKind.replication, {
            'id': id,
            'name': name,
            'state': {'state': 'ERROR'},
            'enabled': true,
          });
      final summary = protectionSummary(
        tasks: _tasks(
          replication: [named(1, 'a'), named(2, 'b'), named(3, 'c')],
        ),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), '3 tasks failed.');
      expect(_plain(summary.rest), ' a, b and 1 more.');
    });

    test('a failure leads over a running task', () {
      final running = _task(TrueNasTaskKind.replication, rawState: 'RUNNING');
      final failed = _task(TrueNasTaskKind.snapshot, rawState: 'FAILED');
      final summary = protectionSummary(
        tasks: _tasks(replication: [running], snapshot: [failed]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), '1 task failed.');
    });

    test('running tasks read In progress and name them', () {
      final running = TrueNasProtectionTask.fromJson(
        TrueNasTaskKind.replication,
        {
          'id': 1,
          'name': 'flash-to-data',
          'state': {'state': 'RUNNING'},
          'enabled': true,
        },
      );
      final summary = protectionSummary(
        tasks: _tasks(replication: [running]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), 'In progress:');
      expect(_plain(summary.rest), ' flash-to-data.');
    });

    test('a run that finished reads Everything ran with the newest time', () {
      final older = _task(
        TrueNasTaskKind.rsync,
        rawState: 'FINISHED',
        at: _now.subtract(const Duration(days: 2)),
      );
      final summary = protectionSummary(
        tasks: _tasks(replication: [ranYesterday], rsync: [older]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), 'Everything ran.');
      expect(_plain(summary.rest), ' The last run finished 3 h ago.');
    });

    test('a finished pool scrub with a scrub task counts as a run', () {
      final scrub = TrueNasProtectionTask.fromJson(TrueNasTaskKind.scrub, {
        'id': 1,
        'pool_name': 'tank',
        'enabled': true,
        'threshold': 35,
      });
      final summary = protectionSummary(
        tasks: _tasks(scrub: [scrub]),
        pools: [
          _pool(
            function: 'SCRUB',
            state: 'FINISHED',
            endedAt: _now.subtract(const Duration(days: 2)),
            errors: 0,
          ),
        ],
        now: _now,
      )!;
      expect(_plain(summary.lead), 'Everything ran.');
      expect(_plain(summary.rest), ' The last run finished 2 days ago.');
    });

    test('tasks that have never run read Nothing has run yet', () {
      final summary = protectionSummary(
        tasks: _tasks(snapshot: [_task(TrueNasTaskKind.snapshot)]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), 'Nothing has run yet.');
      expect(_plain(summary.rest), '');
    });

    test('one overdue pool is named with its days', () {
      final summary = protectionSummary(
        tasks: _tasks(replication: [ranYesterday]),
        pools: [
          _pool(
            name: 'archive',
            function: 'SCRUB',
            state: 'FINISHED',
            endedAt: _now.subtract(const Duration(days: 41)),
            errors: 0,
          ),
        ],
        now: _now,
      )!;
      expect(_plain(summary.lead), 'Everything ran.');
      expect(
        _plain(summary.rest),
        ' The last run finished 3 h ago.'
        ' Pool archive has not been scrubbed for 41 days.',
      );
    });

    test('two or more overdue pools are counted against the threshold', () {
      final summary = protectionSummary(
        tasks: _tasks(replication: [ranYesterday]),
        pools: [
          _pool(
            name: 'archive',
            function: 'SCRUB',
            state: 'FINISHED',
            endedAt: _now.subtract(const Duration(days: 41)),
            errors: 0,
          ),
          _pool(
            name: 'media',
            function: 'SCRUB',
            state: 'FINISHED',
            endedAt: _now.subtract(const Duration(days: 50)),
            errors: 0,
          ),
        ],
        now: _now,
      )!;
      expect(
        _plain(summary.rest),
        ' The last run finished 3 h ago.'
        ' 2 pools have not been scrubbed for over 35 days.',
      );
    });

    test(
      'two overdue pools with 7 day tasks are not called 35 days overdue',
      () {
        TrueNasProtectionTask scrubTask(String pool, int threshold) =>
            TrueNasProtectionTask.fromJson(TrueNasTaskKind.scrub, {
              'id': 1,
              'pool_name': pool,
              'enabled': true,
              'threshold': threshold,
            });
        final summary = protectionSummary(
          tasks: _tasks(
            replication: [ranYesterday],
            scrub: [scrubTask('archive', 7), scrubTask('media', 14)],
          ),
          pools: [
            _pool(
              name: 'archive',
              function: 'SCRUB',
              state: 'FINISHED',
              endedAt: _now.subtract(const Duration(days: 20)),
              errors: 0,
            ),
            _pool(
              name: 'media',
              function: 'SCRUB',
              state: 'FINISHED',
              endedAt: _now.subtract(const Duration(days: 20)),
              errors: 0,
            ),
          ],
          now: _now,
        )!;
        expect(
          _plain(summary.rest),
          contains('2 pools have not been scrubbed for over 7 days.'),
        );
        expect(_plain(summary.rest), isNot(contains('35 days')));
      },
    );

    test('a pool never scrubbed with no task is named', () {
      final summary = protectionSummary(
        tasks: _tasks(),
        pools: [_pool(name: 'tank')],
        now: _now,
      )!;
      expect(
        _plain(summary.rest),
        ' Snapshots, replication and scrubs are set up in TrueNAS for now.'
        ' Pool tank has never been scrubbed.',
      );
    });

    test('paused tasks are counted, scrub tasks included', () {
      final paused = _task(
        TrueNasTaskKind.snapshot,
        enabled: false,
        rawState: 'FINISHED',
        at: _now,
      );
      final scrubPaused = _task(TrueNasTaskKind.scrub, enabled: false);
      final one = protectionSummary(
        tasks: _tasks(snapshot: [paused], replication: [ranYesterday]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(one.rest).endsWith(' 1 off.'), isTrue);

      final three = protectionSummary(
        tasks: _tasks(
          snapshot: [paused, paused],
          replication: [ranYesterday],
          scrub: [scrubPaused],
        ),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(three.rest).endsWith(' 3 off.'), isTrue);
    });

    test(
      'some enabled tasks ran and one has not: Nothing failed, with the same rest',
      () {
        final waiting = _task(TrueNasTaskKind.snapshot);
        final summary = protectionSummary(
          tasks: _tasks(replication: [ranYesterday], snapshot: [waiting]),
          pools: const [],
          now: _now,
        )!;
        expect(_plain(summary.lead), 'Nothing failed.');
        expect(_plain(summary.rest), ' The last run finished 3 h ago.');
      },
    );

    test('every enabled task ran: Everything ran, a disabled one aside', () {
      final paused = _task(TrueNasTaskKind.snapshot, enabled: false);
      final summary = protectionSummary(
        tasks: _tasks(replication: [ranYesterday], snapshot: [paused]),
        pools: const [],
        now: _now,
      )!;
      expect(_plain(summary.lead), 'Everything ran.');
    });

    test('a count or a figure stays on the line of its word', () {
      final summary = protectionSummary(
        tasks: _tasks(
          replication: [ranYesterday],
          snapshot: [
            _task(
              TrueNasTaskKind.snapshot,
              enabled: false,
              rawState: 'FINISHED',
              at: _now,
            ),
          ],
        ),
        pools: [
          _pool(
            name: 'archive',
            function: 'SCRUB',
            state: 'FINISHED',
            endedAt: _now.subtract(const Duration(days: 41)),
            errors: 0,
          ),
          _pool(
            name: 'media',
            function: 'SCRUB',
            state: 'FINISHED',
            endedAt: _now.subtract(const Duration(days: 50)),
            errors: 0,
          ),
        ],
        now: _now,
      )!;
      final text = summary.toString();
      expect(text, contains('2\u00A0pools'));
      expect(text, contains('1\u00A0off.'));
      expect(text, isNot(matches(RegExp(r'\d '))));
    });

    test('a fixture of replication tasks reads one failure and one run', () {
      final list = jsonFixtureList('truenas/replication_tasks.json');
      final tasks = [
        for (final json in list)
          TrueNasProtectionTask.fromJson(
            TrueNasTaskKind.replication,
            json as Map<String, dynamic>,
          ),
      ];
      final summary = protectionSummary(
        tasks: _tasks(replication: tasks),
        pools: const [],
        now: _now,
      )!;
      // The failed one is disabled, so it reads Off and not failed.
      expect(_plain(summary.lead), 'Everything ran.');
      expect(_plain(summary.rest).endsWith(' 1 off.'), isTrue);
    });
  });
}
