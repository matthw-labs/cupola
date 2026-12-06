// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/features/activity/presentation/widgets/decision_fault_card.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';

import '../../../test_helpers/capability_overrides.dart';
import '../../../test_helpers/settings_scope.dart';

/// A TrueNAS alert that a connection other than the lens raised: the lens is
/// `truenas`, the alert comes from `truenas-b`.
DashboardDecision _alertFrom(String instanceId) => DashboardDecision(
  kind: DecisionKind.storageAlert,
  id: 'truenas-$instanceId-x1',
  service: ServiceKey.truenas,
  title: 'Disk hot',
  detail: 'nas-b',
  occurredAt: DateTime(2026, 12, 4, 9),
  instanceId: instanceId,
  connectionName: 'nas-b',
);

Future<void> _pump(
  WidgetTester tester, {
  required CapabilityGrant grantOfB,
  required List<int> calls,
}) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.truenas]),
        // The lens is `truenas` and may write; the alert's own connection,
        // `truenas-b`, is the one the Dismiss must ask about.
        capabilityOverride({
          'truenas': const CapabilityGrant.readWrite(),
          'truenas-b': grantOfB,
        }),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: DecisionFaultCard(
            decision: _alertFrom('truenas-b'),
            onDismiss: () async => calls.add(1),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'a read-only alert connection refuses Dismiss on the tap and makes no call, '
    'even when the lens may write',
    (tester) async {
      final calls = <int>[];
      await _pump(
        tester,
        grantOfB: const CapabilityGrant.readOnly(),
        calls: calls,
      );

      await tester.tap(find.widgetWithText(OutlinedButton, 'Dismiss'));
      await tester.pumpAndSettle();

      expect(
        find.text(trueNasBlockedMessage('dismiss alerts')),
        findsOneWidget,
      );
      expect(calls, isEmpty);
    },
  );

  testWidgets('a read-write alert connection makes the Dismiss call', (
    tester,
  ) async {
    final calls = <int>[];
    await _pump(
      tester,
      grantOfB: const CapabilityGrant.readWrite(),
      calls: calls,
    );

    await tester.tap(find.widgetWithText(OutlinedButton, 'Dismiss'));
    await tester.pumpAndSettle();

    expect(calls, [1]);
    expect(find.text('Alert dismissed'), findsOneWidget);
  });
}
