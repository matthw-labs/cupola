import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/apps_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/data/virt_api.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_actions.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_detail_screen.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';
import 'package:cupola/core/capability/capability_scope.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';
import '../../test_helpers/tooltip_finders.dart';

/// Records every write the screen sends, by method and params. Reads answer
/// nothing: the confirmations are about writes only.
class _RecordingClient extends TrueNasWsClient {
  _RecordingClient() : super(baseUrl: 'https://nas.local', apiKey: 'key');

  final List<String> calls = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add(method);
    return null;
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
    return null;
  }
}

const _plex = TrueNasApp(
  name: 'plex',
  title: 'Plex',
  state: 'RUNNING',
  upgradeAvailable: true,
);

const _vm = TrueNasVirtInstance(
  id: 'win11',
  name: 'win11',
  type: 'VM',
  status: 'RUNNING',
);

/// A host with one button per app action, calling the same function the
/// list and the detail page call.
class _AppHost extends ConsumerWidget {
  const _AppHost({required this.action});
  final AppAction action;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: Center(
      child: FilledButton(
        onPressed: () =>
            appLifecycleAction(context, ref, app: _plex, action: action),
        child: const Text('Go'),
      ),
    ),
  );
}

Future<_RecordingClient> _pumpApp(WidgetTester tester, AppAction action) async {
  final client = _RecordingClient();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride({'truenas': const CapabilityGrant.readWrite()}),
        truenasAppsApiProvider.overrideWithValue(TrueNasAppsApi(client)),
      ],
      child: MaterialApp(home: _AppHost(action: action)),
    ),
  );
  await tester.pump();
  return client;
}

/// Taps the host's button, then answers the dialog with [answer] (a label).
Future<void> _answer(WidgetTester tester, String answer) async {
  await tester.tap(find.text('Go'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(answer));
  await tester.pumpAndSettle();
}

Future<_RecordingClient> _pumpVirt(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = _RecordingClient();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride({'truenas': const CapabilityGrant.readWrite()}),
        truenasVersionProvider.overrideWith((ref) async => null),
        truenasVirtApiProvider.overrideWithValue(TrueNasVirtApi(client)),
        truenasVirtInstancesProvider.overrideWith(
          (ref, type) async => const TrueNasVirtListing([_vm]),
        ),
        truenasVirtInstanceProvider.overrideWith((ref, id) async => _vm),
        truenasVirtDevicesProvider.overrideWith((ref, id) async => const []),
      ],
      child: MaterialApp(home: Scaffold(body: page)),
    ),
  );
  await tester.pumpAndSettle();
  return client;
}

