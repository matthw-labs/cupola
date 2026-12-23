import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/containers/presentation/widgets/container_glyphs.dart';
import 'package:cupola/features/containers/presentation/widgets/container_record_tile.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';

/// The picture of a guest: what it is, since its colour says how it stands.
IconData pveGuestGlyph(PveGuest guest) => guest.isTemplate
    ? Symbols.file_copy_rounded
    : guest.kind == PveGuestKind.vm
    ? Symbols.desktop_windows_rounded
    : Symbols.deployed_code_rounded;

/// A guest in a list. Its button is the command most asked for: start what is
/// down, shut down what is up. It is there only when Cupola may use it, and
/// the rest are on the guest's page.
class PveGuestTile extends ConsumerWidget {
  const PveGuestTile({
    super.key,
    required this.guest,
    required this.severalNodes,
  });

  final PveGuest guest;
  final bool severalNodes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The first of the list is the one that goes with the state: Start,
    // Resume, Shut down.
    final command = pvePowerFor(guest, guest.state).firstOrNull;
    final offered =
        command != null && watchPveGuestHold(ref, guest, command) == null;
    final starts = !guest.state.isUp;
    return ContainerRecordTile(
      icon: pveGuestGlyph(guest),
      tone: pveGuestTone(guest),
      title: guest.name,
      detail:
          '${pveGuestStateWord(guest)}\u00A0· '
          '${pveGuestDetail(guest, severalNodes: severalNodes)}',
      underway: watchPveGuestCommand(ref, guest.vmid),
      hint: 'opens ${guest.name}',
      onTap: () => context.push(ServiceRoutes.proxmoxGuest(guest.vmid)),
      command: !offered
          ? null
          : ContainerRowCommand(
              icon: rowCommandGlyph(starts: starts),
              tooltip: '${command.label} ${guest.name}',
              starts: starts,
              onPressed: () => runPveGuestCommand(context, ref, guest, command),
            ),
    );
  }
}
