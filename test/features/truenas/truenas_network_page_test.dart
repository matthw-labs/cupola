import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_settings_form.dart';

import '../../design_catalog/truenas_system_world.dart';
import '../../design_catalog/truenas_world.dart' show trueNasConnectionId;
import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

/// The Network page over the full network world. [url] is the address the
/// connection reaches TrueNAS at; [world] replaces the world's answers.
Future<void> _pump(
  WidgetTester tester, {
  CapabilityGrant grant = const CapabilityGrant.readWrite(),
  String? url,
  Map<String, Object?>? world,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final overrides = [
    ...await settingsScopeOverrides(
      configured: const [ServiceKey.truenas],
      customize: url == null
          ? null
          : (s) => s.copyWithService(
              ServiceKey.truenas,
              url: url,
              apiKey: 'truenas-key',
            ),
    ),
    truenasClientProvider.overrideWithValue(
      TrueNasSystemCatalogBackend(world ?? trueNasNetworkWorld()),
    ),
    capabilityOverride({trueNasConnectionId: grant}),
  ];
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: const MaterialApp(home: TrueNasNetworkScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

/// [world] with the network config replaced by [config].
Map<String, Object?> _withConfig(Map<String, Object?> config) => {
  ...trueNasNetworkWorld(),
  'network.configuration.config': config,
};

void main() {
  testWidgets('the three sections, each with its values', (tester) async {
    await _pump(tester);

    expect(find.text('Network'), findsWidgets);
    expect(find.text('This machine'), findsOneWidget);
    expect(find.text('The way out'), findsOneWidget);
    expect(find.text('Interfaces'), findsOneWidget);

    expect(find.text('Name'), findsOneWidget);
    expect(find.text('nas'), findsOneWidget);
    expect(find.text('Domain'), findsOneWidget);
    expect(find.text('local'), findsOneWidget);
    expect(find.text('Gateway'), findsOneWidget);
    expect(find.text('192.168.1.1'), findsWidgets);
    expect(find.text('Name servers'), findsOneWidget);
    expect(find.text('192.168.1.1\n1.1.1.1'), findsOneWidget);
  });

  testWidgets('an empty name server slot is left out of the list', (
    tester,
  ) async {
    await _pump(tester);

    // Slot 3 is '' in the world: the list holds two servers, not three.
    expect(find.textContaining('1.1.1.1'), findsOneWidget);
    expect(find.text('192.168.1.1\n1.1.1.1'), findsOneWidget);
  });

  testWidgets('the IPv6 gateway row shows only when TrueNAS has one', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('IPv6 gateway'), findsOneWidget);
    expect(find.text('fe80::1'), findsOneWidget);

    await _pump(
      tester,
      world: _withConfig({
        'hostname': 'nas',
        'domain': 'local',
        'ipv4gateway': '192.168.1.1',
        'ipv6gateway': '',
        'nameserver1': '192.168.1.1',
      }),
    );
    expect(find.text('IPv6 gateway'), findsNothing);
  });

  testWidgets('an interface reads its addresses and mode, and its link state', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('enp3s0'), findsOneWidget);
    expect(
      find.text(
        '192.168.1.10/24${dotSeparator}fe80::10/64${dotSeparator}fixed address',
      ),
      findsOneWidget,
    );
    expect(find.text('br0'), findsOneWidget);
    expect(find.text('192.168.1.20/24${dotSeparator}DHCP'), findsOneWidget);
    expect(find.text('Up'), findsNWidgets(2));
    expect(find.text('No link'), findsOneWidget);
  });

  testWidgets(
    'an interface with no address says DHCP, not a dash or an empty line',
    (tester) async {
      await _pump(tester);

      expect(find.text('DHCP'), findsOneWidget);
    },
  );

  testWidgets('an unknown figure reads the dash, never a zero or nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      world: _withConfig({
        'hostname': 'nas',
        'ipv4gateway': '192.168.1.1',
        'nameserver1': '192.168.1.1',
      }),
    );

    final domainRow = find.ancestor(
      of: find.text('Domain'),
      matching: find.byType(Row),
    );
    expect(
      find.descendant(of: domainRow.first, matching: find.text('—')),
      findsOneWidget,
    );
  });

  testWidgets('the reach sentence names the address and its interface', (
    tester,
  ) async {
    await _pump(tester, url: 'https://192.168.1.10');

    expect(
      find.text('Cupola reaches TrueNAS at 192.168.1.10, through enp3s0.'),
      findsOneWidget,
    );
  });

  testWidgets('no reach sentence when Cupola reaches TrueNAS by a name', (
    tester,
  ) async {
    await _pump(tester, url: 'https://nas.local');

    expect(find.textContaining('Cupola reaches TrueNAS'), findsNothing);
  });

  testWidgets('no reach sentence when no interface carries the address', (
    tester,
  ) async {
    await _pump(tester, url: 'https://10.9.9.9');

    expect(find.textContaining('Cupola reaches TrueNAS'), findsNothing);
  });

  testWidgets('a row opens its form when the key may write the network', (
    tester,
  ) async {
    await _pump(tester);

    await tester.tap(find.text('Domain'));
    await tester.pumpAndSettle();

    expect(find.byType(TrueNasSettingsForm), findsOneWidget);
    expect(find.text('Name and domain'), findsOneWidget);
  });

  testWidgets('without the network role the rows dim and open no form', (
    tester,
  ) async {
    await _pump(tester, grant: const CapabilityGrant.readOnly());

    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();

    expect(find.byType(TrueNasSettingsForm), findsNothing);
    expect(
      find.text('This TrueNAS key can\'t change the name of this machine.'),
      findsOneWidget,
    );
  });
}
