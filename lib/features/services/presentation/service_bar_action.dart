import 'package:flutter/widgets.dart';

import 'package:cupola/features/containers/presentation/container_host_lens_button.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_actions_bar.dart';
import 'package:cupola/features/dockge/presentation/dockge_agent_lens_button.dart';
import 'package:cupola/features/nzbget/presentation/widgets/add_nzb_button.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_guests_screen.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/qbittorrent_actions_bar.dart';
import 'package:cupola/features/sabnzbd/presentation/widgets/add_nzb_button.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/presentation/widgets/transmission_actions_bar.dart';

/// The action a service's header carries of its own, or null for the default.
///
/// One answer for both places that draw a service header: the phone's band
/// and the desktop window's tab row, so the two cannot drift apart on which
/// service has which instrument.
///
/// **Add is a band action on every download client**: each client's Add is on
/// every tab of its bar rather than in its Queue header, so a person who learns
/// one client's Add has learned the others'. SABnzbd's and NZBGet's moved out of
/// the Queue section header so an NZB can be added from any of their tabs, and
/// the torrent clients' (Matt's decision) are here for the same reason. Each
/// button draws nothing on a connection that was never set up, since the band
/// outlives the page gate.
Widget? serviceBarAction(ServiceKey service) => switch (service) {
  ServiceKey.qbittorrent => const QbittorrentActionsBar(),
  ServiceKey.transmission => const TransmissionActionsBar(),
  ServiceKey.deluge => const DelugeActionsBar(),
  ServiceKey.sabnzbd => const SabnzbdAddButton(),
  ServiceKey.nzbget => const NzbgetAddButton(),
  ServiceKey.dockge => const DockgeAgentLensButton(),
  ServiceKey.portainer ||
  ServiceKey.dockhand ||
  ServiceKey.komodo ||
  ServiceKey.arcane => ContainerHostLensButton(service: service),
  ServiceKey.proxmox => const PveAddButton(),
  _ => null,
};
