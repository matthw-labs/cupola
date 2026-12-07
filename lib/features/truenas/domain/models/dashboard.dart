import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/models/system_info.dart';

/// Aggregated dashboard snapshot (system, pools, alerts, services).
class TrueNasDashboard {
  final TrueNasSystemInfo system;
  final List<TrueNasPool> pools;
  final List<TrueNasAlert> alerts;
  final List<TrueNasServiceItem> services;

  const TrueNasDashboard({
    required this.system,
    required this.pools,
    required this.alerts,
    required this.services,
  });

  /// The alerts that need somebody (`trueNasAlertNeedsSomebody`): the set
  /// Needs you lists, and the Alerts count the Overview and the Stack row show.
  List<TrueNasAlert> get activeAlerts =>
      alerts.where(trueNasAlertNeedsSomebody).toList(growable: false);
}
