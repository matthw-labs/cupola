import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/services/domain/service_tab.dart';

/// A view inside Unraid's Storage tab: the array and its slots, or the user
/// shares.
///
/// A view is a query value of its tab's root (`?view=shares`), so the views bar
/// and the deep links to them are one address each and the tab's first view is
/// the tab root alone. The same shape TrueNAS's Storage uses for Pools,
/// Datasets, Shares and Disks.
enum UnraidView {
  array(ServiceTab.storage, 'Array'),
  shares(ServiceTab.storage, 'Shares');

  const UnraidView(this.tab, this.label);

  /// The tab this view is a view of.
  final ServiceTab tab;

  /// The word the tab's views bar prints.
  final String label;

  /// The views of [tab], in the order its bar shows them. Empty for a tab with
  /// no views of its own.
  static List<UnraidView> of(ServiceTab tab) => [
    for (final view in values)
      if (view.tab == tab) view,
  ];

  /// The view a `view=` query names, or the tab's first view when the query is
  /// absent or unknown. Null for a tab with no views.
  static UnraidView? fromQuery(ServiceTab tab, String? value) {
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
      ServiceTab.storage => ServiceRoutes.unraidStorage,
      _ => throw StateError('$name is not a view of ${tab.name}'),
    };
    if (of(tab).first == this) return root;
    return '$root?view=$name';
  }
}
