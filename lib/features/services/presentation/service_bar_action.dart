import 'package:flutter/widgets.dart';

import 'package:cupola/features/dockge/presentation/dockge_agent_lens_button.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/qbittorrent_actions_bar.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/transmission/presentation/widgets/transmission_actions_bar.dart';

/// The action a service's header carries of its own, or null for the default.
///
/// One answer for both places that draw a service header: the phone's band
/// and the desktop window's tab row, so the two cannot drift apart on which
/// service has which instrument.
///
/// Both torrent clients answer Add here rather than in their Queue header
/// (Matt's decision): the tool is the connection's, so it is on every tab, and
/// a person who learns one client's Add has learned the other's.
Widget? serviceBarAction(ServiceKey service) => switch (service) {
  ServiceKey.qbittorrent => const QbittorrentActionsBar(),
  ServiceKey.transmission => const TransmissionActionsBar(),
  ServiceKey.dockge => const DockgeAgentLensButton(),
  _ => null,
};
