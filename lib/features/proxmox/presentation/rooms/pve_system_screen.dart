import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_administration.dart';
import 'package:cupola/features/proxmox/presentation/pve_allowance_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_room.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// The System tab: how far Cupola goes here, the nodes, and the whole
/// administration of the datacenter.
class PveSystemScreen extends StatelessWidget {
  const PveSystemScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context) => PveRoom(
    name: 'Proxmox',
    topPadding: topPadding,
    children: (context, ref, reading) => [
      const PveHeading('Cupola'),
      const PveCard(children: [PveAllowanceLine()]),
      const PveHeading('Nodes'),
      PveCard(
        children: [
          for (final node in reading.nodes)
            PveLine(
              title: node.name,
              detail: pveNodeDetail(node, reading),
              icon: Symbols.dns_rounded,
              tone: node.tone,
              state: pveNodeStateWord(node),
              onTap: () => context.push(ServiceRoutes.proxmoxNode(node.name)),
            ),
        ],
      ),
      const PveHeading('Datacenter'),
      PveAreaLines(
        areas: pveDatacenter,
        name: reading.clusterName ?? 'Datacenter',
      ),
    ],
  );
}

/// How far Cupola goes on this Proxmox, and the page where that is chosen.
class PveAllowanceLine extends ConsumerWidget {
  const PveAllowanceLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final access = ref.watch(pveAccessProvider);
    return PveLine(
      title: 'What Cupola may do',
      detail: switch (access.control) {
        PveControl.look => 'It reads, and changes nothing',
        PveControl.operate => 'It starts, stops, snapshots and backs up',
        PveControl.full => 'Everything its token allows',
      },
      state: pveControlTitle(access.control),
      icon: Symbols.shield_rounded,
      onTap: () => pushPvePage<void>(context, (_) => const PveAllowancePage()),
    );
  }
}
