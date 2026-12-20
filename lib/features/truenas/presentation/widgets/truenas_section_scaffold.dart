import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/capability_banner.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/page_tabs.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_version_banner.dart';

/// The TrueNAS tab a page is the root of, when the page is one: its [tab], the
/// [view] of that tab it shows (null for a tab with no views), and the
/// [topPadding] of the bands the tab bar floats above it.
///
/// A page under this host draws no app bar and no page title: the band and the
/// tab bar say where you are. A page not under it (a pushed detail) draws its
/// own chrome as before.
class TrueNasTabHost extends InheritedWidget {
  const TrueNasTabHost({
    super.key,
    required this.tab,
    required this.view,
    required this.topPadding,
    required super.child,
  });

  final ServiceTab tab;
  final TrueNasView? view;
  final double topPadding;

  static TrueNasTabHost? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TrueNasTabHost>();

  @override
  bool updateShouldNotify(TrueNasTabHost oldWidget) =>
      tab != oldWidget.tab ||
      view != oldWidget.view ||
      topPadding != oldWidget.topPadding;
}

/// Standard chrome for a pushed TrueNAS section/detail screen: ambient
/// background, a glass app bar with back navigation, and an optional
/// min-version warning banner above the body.
///
/// A page with writes passes [capabilityAreas] (the TrueNAS capability areas
/// its controls write), and the scaffold draws the capability banner under
/// the version banner, above everything else, whenever the key may not write
/// one of them. Structural rather than per page, so no page can forget it or
/// place it second. Null is a page with no writes, and draws no slot.
class TrueNasSectionScaffold extends StatelessWidget {
  final String title;

  /// The line under the title, in words (a dataset's space). Null for none.
  final String? subtitle;
  final List<Widget>? actions;
  final Widget body;
  final Widget? floatingActionButton;
  final bool showVersionBanner;
  final PreferredSizeWidget? appBarBottom;

  /// The capability areas this page writes. See the class doc.
  final Set<String>? capabilityAreas;

  /// The bar's leading control, when the page replaces the back control (a
  /// page that cannot be left right now). Null for the shared back control.
  final Widget? leading;

  const TrueNasSectionScaffold({
    super.key,
    required this.title,
    this.subtitle,
    required this.body,
    this.actions,
    this.floatingActionButton,
    this.showVersionBanner = true,
    this.appBarBottom,
    this.capabilityAreas,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    if (TrueNasTabHost.maybeOf(context) case final host?) {
      return _hosted(context, host);
    }
    // These section screens are pushed *inside* the app shell, so the floating
    // bottom nav bar overlays them. The body's own scroll view is responsible
    // for reserving bottom space (via
    // `FloatingNavBarMetrics.getScrollViewBottomPadding`) so content scrolls
    // *under* the translucent bar, exactly like the TrueNAS hub. Here we only
    // lift the FAB so it can't be hidden behind the bar.
    return AmbientScaffold(
      accent: ServiceKey.truenas.accent,
      appBar: GlassAppBar.inPage(
        pageTitle: title,
        actions: actions,
        leading: leading,
      ),
      floatingActionButton: floatingActionButton == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(
                bottom: FloatingNavBarMetrics.totalHeight,
              ),
              child: floatingActionButton,
            ),
      // The name is the first thing in the scroll, so it scrolls away under the
      // bar, and the bar says it once it has (`PageScrollScope`). The body's
      // lists attach to this view's primary controller and scroll as one page.
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageTitle(
                  title,
                  summary: subtitle == null ? null : Text(subtitle!),
                ),
                // A section's tabs sit under its name, not over it.
                ?appBarBottom,
                if (showVersionBanner) const TrueNasVersionBanner(),
                if (capabilityAreas case final areas?)
                  Consumer(
                    builder: (context, ref, _) => CapabilityBannerSlot(
                      connectionId: capabilityConnectionId(
                        ref,
                        ServiceKey.truenas,
                      ),
                      copy: trueNasCapabilityCopy,
                      resources: areas,
                    ),
                  ),
              ],
            ),
          ),
        ],
        body: body,
      ),
    );
  }

  /// A tab root: the page under the bands the tab bar floats above, with the
  /// tab's views bar when it has more than one view, the page's own
  /// [actions] beside that bar (or at its trailing edge when the tab has no
  /// views bar) and [appBarBottom] under it, and the page's own banners and
  /// body as they are. A hosted caller passes the same slots it would pass
  /// unhosted, so a tab root loses no control the pushed page would draw:
  /// Shares keeps its protocol tabs and Apps keeps its Update all action.
  Widget _hosted(BuildContext context, TrueNasTabHost host) {
    final views = TrueNasView.of(host.tab);
    // The views bar and the banners belong to the rows under them: on a wide
    // window they stand in the same reading well (`ServiceTabWell`).
    final well = ServiceTabWell.insetOf(context);
    final padding = EdgeInsets.only(
      top: host.topPadding + MediaQuery.paddingOf(context).top,
    );
    return AmbientScaffold(
      accent: ServiceKey.truenas.accent,
      floatingActionButton: floatingActionButton == null
          ? null
          : Padding(
              padding: const EdgeInsets.only(
                bottom: FloatingNavBarMetrics.totalHeight,
              ),
              child: floatingActionButton,
            ),
      body: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (views.length > 1 ||
                leading != null ||
                actions?.isNotEmpty == true)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter + well,
                ),
                child: Row(
                  children: [
                    ?leading,
                    if (views.length > 1)
                      Expanded(
                        child: PageTabs<TrueNasView>(
                          values: views,
                          selected: host.view ?? views.first,
                          labelBuilder: (view) => view.label,
                          semanticLabel: '${host.tab.label} views',
                          onSelected: (view) => context.go(view.location),
                        ),
                      )
                    else
                      const Spacer(),
                    if (actions?.isNotEmpty == true) ...[
                      if (views.length > 1) const SizedBox(width: AppSpacing.m),
                      Row(mainAxisSize: MainAxisSize.min, children: actions!),
                    ],
                  ],
                ),
              ),
            if (appBarBottom case final bottom?)
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter + well,
                ),
                child: bottom,
              ),
            if (showVersionBanner)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: well),
                child: const TrueNasVersionBanner(),
              ),
            if (capabilityAreas case final areas?)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: well),
                child: Consumer(
                  builder: (context, ref, _) => CapabilityBannerSlot(
                    connectionId: capabilityConnectionId(
                      ref,
                      ServiceKey.truenas,
                    ),
                    copy: trueNasCapabilityCopy,
                    resources: areas,
                  ),
                ),
              ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
