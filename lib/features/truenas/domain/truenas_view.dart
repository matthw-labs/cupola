import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/services/domain/service_tab.dart';

/// A view inside one of TrueNAS's tabs: the Apps tab holds three (Apps,
/// Containers, VMs), the Storage tab four (Pools, Datasets, Shares, Disks).
///
/// A view is a query value of its tab's root (`?view=containers`), so the
/// bar's views and the deep links to them are one address each and the tab's
/// first view is the tab root alone.
enum TrueNasView {
  apps(ServiceTab.apps, 'Apps'),
  containers(ServiceTab.apps, 'Containers'),
  vms(ServiceTab.apps, 'VMs'),
  pools(ServiceTab.storage, 'Pools'),
  datasets(ServiceTab.storage, 'Datasets'),
  shares(ServiceTab.storage, 'Shares'),
  disks(ServiceTab.storage, 'Disks');

  const TrueNasView(this.tab, this.label);

  /// The tab this view is a view of.
  final ServiceTab tab;

  /// The word the tab's views bar prints.
  final String label;

  /// The views of [tab], in the order its bar shows them. Empty for a tab with
  /// no views of its own.
  static List<TrueNasView> of(ServiceTab tab) => [
    for (final view in values)
      if (view.tab == tab) view,
  ];

  /// The view a `view=` query names, or the tab's first view when the query is
  /// absent or unknown. Null for a tab with no views.
  static TrueNasView? fromQuery(ServiceTab tab, String? value) {
    final views = of(tab);
    if (views.isEmpty) return null;
    for (final view in views) {
      if (view.name == value) return view;
    }
    return views.first;
  }

  /// The address of this view: its tab's root, and `?view=<name>` except for
  /// the tab's first view.
  String get location {
    final root = switch (tab) {
      ServiceTab.apps => ServiceRoutes.truenasApps,
      ServiceTab.storage => ServiceRoutes.truenasStorage,
      _ => throw StateError('$name is not a view of ${tab.name}'),
    };
    if (of(tab).first == this) return root;
    return '$root?view=$name';
  }
}
