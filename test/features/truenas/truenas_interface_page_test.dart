import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_interface_page.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_interface_trial.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../design_catalog/truenas_world.dart' show trueNasConnectionId;
import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';
import '../../test_helpers/truenas_interface_fakes.dart';

SettingsModel _home(SettingsModel s) => s.copyWithService(
  ServiceKey.truenas,
  url: 'https://192.168.1.10',
  apiKey: 'k',
);

class _Rig {
  _Rig(this.container, this.clock, this.device);
  final ProviderContainer container;
  final TrialClock clock;
  final TrialDevice device;
}

Future<_Rig> _rig() async {
  final clock = TrialClock();
  final device = TrialDevice(clock, oldHost: '192.168.1.10');
  final main = TrialMainClient(device, version: '25.04.2.6');
  final container = ProviderContainer(
    overrides: [
      ...await settingsScopeOverrides(
        configured: const [ServiceKey.truenas],
        customize: _home,
      ),
      truenasClientProvider.overrideWithValue(main),
      truenasProbeFactoryProvider.overrideWithValue(
        (reach, key) => TrialProbe(device, reach.url, key),
      ),
      truenasTrialClockProvider.overrideWithValue(() => clock.now),
      capabilityOverride({
        trueNasConnectionId: const CapabilityGrant.readWrite(),
      }),
    ],
  );
  addTearDown(container.dispose);
  return _Rig(container, clock, device);
}

/// Pumps the page on a phone, in the scope of [rig]'s container.
Future<void> _pumpPage(WidgetTester tester, _Rig rig) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: rig.container,
      child: const MaterialApp(
        home: TrueNasInterfacePage(interfaceName: 'enp3s0'),
      ),
    ),
  );
  await _transition(tester);
}

/// Lets a route or sheet finish its transition. Not `pumpAndSettle`: a trial
/// on screen polls every second, so the frames never settle.
Future<void> _transition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// One second of the page's clock: the fake TrueNAS counts with it, and the
/// page's poller fires.
Future<void> _seconds(WidgetTester tester, _Rig rig, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    rig.clock.advance(1);
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  testWidgets('the page shows the address and the settings TrueNAS keeps read '
      'only', (tester) async {
    final rig = await _rig();
    await _pumpPage(tester, rig);

    expect(find.text('enp3s0'), findsWidgets);
    expect(find.text('Get an address by DHCP'), findsOneWidget);
    expect(find.widgetWithText(TextField, '192.168.1.10/24'), findsOneWidget);
    expect(find.text('MTU'), findsOneWidget);
    expect(find.text('1500'), findsOneWidget);
    expect(find.text('IPv6 addresses'), findsOneWidget);
    expect(find.text('fe80::10/64'), findsOneWidget);
    expect(find.text('Change in TrueNAS'), findsWidgets);
  });

  testWidgets('an address needs an IPv4 and a prefix from 1 to 32; the review '
      'opens only for a valid change', (tester) async {
    final rig = await _rig();
    await _pumpPage(tester, rig);

    await tester.enterText(find.byType(TextField), '192.168.1.30');
    await tester.pump();
    expect(
      find.text('Add the prefix length after a slash, such as /24.'),
      findsOneWidget,
    );
    expect(find.text('Review changes'), findsNothing);

    await tester.enterText(find.byType(TextField), '192.168.1.30/33');
    await tester.pump();
    expect(
      find.text('The prefix must be a number from 1 to 32.'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), '192.168.1.30/24');
    await tester.pump();
    expect(find.text('Review changes'), findsOneWidget);
  });

  testWidgets('the review says what TrueNAS does; Try starts the trial', (
    tester,
  ) async {
    final rig = await _rig();
    await _pumpPage(tester, rig);

    await tester.enterText(find.byType(TextField), '192.168.1.30/24');
    await tester.pump();
    await tester.tap(find.text('Review changes'));
    await tester.pumpAndSettle();

    expect(find.text('Try the new settings on enp3s0?'), findsOneWidget);
    expect(
      find.textContaining(
        'TrueNAS tries them for 60 seconds. Cupola reconnects at 192.168.1.30',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Try for 60 seconds'));
    await _transition(tester);

    expect(find.text('Trying the new settings'), findsOneWidget);
    expect(
      rig.container.read(truenasInterfaceTrialProvider),
      isA<TrialTrying>(),
    );
  });

  testWidgets('a covered page reads nothing: no probe while another route is '
      'on top', (tester) async {
    final rig = await _rig();
    final trial = rig.container.read(truenasInterfaceTrialProvider.notifier);
    await trial.start(
      iface: const TrueNasInterface(
        name: 'enp3s0',
        type: 'PHYSICAL',
        addresses: ['192.168.1.10/24'],
        ipv4Dhcp: false,
        configuredAliases: [
          TrueNasAlias(type: 'INET', address: '192.168.1.10', netmask: 24),
        ],
      ),
      ipv4Dhcp: false,
      address: const Ipv4Cidr('192.168.1.30', 24),
    );
    rig.device.blocked.add('192.168.1.30');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: rig.container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const TrueNasInterfacePage(interfaceName: 'enp3s0'),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _transition(tester);

    await _seconds(tester, rig, 4);
    final probesWhileShown = rig.device.probed.length;
    expect(probesWhileShown, greaterThan(0));

    // Another route covers the page: no probe may follow for 40 seconds.
    final navigator = Navigator.of(
      tester.element(find.byType(TrueNasInterfacePage)),
    );
    navigator.push(MaterialPageRoute<void>(builder: (_) => const SizedBox()));
    await _transition(tester);
    await _seconds(tester, rig, 40);
    expect(rig.device.probed.length, probesWhileShown);
  });

  testWidgets('while a trial runs the back control is dimmed, keeps its 44pt '
      'target, says why in its hint, and a press says why again', (
    tester,
  ) async {
    final rig = await _rig();
    final trial = rig.container.read(truenasInterfaceTrialProvider.notifier);
    await trial.start(
      iface: const TrueNasInterface(
        name: 'enp3s0',
        type: 'PHYSICAL',
        addresses: ['192.168.1.10/24'],
        ipv4Dhcp: false,
        configuredAliases: [
          TrueNasAlias(type: 'INET', address: '192.168.1.10', netmask: 24),
        ],
      ),
      ipv4Dhcp: false,
      address: const Ipv4Cidr('192.168.1.30', 24),
    );
    final semantics = tester.ensureSemantics();
    await _pumpPage(tester, rig);

    final back = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'Back',
    );
    expect(back, findsOneWidget);
    expect(tester.getSize(back).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(back).height, greaterThanOrEqualTo(44));
    expect(
      tester
          .widgetList<Opacity>(
            find.ancestor(of: back, matching: find.byType(Opacity)),
          )
          .map((o) => o.opacity),
      contains(0.4),
    );
    expect(
      tester
          .widgetList<Semantics>(
            find.ancestor(of: back, matching: find.byType(Semantics)),
          )
          .map((w) => w.properties.hint),
      anyElement(contains('keep or undo')),
    );

    await tester.tap(back);
    await _transition(tester);
    expect(find.textContaining('keep or undo'), findsWidgets);
    semantics.dispose();
  });
}
