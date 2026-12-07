import 'package:flutter/widgets.dart';

/// How far a service tab's list stands from the page's edges: nothing on a
/// phone, the reading well's margin on a wider page (`AppBreakpoints.wellInset`).
///
/// Provided by `ServiceTabScaffold` for a tab whose [ServiceTab.readsInWell].
/// The tab's background stays full width; only its rows move in, so every list
/// tab adds [insetOf] to the horizontal padding of its own scroll view and of
/// anything pinned above the rows that belongs to it.
class ServiceTabWell extends InheritedWidget {
  const ServiceTabWell({super.key, required this.inset, required super.child});

  final double inset;

  /// The inset in force above [context], or 0 where no tab provides one.
  static double insetOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServiceTabWell>()?.inset ?? 0;

  @override
  bool updateShouldNotify(ServiceTabWell oldWidget) => oldWidget.inset != inset;
}
