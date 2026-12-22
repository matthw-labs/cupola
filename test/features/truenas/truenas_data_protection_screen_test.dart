import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/presentation/data_protection/truenas_data_protection_screen.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

/// Answers the reads from [world] and records every method called. A read
/// named in [failing] throws, the way a dead middleware does.
class _ProtectionClient extends TrueNasWsClient {
  _ProtectionClient(this.world, {this.failing = const {}})
    : super(baseUrl: 'https://nas.local', apiKey: 'key');

  final Map<String, Object?> world;
  final Set<String> failing;
  final List<String> calls = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add(method);
    if (failing.contains(method)) throw StateError('no answer from $method');
    return world[method];
  }

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async {
    calls.add(method);
    return world[method];
  }
}

Map<String, dynamic> _date(DateTime at) => {
  r'$date': at.millisecondsSinceEpoch,
};

Map<String, dynamic> _cron(String hour) => {
  'minute': '0',
  'hour': hour,
  'dom': '*',
  'month': '*',
  'dow': '*',
};

/// One replication that failed, one running, and a pool scrubbed long ago
/// with no scrub task.
Map<String, Object?> _world({DateTime? now}) {
  final at = now ?? DateTime.now();
  return {
    'replication.query': [
      {
        'id': 1,
        'name': 'flash-to-data',
        'direction': 'PUSH',
        'transport': 'SSH',
        'enabled': true,
        'auto': false,
        'schedule': _cron('3'),
        'state': {
          'state': 'FINISHED',
          'datetime': _date(at.subtract(const Duration(hours: 3))),
        },
      },
      {
        'id': 2,
        'name': 'flash-to-other',
        'direction': 'PUSH',
        'transport': 'SSH',
        'enabled': true,
        'auto': false,
        'schedule': _cron('4'),
        'state': {
          'state': 'ERROR',
          'datetime': _date(at.subtract(const Duration(hours: 2))),
          'error':
              "[EFAULT] Failed connecting to remote host 'nas2.lan': "
              'ssh: connect to host nas2.lan port 22: Connection refused',
        },
      },
      {
        'id': 3,
        'name': 'photos-to-offsite',
        'direction': 'PUSH',
        'transport': 'SSH',
        'enabled': true,
        'auto': false,
        'schedule': _cron('5'),
        'state': {'state': 'RUNNING'},
      },
    ],
    'pool.snapshottask.query': <Map<String, dynamic>>[],
    'cloudsync.query': <Map<String, dynamic>>[],
    'rsynctask.query': <Map<String, dynamic>>[],
    'pool.scrub.query': [
      {
        'id': 1,
        'pool_name': 'tank',
        'threshold': 35,
        'enabled': true,
        'schedule': {
          'minute': '0',
          'hour': '0',
          'dom': '1',
          'month': '*',
          'dow': '*',
        },
      },
    ],
    'pool.query': [
      {
        'id': 1,
        'name': 'tank',
        'status': 'ONLINE',
        'healthy': true,
        'scan': {
          'function': 'SCRUB',
          'state': 'FINISHED',
          'errors': 0,
          'end_time': _date(at.subtract(const Duration(days: 2))),
        },
      },
      {
        'id': 2,
        'name': 'archive',
        'status': 'ONLINE',
        'healthy': true,
        'scan': {
          'function': 'SCRUB',
          'state': 'FINISHED',
          'errors': 0,
          'end_time': _date(at.subtract(const Duration(days: 41))),
        },
      },
    ],
  };
}

Future<_ProtectionClient> _pump(
  WidgetTester tester, {
  Map<String, Object?>? world,
  Set<String> failing = const {},
  CapabilityGrant grant = const CapabilityGrant.readWrite(),
}) async {
  final client = _ProtectionClient(world ?? _world(), failing: failing);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride({'truenas': grant}),
        truenasClientProvider.overrideWithValue(client),
      ],
      child: const MaterialApp(
        home: Scaffold(body: TrueNasDataProtectionScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return client;
}

void main() {
  testWidgets('the summary leads with the failure and names the task', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.textContaining('1\u00A0task failed.'), findsOneWidget);
    expect(find.textContaining('flash-to-other.'), findsOneWidget);
    expect(
      find.textContaining(
        'Pool archive has not been scrubbed for 41\u00A0days.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a task row speaks one sentence: name, outcome, schedule', (
    tester,
  ) async {
    await _pump(tester);
    expect(
      find.bySemanticsLabel(
        RegExp('flash-to-data, Succeeded 3.h ago, Every day at 03:00'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Run now is hidden while a task runs', (tester) async {
    await _pump(tester);
    // Three replications; the running one has no Run now. The scrub of tank
    // is scheduled and not running, so it has one too; archive has one.
    final runButtons = find.byIcon(Symbols.play_arrow_rounded);
    // flash-to-data, flash-to-other, tank, archive.
    expect(runButtons, findsNWidgets(4));
    expect(
      find.bySemanticsLabel(RegExp('photos-to-offsite, In progress')),
      findsOneWidget,
    );
  });

  testWidgets(
    'the sheet shows the failure in full, and Delete asks first; Cancel deletes nothing',
    (tester) async {
      final client = await _pump(tester);
      await tester.tap(
        find.bySemanticsLabel(RegExp('flash-to-other, Failed')).first,
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('ssh: connect to host nas2.lan port 22'),
        findsOneWidget,
      );

      await tester.tap(find.text('Delete task…'));
      await tester.pumpAndSettle();
      expect(find.text('Delete task?'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(client.calls.where((c) => c.endsWith('.delete')), isEmpty);
    },
  );

  testWidgets(
    'a read-only key: the delete in the sheet says why and makes no call',
    (tester) async {
      final client = await _pump(
        tester,
        grant: const CapabilityGrant.readOnly(),
      );
      await tester.tap(
        find.bySemanticsLabel(RegExp('flash-to-other, Failed')).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete task…'));
      await tester.pumpAndSettle();
      expect(
        find.text(trueNasBlockedMessage('delete replication')),
        findsOneWidget,
      );
      expect(client.calls.where((c) => c.endsWith('.delete')), isEmpty);
    },
  );

  testWidgets('a pool with no scrub task has no switch', (tester) async {
    await _pump(tester);
    // Switches: flash-to-data, flash-to-other, photos-to-offsite, and tank's
    // scrub task. archive has none.
    expect(find.byType(Switch), findsNWidgets(4));
    expect(find.text('archive'), findsOneWidget);
    expect(find.textContaining('Not scrubbed for 41 days'), findsOneWidget);
  });

  testWidgets('a failed read shows its failure and no summary', (tester) async {
    await _pump(tester, failing: const {'replication.query'});
    expect(find.textContaining('task failed.'), findsNothing);
    expect(find.textContaining('Everything ran.'), findsNothing);
    expect(find.textContaining('In progress:'), findsNothing);
    // The other groups still answer.
    expect(find.text('Scrub'), findsOneWidget);
  });
}
