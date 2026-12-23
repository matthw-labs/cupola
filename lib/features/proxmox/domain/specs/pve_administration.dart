/// Proxmox's whole administration, laid out as the System tab and a node's page
/// draw it. What is not named here, or on a guest's or a storage's page, is not
/// in the app: the contract test walks this list.
library;

import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_access_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_ceph_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_cluster_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_firewall_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_node_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_reports.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_sdn_specs.dart';

/// The datacenter: what is one for the whole cluster.
final pveDatacenter = <PveArea>[
  PveArea('Cluster and options', [
    const PvePageEntry(PvePage.cluster),
    pveClusterOptions,
    pveClusterLog,
    pveMetricServers,
  ], about: 'Its nodes, its defaults, its log and where its figures go'),
  PveArea('Permissions', [
    pveUsers,
    pveGroups,
    pvePoolsList,
    pveRoles,
    pvePermissionRows,
    pveRealms,
    pveRealmSyncJobs,
    pveTwoFactorOverview,
  ], about: 'Users, API tokens, groups, roles, pools and realms'),
  PveArea('High availability', [
    const PvePageEntry(PvePage.highAvailability),
    pveHaResources,
    pveHaRules,
    pveHaGroups,
  ], about: 'Guests that start on another node when theirs stops'),
  PveArea(
    'Firewall',
    pveFirewallEntries(pveClusterFirewall),
    about: 'The rules every node and guest shares',
  ),
  const PveArea(
    'Many guests at once',
    pveBulkCommands,
    about: 'Start, shut down, suspend or migrate them together',
    from: 9,
  ),
  PveArea('Replication and devices', [
    pveReplicationJobs,
    pvePciMappings,
    pveUsbMappings,
    pveDirMappings,
    pveCustomCpuModels,
  ], about: 'Copies between nodes, and names for PCI, USB and folders'),
  PveArea('Notifications', [
    pveNotificationTargets,
    pveNotificationMatchers,
  ], about: 'Who is told what, by mail, Gotify or a webhook'),
  PveArea('ACME', [
    pveAcmeAccounts,
    pveAcmePlugins,
  ], about: 'Certificates from an authority everybody trusts'),
  PveArea('Software-defined network', [
    pveSdnVnets,
    pveSdnZones,
    pveSdnControllers,
    pveSdnFabrics,
    pveSdnPrefixLists,
    pveSdnRouteMaps,
    pveSdnIpamList,
    pveSdnDnsList,
    ...pveSdnCommands,
  ], about: 'Virtual networks, zones and how they are routed'),
  PveArea('Ceph', [
    pveCephStatus,
    pveCephFlags,
    pveCephMutes,
    pveCephMute,
    pveCephRestartAll,
  ], about: 'Its health, its warnings and its flags'),
  PveArea(
    'SAN',
    [pveSanStatus, pveMultipathEntries, pveMultipathOverrides],
    about: 'Disks over iSCSI, NVMe and other storage networks',
    from: 9,
  ),
];

/// One node: what the machine is and how it is set up.
final pveNodeAreas = <PveArea>[
  PveArea('System', [
    const PvePageEntry(PvePage.network),
    pveNodeDns,
    pveNodeTime,
    pveNodeHosts,
    pveNodeOptions,
    pveServices,
    const PvePageEntry(PvePage.certificates),
    const PvePageEntry(PvePage.subscription),
  ], about: 'Network, DNS, time, services, certificates and subscription'),
  PveArea('Software', [
    const PvePageEntry(PvePage.updates),
    const PvePageEntry(PvePage.repositories),
    pveVersions,
    pveUpdateHistory,
  ], about: 'Updates, repositories and versions'),
  PveArea('Disks', [
    const PvePageEntry(PvePage.disks),
    pveLvmGroups,
    pveThinPools,
    pveZfsPools,
    pveDirectories,
  ], about: 'Their health, and LVM, ZFS and directories on them'),
  PveArea('Firewall', [
    ...pveFirewallEntries(pveNodeFirewall),
    pveFirewallLog,
  ], about: 'The rules of the node itself, and its log'),
  PveArea('Guests', [
    const PvePageEntry(PvePage.templates),
    pveReplicationStatus,
    pveNodeTraffic,
    ...pveNodeBulk,
  ], about: 'Templates, replication, and commands for all of them'),
  PveArea('Hardware', [
    pvePciDevices,
    pveUsbDevices,
    pveIscsiTargets,
    pveNvmeControllers,
    pveSanDisks,
  ], about: 'PCI and USB devices, iSCSI and NVMe'),
  PveArea('Virtual networks', [
    pveNodeZones,
    pveSdnDryRun,
  ], about: 'What of them reaches this node'),
  PveArea('Ceph', [
    pveCephSetUp,
    pveCephOsds,
    pveCephPools,
    pveCephMonitors,
    pveCephManagers,
    pveCephMetadata,
    pveCephFileSystems,
    pveCephRules,
    pveCephConfiguration,
    pveCephSettings,
    pveCephCrush,
    pveCephLog,
  ], about: 'OSDs, pools, monitors and file systems'),
  PveArea('Logs and shell', [
    pveSystemLog,
    pveAccessLog,
    pveNodeReport,
    const PvePageEntry(PvePage.rootOnly),
  ], about: 'The system log, a report, and what only root can do'),
];

/// The firewall of a level, option by option.
List<PveEntry> pveFirewallEntries(PveFirewall firewall) => [
  firewall.rules,
  firewall.options,
  ?firewall.groups,
  ?firewall.aliases,
  ?firewall.ipSets,
];

const pveFirewallAreaTitle = 'Firewall';
const pveAgentAreaTitle = 'Inside the VM';
const pveCloudInitAreaTitle = 'Cloud-init drive';

/// What a guest's page reaches beside its hardware, its snapshots and its
/// backups.
List<PveArea> pveGuestAreas(PveGuestKind kind) => [
  PveArea(pveFirewallAreaTitle, [
    ...pveFirewallEntries(pveGuestFirewall),
    pveGuestFirewallLog,
  ]),
  if (kind == PveGuestKind.vm) ...[
    PveArea(pveAgentAreaTitle, [
      ...pveAgentReports,
      ...pveAgentCommands,
      pveAgentWriteFile,
    ], about: 'Asked of the QEMU guest agent, which has to be installed.'),
    PveArea(pveCloudInitAreaTitle, [
      ...pveCloudInitDumps,
      pveCloudInitRegenerate,
    ]),
  ],
];
