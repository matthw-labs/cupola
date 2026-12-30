import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/capability_banner.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/fixtures.dart';
import '../../test_helpers/settings_scope.dart';
import '../../test_helpers/tooltip_finders.dart';

/// A NAS that has the methods in [answers] and no other: what tells 25.04.0,
/// 25.10 and 27 apart. Commands are the calls in [commands].
class _Nas extends TrueNasWsClient {
  _Nas(this.answers) : super(baseUrl: 'https://nas.local', apiKey: 'k');

  final Map<String, Object?> answers;

  /// How many times each method was called.
  final Map<String, int> asked = {};
  final List<(String, Object?)> commands = [];

  static const _verbs = {'start', 'stop', 'restart', 'resume', 'delete'};

  FutureOr<Object?> _answer(String method, List<dynamic> params) {
    asked.update(method, (count) => count + 1, ifAbsent: () => 1);
    if (_verbs.contains(method.split('.').last)) {
      commands.add((method, params.first));
    }
    if (!answers.containsKey(method)) {
      throw const TrueNasRpcException('Method not found', unknownMethod: true);
    }
    final answer = answers[method];
    if (answer is Exception) throw answer;
    if (answer is Completer<Object?>) return answer.future;
    // A query by id answers the one row, as the middleware filters it.
    if (answer is List && params.isNotEmpty) {
      final id = ((params.first as List).first as List).last;
      return [
        for (final row in answer)
          if ((row as Map)['id'] == id) row,
      ];
    }
    return answer;
  }

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => _answer(method, params);

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async => _answer(method, params);
}

const _noPool = {'pool': null, 'state': 'NO_POOL'};
const _pool = {'pool': 'tank', 'state': 'INITIALIZED'};
const _incus = [
  {'id': 'legacy', 'name': 'legacy', 'type': 'VM', 'status': 'STOPPED'},
  {'id': 'alpine', 'name': 'alpine', 'type': 'CONTAINER', 'status': 'RUNNING'},
];

List<dynamic> get _vms => jsonFixtureList('truenas/vm_query_25_10.json');
List<dynamic> get _containers =>
    jsonFixtureList('truenas/container_query_27.json');

/// 25.10 with classic VMs, and no pool chosen for Incus.
Map<String, Object?> _classicOnly() => {
  'system.version': 'TrueNAS-25.10.10',
  'virt.global.config': _noPool,
  'virt.instance.query': <Object>[],
  'vm.query': _vms,
  'vm.get_memory_usage': 2147483648,
};

/// 25.04.0, where Incus is all there is.
Map<String, Object?> _incusOnly() => {
  'system.version': 'TrueNAS-25.04.0',
  'virt.global.config': _pool,
  'virt.instance.query': _incus,
  'virt.instance.device_list': <Object>[],
};

/// 25.10 with both.
Map<String, Object?> _both() => {
  ..._classicOnly(),
  'virt.global.config': _pool,
  'virt.instance.query': _incus,
};

/// 27: no `virt.*` at all.
Map<String, Object?> _v27() => {
  'system.version': 'TrueNAS-27.0.1',
  'vm.query': _vms,
  'container.query': _containers,
};

Future<_Nas> _pump(
  WidgetTester tester,
  Widget page,
  Map<String, Object?> answers, {
  CapabilityGrant grant = const CapabilityGrant.readWrite(),
}) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final nas = _Nas(answers);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        truenasClientProvider.overrideWithValue(nas),
        capabilityOverride({'truenas': grant}),
      ],
      child: MaterialApp(home: Scaffold(body: page)),
    ),
  );
  await tester.pumpAndSettle();
  return nas;
}

const _vmsPage = TrueNasVirtScreen(type: 'VM');
const _containersPage = TrueNasVirtScreen(type: 'CONTAINER');