/// Opens the instance's actions menu and picks [item]: the list's and the
/// detail's lifecycle control is the same widget.
Future<void> _pickVirt(WidgetTester tester, String item) async {
  await tester.tap(find.byUiTooltip('Actions for win11'));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

void main() {
  group('app confirmations', () {
    testWidgets('stop asks, Cancel runs nothing, Stop app runs it once', (
      tester,
    ) async {
      final client = await _pumpApp(tester, AppAction.stop);

      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.text('Stop Plex?'), findsOneWidget);
      expect(client.calls, isEmpty, reason: 'nothing runs before the answer');

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(client.calls, isEmpty);

      await _answer(tester, 'Stop app');
      expect(client.calls, ['app.stop']);
    });

    testWidgets('upgrade asks, Cancel runs nothing, Upgrade app runs it once', (
      tester,
    ) async {
      final client = await _pumpApp(tester, AppAction.upgrade);

      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.text('Upgrade Plex?'), findsOneWidget);
      expect(client.calls, isEmpty);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(client.calls, isEmpty);

      await _answer(tester, 'Upgrade app');
      expect(client.calls, ['app.upgrade']);
    });

    testWidgets(
      'an upgrade reads the rollback versions and the upgrade summary again',
      (tester) async {
        var rollbackReads = 0;
        var summaryReads = 0;
        final client = _RecordingClient();
        await tester.pumpWidget(
          ProviderScope(
            retry: (_, _) => null,
            overrides: [
              ...await settingsScopeOverrides(
                configured: const [ServiceKey.truenas],
              ),
              capabilityOverride({
                'truenas': const CapabilityGrant.readWrite(),
              }),
              truenasAppsApiProvider.overrideWithValue(TrueNasAppsApi(client)),
              truenasAppRollbackVersionsProvider.overrideWith((
                ref,
                name,
              ) async {
                rollbackReads++;
                return const ['1.0'];
              }),
              truenasAppUpgradeSummaryProvider.overrideWith((ref, name) async {
                summaryReads++;
                return const TrueNasUpgradeSummary(upgradeVersion: '2.0');
              }),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, _) {
                  ref.watch(truenasAppRollbackVersionsProvider('plex'));
                  ref.watch(truenasAppUpgradeSummaryProvider('plex'));
                  return Scaffold(
                    body: Center(
                      child: FilledButton(
                        onPressed: () => appLifecycleAction(
                          context,
                          ref,
                          app: _plex,
                          action: AppAction.upgrade,
                        ),
                        child: const Text('Go'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(rollbackReads, 1);
        expect(summaryReads, 1);

        await tester.tap(find.text('Go'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Upgrade app'));
        await tester.pumpAndSettle();

        expect(client.calls, ['app.upgrade']);
        expect(rollbackReads, 2);
        expect(summaryReads, 2);
      },
    );

    testWidgets('start is one tap: no question, it runs at once', (
      tester,
    ) async {
      final client = await _pumpApp(tester, AppAction.start);

      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(client.calls, ['app.start']);
    });
  });

  group('instance confirmations, from the list and the detail page', () {
    testWidgets(
      'list: stop asks, Cancel runs nothing, Stop instance runs once',
      (tester) async {
        final client = await _pumpVirt(
          tester,
          const Scaffold(
            body: Center(
              child: VirtLifecycleButton(instance: _vm, type: 'VM'),
            ),
          ),
        );

        await _pickVirt(tester, 'Stop');
        expect(find.text('Stop win11?'), findsOneWidget);
        expect(client.calls, isEmpty);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(client.calls, isEmpty);

        await _pickVirt(tester, 'Stop');
        await tester.tap(find.text('Stop instance'));
        await tester.pumpAndSettle();
        expect(client.calls, ['virt.instance.stop']);
      },
    );

    testWidgets(
      'list: restart asks, Cancel runs nothing, Restart instance runs once',
      (tester) async {
        final client = await _pumpVirt(
          tester,
          const Scaffold(
            body: Center(
              child: VirtLifecycleButton(instance: _vm, type: 'VM'),
            ),
          ),
        );

        await _pickVirt(tester, 'Restart');
        expect(find.text('Restart win11?'), findsOneWidget);
        expect(client.calls, isEmpty);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(client.calls, isEmpty);

        await _pickVirt(tester, 'Restart');
        await tester.tap(find.text('Restart instance'));
        await tester.pumpAndSettle();
        expect(client.calls, ['virt.instance.restart']);
      },
    );

    testWidgets(
      'detail: stop asks, Cancel runs nothing, Stop instance runs once',
      (tester) async {
        final client = await _pumpVirt(
          tester,
          const TrueNasVirtDetailScreen(id: 'win11', type: 'VM'),
        );

        await _pickVirt(tester, 'Stop');
        expect(find.text('Stop win11?'), findsOneWidget);
        expect(client.calls, isEmpty);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(client.calls, isEmpty);

        await _pickVirt(tester, 'Stop');
        await tester.tap(find.text('Stop instance'));
        await tester.pumpAndSettle();
        expect(client.calls, ['virt.instance.stop']);
      },
    );

    testWidgets(
      'detail: restart asks, Cancel runs nothing, Restart instance runs once',
      (tester) async {
        final client = await _pumpVirt(
          tester,
          const TrueNasVirtDetailScreen(id: 'win11', type: 'VM'),
        );

        await _pickVirt(tester, 'Restart');
        expect(find.text('Restart win11?'), findsOneWidget);
        expect(client.calls, isEmpty);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(client.calls, isEmpty);

        await _pickVirt(tester, 'Restart');
        await tester.tap(find.text('Restart instance'));
        await tester.pumpAndSettle();
        expect(client.calls, ['virt.instance.restart']);
      },
    );
  });
}
