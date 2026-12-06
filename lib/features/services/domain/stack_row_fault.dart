/// The clause a Stack row carries when Needs you holds a fault on its service.
///
/// A row says how its service stands, and a fault Needs you holds on it is a
/// reason the row has to say so too: `18 need a manual import` beside a Sonarr
/// that answers is the whole of what the person needs to see from the row. The
/// clause is drawn in the warning tone, in place of the row's secondary figure.
library;

import 'package:cupola/core/utils/count_format.dart';
import 'package:cupola/features/activity/domain/global_activity_status.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// What the faults Needs you holds on [service] come to, or null when none do.
///
/// Takes the decisions [faultedServices] counts, and so the same faults: a
/// pending request and a reported problem are not faults here either. For each
/// decision a folded fault contributes its members on [service] (each service
/// keeps its own sum), and an unfolded one contributes itself when it is of
/// [service].
///
/// The count is the sum of each fault's [DashboardDecision.count], a count below
/// one counting as one. Every fault of one kind reads as that kind: all manual
/// imports, all stuck downloads. Anything else, or a mix, reads as a plain
/// `needs you`.
String? stackRowFaultClause(
  Iterable<DashboardDecision> decisions,
  ServiceKey service,
) {
  final faults = <DashboardDecision>[];
  for (final decision in decisions) {
    if (!decision.isFault || decision.kind == DecisionKind.reportedProblems) {
      continue;
    }
    if (decision.members.isNotEmpty) {
      faults.addAll(decision.members.where((m) => m.service == service));
    } else if (decision.service == service) {
      faults.add(decision);
    }
  }
  if (faults.isEmpty) return null;

  var count = 0;
  for (final fault in faults) {
    count += fault.count < 1 ? 1 : fault.count;
  }

  bool allOf(DecisionKind kind) => faults.every((f) => f.kind == kind);
  if (allOf(DecisionKind.importBlocked)) return needsManualImportClause(count);
  if (allOf(DecisionKind.stalledDownload)) {
    return '${formatCount(count)}\u00A0stuck';
  }
  return '${formatCount(count)}\u00A0${count == 1 ? 'needs you' : 'need you'}';
}
