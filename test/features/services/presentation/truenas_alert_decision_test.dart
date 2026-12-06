import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/services/presentation/services_decisions.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/truenas/domain/models/alert.dart';

void main() {
  const warning = TrueNasAlert(
    id: 'w1',
    level: 'WARNING',
    message: 'Disk hot. More detail.',
    dismissed: false,
  );

  group('trueNasAlertDecision', () {
    test('is null for an alert that is dismissed', () {
      expect(
        trueNasAlertDecision(
          const TrueNasAlert(
            id: 'x',
            level: 'WARNING',
            message: 'Gone.',
            dismissed: true,
          ),
          instanceId: 'nas',
          connectionName: 'Home',
          route: null,
        ),
        isNull,
      );
    });

    test('is null for an alert that needs nobody (INFO or NOTICE)', () {
      for (final level in ['INFO', 'NOTICE']) {
        expect(
          trueNasAlertDecision(
            TrueNasAlert(
              id: 'n',
              level: level,
              message: 'News.',
              dismissed: false,
            ),
            instanceId: 'nas',
            connectionName: 'Home',
            route: null,
          ),
          isNull,
          reason: level,
        );
      }
    });

    test('builds the decision Home has always built, with the route given', () {
      final decision = trueNasAlertDecision(
        warning,
        instanceId: 'nas',
        connectionName: 'Home',
        route: ServiceRoutes.truenasOverview,
      );
      expect(decision, isA<DashboardDecision>());
      expect(decision!.kind, DecisionKind.storageAlert);
      expect(decision.id, 'truenas-nas-w1');
      expect(decision.title, 'Disk hot');
      expect(decision.reason, 'Disk hot. More detail.');
      expect(decision.route, ServiceRoutes.truenasOverview);
      expect(decision.instanceId, 'nas');
      expect(decision.actionInstanceId, 'nas');
    });

    test('a route of null is a decision shown where it lives', () {
      final decision = trueNasAlertDecision(
        warning,
        instanceId: 'nas',
        connectionName: 'Home',
        route: null,
      );
      expect(decision, isNotNull);
      expect(decision!.route, isNull);
    });
  });
}
