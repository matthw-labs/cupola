import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/services/domain/stack_row_fault.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

DashboardDecision _fault({
  required DecisionKind kind,
  required ServiceKey service,
  int count = 1,
  List<DashboardDecision> members = const [],
}) => DashboardDecision(
  kind: kind,
  id: '${kind.name}-${service.name}-$count',
  service: service,
  title: kind.name,
  detail: '',
  occurredAt: null,
  count: count,
  members: members,
);

void main() {
  group('stackRowFaultClause', () {
    test('no fault on the service means no clause', () {
      expect(stackRowFaultClause(const [], ServiceKey.sonarr), isNull);
      expect(
        stackRowFaultClause([
          _fault(kind: DecisionKind.importBlocked, service: ServiceKey.radarr),
        ], ServiceKey.sonarr),
        isNull,
      );
    });

    test('one group of manual imports reads as the import clause', () {
      final clause = stackRowFaultClause([
        _fault(
          kind: DecisionKind.importBlocked,
          service: ServiceKey.sonarr,
          count: 18,
        ),
      ], ServiceKey.sonarr);

      expect(clause, '18\u00A0need a manual import');
    });

    test('a folded fault gives each service its own sum', () {
      final folded = _fault(
        kind: DecisionKind.importBlocked,
        service: ServiceKey.sonarr,
        members: [
          _fault(
            kind: DecisionKind.importBlocked,
            service: ServiceKey.sonarr,
            count: 2,
          ),
          _fault(
            kind: DecisionKind.importBlocked,
            service: ServiceKey.radarr,
            count: 3,
          ),
        ],
      );

      expect(
        stackRowFaultClause([folded], ServiceKey.sonarr),
        '2\u00A0need a manual import',
      );
      expect(
        stackRowFaultClause([folded], ServiceKey.radarr),
        '3\u00A0need a manual import',
      );
      expect(stackRowFaultClause([folded], ServiceKey.lidarr), isNull);
    });

    test('stalled downloads read as stuck', () {
      expect(
        stackRowFaultClause([
          _fault(
            kind: DecisionKind.stalledDownload,
            service: ServiceKey.qbittorrent,
          ),
        ], ServiceKey.qbittorrent),
        '1\u00A0stuck',
      );
      expect(
        stackRowFaultClause([
          _fault(
            kind: DecisionKind.stalledDownload,
            service: ServiceKey.qbittorrent,
            count: 3,
          ),
        ], ServiceKey.qbittorrent),
        '3\u00A0stuck',
      );
    });

    test('a mix of kinds reads as needs you', () {
      expect(
        stackRowFaultClause([
          _fault(kind: DecisionKind.importBlocked, service: ServiceKey.sonarr),
          _fault(
            kind: DecisionKind.stalledDownload,
            service: ServiceKey.sonarr,
          ),
        ], ServiceKey.sonarr),
        '2\u00A0need you',
      );
      expect(
        stackRowFaultClause([
          _fault(
            kind: DecisionKind.failingIndexer,
            service: ServiceKey.prowlarr,
          ),
        ], ServiceKey.prowlarr),
        '1\u00A0needs you',
      );
    });

    test('a pending request and a reported problem are not faults', () {
      expect(
        stackRowFaultClause([
          _fault(kind: DecisionKind.pendingRequest, service: ServiceKey.seerr),
          _fault(
            kind: DecisionKind.reportedProblems,
            service: ServiceKey.seerr,
          ),
        ], ServiceKey.seerr),
        isNull,
      );
    });

    test('a count of 0 counts as 1', () {
      expect(
        stackRowFaultClause([
          _fault(
            kind: DecisionKind.importBlocked,
            service: ServiceKey.sonarr,
            count: 0,
          ),
          _fault(
            kind: DecisionKind.importBlocked,
            service: ServiceKey.sonarr,
            count: 0,
          ),
        ], ServiceKey.sonarr),
        '2\u00A0need a manual import',
      );
    });
  });
}
