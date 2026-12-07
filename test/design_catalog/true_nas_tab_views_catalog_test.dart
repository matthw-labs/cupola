@Tags(['catalog'])
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_screen.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

import 'catalog.dart';
import 'truenas_world.dart';

/// A tab root as the router mounts it: the real page under [TrueNasTabHost],
/// which draws the views bar of [tab] with [view] selected above the page.
Widget _tabRoot(ServiceTab tab, TrueNasView view, Widget screen) => Scaffold(
  backgroundColor: Colors.transparent,
  body: TrueNasTabHost(
    tab: tab,
    view: view,
    topPadding: ServiceOverviewPage.hostedTopPadding,
    child: screen,
  ),
);

void main() {
  catalogCard(
    'TrueNasTabViews',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Storage root, view Pools · the views bar with Pools selected, then the '
        'pools',
        (_) => trueNasPhone(
          _tabRoot(
            ServiceTab.storage,
            TrueNasView.pools,
            const TrueNasStorageScreen(),
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Apps root, view VMs · the views bar with VMs selected, then the '
        'virtual machines',
        (_) => trueNasPhone(
          _tabRoot(
            ServiceTab.apps,
            TrueNasView.vms,
            const TrueNasVirtScreen(type: 'VM'),
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Text at 200% · Storage, view Pools: the views bar keeps its three '
        'labels whole at twice the reading size',
        (_) => trueNasPhone(
          _tabRoot(
            ServiceTab.storage,
            TrueNasView.pools,
            const TrueNasStorageScreen(),
          ),
        ),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
      // The rows read in the 720 reading well on a wide window, and stand at
      // the gutter on a tablet's (`ServiceTabWell`), not across the page.
      CatalogScene(
        'Apps root, view VMs on a desktop window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.apps,
          TrueNasView.vms,
          const TrueNasVirtScreen(type: 'VM'),
        ),
        width: 1280,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'vms-desktop-1280',
      ),
      CatalogScene(
        'Apps root, view VMs on a tablet window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.apps,
          TrueNasView.vms,
          const TrueNasVirtScreen(type: 'VM'),
        ),
        width: 1180,
        height: 900,
        id: 'vms-tablet-1180',
      ),
    ],
  );
}
