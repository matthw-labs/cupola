import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_cluster_pages.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_disk_pages.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_node_system_pages.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_root_only_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_software_pages.dart';
import 'package:cupola/features/proxmox/presentation/pve_allowance_page.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// The page of the administration that is not a list, a form or a report. The
/// ones about a node find it in [scope].
Widget pvePageOf(PvePage page, {PveScope scope = const {}, String? summary}) {
  final node = scope['node'] ?? '';
  return switch (page) {
    PvePage.allowance => const PveAllowancePage(),
    PvePage.cluster => const PveClusterPage(),
    PvePage.highAvailability => const PveHighAvailabilityPage(),
    PvePage.network => PveNetworkPage(node: node),
    PvePage.updates => PveUpdatesPage(node: node),
    PvePage.repositories => PveRepositoriesPage(node: node),
    PvePage.disks => PveDisksPage(node: node),
    PvePage.templates => PveTemplatesPage(node: node),
    PvePage.certificates => PveCertificatesPage(node: node),
    PvePage.subscription => PveSubscriptionPage(node: node),
    PvePage.rootOnly => PveRootOnlyPage.node(node: node),
    PvePage.clusterRootOnly => const PveRootOnlyPage.cluster(),
  };
}
