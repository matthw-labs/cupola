// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/widgets/selection_pills.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_providers.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';
import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import '../../test_helpers/capability_overrides.dart';
import '../../test_helpers/settings_scope.dart';

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        capabilityOverride({'truenas': const CapabilityGrant.readWrite()}),
        truenasVersionProvider.overrideWith((ref) async => null),
        truenasVirtGlobalProvider.overrideWith(
          (ref) async =>
              const TrueNasVirtGlobalConfig(pool: 'tank', state: 'INITIALIZED'),
        ),
        truenasVirtInstancesProvider.overrideWith(
          (ref, type) async => const [
            TrueNasVirtInstance(
              id: 'win11',
              name: 'win11',
              type: 'VM',
              status: 'STOPPED',
            ),
          ],
        ),
      ],
      child: MaterialApp(home: Scaffold(body: page)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'under the Apps tab the VMs view draws one switch, the views bar',
    (tester) async {
      await _pump(
        tester,
        const TrueNasTabHost(
          tab: ServiceTab.apps,
          view: TrueNasView.vms,
          topPadding: ServiceOverviewPage.hostedTopPadding,
          child: TrueNasVirtScreen(type: 'VM'),
        ),
      );

      // The views bar is the one switch; the page draws no pills of its own.
      expect(find.bySemanticsLabel('Apps views'), findsOneWidget);
      expect(find.byType(SelectionPills<TrueNasVirtKind>), findsNothing);
      // The VMs view draws the VMs: the type the view names, not the first.
      expect(
        find.byWidgetPredicate((w) => w is TrueNasVirtScreen && w.type == 'VM'),
        findsOneWidget,
      );
      expect(find.text('win11'), findsOneWidget);
    },
  );

  testWidgets('unhosted, the page keeps its own pills', (tester) async {
    await _pump(tester, const TrueNasVirtScreen(type: 'VM'));

    expect(find.bySemanticsLabel('Apps views'), findsNothing);
    expect(find.byType(SelectionPills<TrueNasVirtKind>), findsOneWidget);
  });
}