Future<void> _pick(WidgetTester tester, String name, String item) async {
  await tester.tap(find.byUiTooltip('Actions for $name'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

void main() {
  group('VMs', () {
    testWidgets('with only classic ones, they are listed without a word about '
        'the Incus pool', (tester) async {
      await _pump(tester, _vmsPage, _classicOnly());

      expect(find.text('HAOS'), findsOneWidget);
      expect(find.text('win11'), findsOneWidget);
      expect(
        find.text(['4 vCPU', formatSize(4 << 30)].join(dotSeparator)),
        findsOneWidget,
      );
      expect(find.textContaining('not set up'), findsNothing);
    });

    testWidgets('a classic one starts, stops and restarts by its own methods', (
      tester,
    ) async {
      final nas = await _pump(tester, _vmsPage, {
        ..._classicOnly(),
        'vm.start': null,
        'vm.restart': null,
      });

      await tester.tap(find.byUiTooltip('Start win11'));
      await tester.pumpAndSettle();
      expect(find.text('Started win11'), findsOneWidget);

      await _pick(tester, 'HAOS', 'Restart');
      // TrueNAS turns a guest off when it does not answer, so the question
      // says so before it is agreed to.
      expect(find.textContaining('it is turned off'), findsOneWidget);
      await tester.tap(find.text('Restart instance'));
      await tester.pumpAndSettle();

      expect(nas.commands, [('vm.start', 2), ('vm.restart', 1)]);
    });

    testWidgets('a stop the guest ignored is said, never called done', (
      tester,
    ) async {
      final nas = await _pump(tester, _vmsPage, {
        ..._classicOnly(),
        'vm.stop': null,
      });

      await _pick(tester, 'HAOS', 'Stop');
      await tester.tap(find.text('Stop instance'));
      await tester.pumpAndSettle();

      expect(nas.commands, [('vm.stop', 1)]);
      expect(
        find.text(
          'Could not stop HAOS\n'
          'It was asked to shut down and is still running.',
        ),
        findsOneWidget,
      );
      expect(find.text('Stopped HAOS'), findsNothing);
    });

    testWidgets('a Retry draws the wait and reads the VM again, as the first '
        'one did', (tester) async {
      final answers = {..._classicOnly(), 'vm.stop': null};
      final nas = await _pump(tester, _vmsPage, answers);
      await _pick(tester, 'HAOS', 'Stop');
      await tester.tap(find.text('Stop instance'));
      await tester.pumpAndSettle();
      final read = nas.asked['vm.query']!;

      final stopping = Completer<Object?>();
      nas.answers['vm.stop'] = stopping;
      nas.answers['vm.query'] = [
        for (final row in _vms)
          {
            ...(row as Map).cast<String, Object?>(),
            'status': {'state': 'STOPPED'},
          },
      ];
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.bySemanticsLabel(RegExp('Stopping HAOS')), findsOneWidget);

      stopping.complete(null);
      await tester.pumpAndSettle();
      // Once to check the guest, once for the page.
      expect(nas.asked['vm.query'], greaterThanOrEqualTo(read + 2));
      expect(find.byUiTooltip('Start HAOS'), findsOneWidget);
    });

    testWidgets('while a stop waits for the guest, the row says so and offers '
        'no second one', (tester) async {
      final stopping = Completer<Object?>();
      await _pump(tester, _vmsPage, {..._classicOnly(), 'vm.stop': stopping});

      await tester.tap(find.byUiTooltip('Actions for HAOS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stop instance'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(
        find.text(
          ['Stopping', '4 vCPU', formatSize(4 << 30)].join(dotSeparator),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Stopping HAOS')), findsOneWidget);
      expect(find.byUiTooltip('Actions for HAOS'), findsNothing);

      stopping.complete(null);
      await tester.pumpAndSettle();
      expect(find.byUiTooltip('Actions for HAOS'), findsOneWidget);
    });

    testWidgets('a suspended one is resumed, since start refuses it', (
      tester,
    ) async {
      final nas = await _pump(tester, _vmsPage, {
        ..._classicOnly(),
        'vm.query': [
          {
            'id': 7,
            'name': 'paused',
            'memory': 1024,
            'status': {'state': 'SUSPENDED'},
          },
        ],
        'vm.resume': null,
      });

      expect(find.textContaining('Frozen'), findsOneWidget);
      await tester.tap(find.byUiTooltip('Resume paused'));
      await tester.pumpAndSettle();
      expect(nas.commands, [('vm.resume', 7)]);
    });

    testWidgets('with only Incus, nothing about them changed', (tester) async {
      final nas = await _pump(tester, _vmsPage, {
        ..._incusOnly(),
        'virt.instance.start': null,
      });

      expect(find.text('legacy'), findsOneWidget);
      expect(find.text('alpine'), findsNothing);
      expect(find.text('Incus'), findsNothing);
      expect(find.byUiTooltip('New VM'), findsOneWidget);

      await tester.tap(find.byUiTooltip('Start legacy'));
      await tester.pumpAndSettle();
      expect(find.text('Starting legacy'), findsOneWidget);
      expect(nas.commands, [('virt.instance.start', 'legacy')]);
    });

    testWidgets('with only Incus and no pool, the page says it is not set up', (
      tester,
    ) async {
      await _pump(tester, _vmsPage, {
        ..._incusOnly(),
        'virt.global.config': _noPool,
        'virt.instance.query': <Object>[],
      });

      expect(
        find.text('Virtualization is not set up on this TrueNAS'),
        findsOneWidget,
      );
    });

    testWidgets('with both, one list, and the Incus one says it is', (
      tester,
    ) async {
      final nas = await _pump(tester, _vmsPage, {
        ..._both(),
        'vm.start': null,
        'virt.instance.start': null,
      });

      expect(find.text('HAOS'), findsOneWidget);
      expect(find.text('legacy'), findsOneWidget);
      expect(find.text('Incus'), findsOneWidget);

      await tester.tap(find.byUiTooltip('Start win11'));
      await tester.pumpAndSettle();
      await tester.tap(find.byUiTooltip('Start legacy'));
      await tester.pumpAndSettle();
      expect(nas.commands, [
        ('vm.start', 2),
        ('virt.instance.start', 'legacy'),
      ]);
    });

    testWidgets('one subsystem not answering leaves the other, with a line', (
      tester,
    ) async {
      await _pump(tester, _vmsPage, {
        ..._both(),
        'vm.query': const TrueNasRpcException('boom'),
      });

      expect(find.text('legacy'), findsOneWidget);
      expect(find.textContaining('some VMs are not shown'), findsOneWidget);
    });

    testWidgets('New VM is not offered where TrueNAS always refuses it', (
      tester,
    ) async {
      await _pump(tester, _vmsPage, {
        ..._classicOnly(),
        'vm.query': <Object>[],
      });

      expect(find.byType(FloatingActionButton), findsNothing);
      expect(
        find.text('No VMs yet. New ones are made in the TrueNAS web UI.'),
        findsOneWidget,
      );
    });

    testWidgets('on 27 the classic ones are listed with no Incus there', (
      tester,
    ) async {
      await _pump(tester, _vmsPage, _v27());

      expect(find.text('HAOS'), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('a key that may not write VMs dims them, and says why', (
      tester,
    ) async {
      final nas = await _pump(tester, _vmsPage, {
        ..._classicOnly(),
        'vm.start': null,
      }, grant: CapabilityGrant.partial({TrueNasCapabilityArea.virt.key}));

      expect(find.byType(CapabilityBanner), findsOneWidget);
      await tester.tap(find.byUiTooltip('Start win11'));
      await tester.pumpAndSettle();
      expect(find.text("This TrueNAS key can't start VMs."), findsOneWidget);
      expect(nas.commands, isEmpty);
    });

    testWidgets('a key that may write VMs and not Incus is not warned about '
        'Incus it does not see', (tester) async {
      await _pump(
        tester,
        _vmsPage,
        _classicOnly(),
        grant: CapabilityGrant.partial({TrueNasCapabilityArea.vm.key}),
      );

      expect(find.byType(CapabilityBanner), findsNothing);
    });
  });

  group("a classic VM's page", () {
    testWidgets('draws its CPUs, memory, disks and autostart, and offers no '
        'delete', (tester) async {
      await _pump(
        tester,
        const TrueNasVirtDetailScreen(id: 'vm.1', type: 'VM'),
        _classicOnly(),
      );

      expect(find.text('HAOS'), findsWidgets);
      expect(find.text('vm.1'), findsNothing);
      for (final fact in [
        trueNasCpuLayout((sockets: 1, cores: 2, threads: 2)),
        formatSize(4 << 30),
        formatSize(2 << 30),
        'Yes',
        'tank/vms/haos',
        'br0',
      ]) {
        expect(find.text(fact), findsOneWidget, reason: fact);
      }
      expect(find.byUiTooltip('Delete instance'), findsNothing);
    });

    testWidgets('a memory figure that does not come is the dash, and one for '
        'a VM that is off is not asked', (tester) async {
      await _pump(
        tester,
        const TrueNasVirtDetailScreen(id: 'vm.1', type: 'VM'),
        {
          ..._classicOnly(),
          'vm.get_memory_usage': const TrueNasRpcException('no'),
        },
      );
      expect(find.text('Memory held'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(
        tester,
        const TrueNasVirtDetailScreen(id: 'vm.2', type: 'VM'),
        _classicOnly(),
      );
      expect(find.text('Memory held'), findsNothing);
    });
  });

  group('containers', () {
    testWidgets('on 25.10 they are still Incus, gated on its pool', (
      tester,
    ) async {
      await _pump(tester, _containersPage, _classicOnly());
      expect(
        find.text('Virtualization is not set up on this TrueNAS'),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester, _containersPage, _both());
      expect(find.text('alpine'), findsOneWidget);
      expect(find.textContaining('experimental'), findsOneWidget);
      expect(find.byUiTooltip('New container'), findsOneWidget);
    });

    testWidgets('on 27 they are listed, with no note, no pool and no New', (
      tester,
    ) async {
      await _pump(tester, _containersPage, _v27());

      expect(find.text('web'), findsOneWidget);
      expect(find.text('dns'), findsOneWidget);
      expect(find.textContaining('experimental'), findsNothing);
      expect(find.byType(FloatingActionButton), findsNothing);
    });

    testWidgets('on 27 a restart is a stop and a start', (tester) async {
      final nas = await _pump(tester, _containersPage, {
        ..._v27(),
        'container.stop': null,
        'container.start': null,
      });

      await _pick(tester, 'web', 'Restart');
      await tester.tap(find.text('Restart instance'));
      await tester.pumpAndSettle();

      expect(nas.commands, [('container.stop', 1), ('container.start', 1)]);
      expect(find.text('Restarted web'), findsOneWidget);
    });

    testWidgets('on 27 a page draws the limit and the devices', (tester) async {
      await _pump(
        tester,
        const TrueNasVirtDetailScreen(id: 'container.1', type: 'CONTAINER'),
        _v27(),
      );

      expect(find.text('Memory limit'), findsOneWidget);
      expect(find.text(formatSize(2 << 30)), findsOneWidget);
      expect(find.text('/mnt/tank/media'), findsOneWidget);
      expect(find.text('at /media'), findsOneWidget);
      expect(find.text('vCPUs'), findsNothing);
    });

    testWidgets('on 27 a running one says to stop it before a delete, and a '
        'stopped one is deleted once confirmed', (tester) async {
      final running = await _pump(
        tester,
        const TrueNasVirtDetailScreen(id: 'container.1', type: 'CONTAINER'),
        {..._v27(), 'container.delete': null},
      );
      await tester.tap(find.byUiTooltip('Delete container'));
      await tester.pumpAndSettle();
      expect(find.text('Stop web to delete it.'), findsOneWidget);
      expect(running.commands, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      final stopped = await _pump(
        tester,
        const TrueNasVirtDetailScreen(id: 'container.2', type: 'CONTAINER'),
        {
          ..._v27(),
          'container.delete': const TrueNasJobException(
            '[ENOTEMPTY] container_delete.recursive: has 2 snapshot(s).',
          ),
        },
      );
      await tester.tap(find.byUiTooltip('Delete container'));
      await tester.pumpAndSettle();
      expect(find.text('Delete "dns"?'), findsOneWidget);
      expect(stopped.commands, isEmpty);
      await tester.tap(find.text('Delete container'));
      await tester.pumpAndSettle();
      expect(stopped.commands, [('container.delete', 2)]);
      expect(
        find.textContaining('Its dataset holds snapshots'),
        findsOneWidget,
      );
    });
  });
}
