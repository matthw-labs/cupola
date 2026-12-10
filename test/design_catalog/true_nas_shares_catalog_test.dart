@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/truenas/domain/truenas_view.dart';
import 'package:cupola/features/truenas/presentation/shares/truenas_shares_screen.dart';

import 'catalog.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasShares',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Shares · SMB on a phone: the SMB service running, the share rows, '
        "and the New FAB lifted over the shell's floating bar",
        (_) => trueNasPhone(trueNasShell(const TrueNasSharesScreen())),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Shares hosted on the Storage tab · the views bar with Shares '
        'selected, then the SMB, NFS and iSCSI protocol tabs under it',
        (_) => trueNasPhone(
          trueNasWindowTab(
            ServiceTab.storage,
            TrueNasView.shares,
            const TrueNasSharesScreen(),
          ),
        ),
        width: 390,
        height: 844,
        id: 'shares-hosted-phone',
      ),
      CatalogScene(
        'Text at 200% · Shares · SMB: the page at twice the reading size; '
        "the bar's own labels clamp at 1.3× and the FAB keeps its clearance",
        (_) => trueNasPhone(trueNasShell(const TrueNasSharesScreen())),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
      // The rows read in the 720 reading well on a wide window, and stand at
      // the gutter on a tablet's (`ServiceTabWell`), not across the page.
      CatalogScene(
        'Shares · SMB on a desktop window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.storage,
          TrueNasView.shares,
          const TrueNasSharesScreen(),
        ),
        width: 1280,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'shares-desktop-1280',
      ),
      CatalogScene(
        'Shares · SMB on a tablet window: the rows read in the 720 well',
        (_) => trueNasWindowTab(
          ServiceTab.storage,
          TrueNasView.shares,
          const TrueNasSharesScreen(),
        ),
        width: 1180,
        height: 900,
        id: 'shares-tablet-1180',
      ),
    ],
  );
}
