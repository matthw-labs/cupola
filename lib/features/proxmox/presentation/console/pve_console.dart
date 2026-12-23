import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_screen_page.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_terminal_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// What holds back the shell of a node.
PveHold? pveShellHold(PveAccess access, String node) => pveHoldFor(
  access,
  verb: 'POST',
  path: '/nodes/{node}/termproxy',
  need: const PveNeed(['/nodes/{node}'], ['Sys.Console']),
  scope: {'node': node},
);

/// What holds back the console of a guest.
PveHold? pveConsoleHold(PveAccess access, PveGuestRef guest) => pveHoldFor(
  access,
  verb: 'POST',
  path: '${guest.path}/termproxy',
  need: PveNeed([guest.aclPath], const ['VM.Console']),
);

/// Opens the shell of [node], or the program Proxmox runs in its place.
Future<void> openPveShell(
  BuildContext context,
  WidgetRef ref,
  String node, {
  String? command,
}) => ref.throughPveGate(
  context,
  pveShellHold(ref.read(pveAccessProvider), node),
  () => pushPvePage<void>(
    context,
    (_) => PveTerminalPage(
      title: command == 'upgrade' ? 'Upgrade' : 'Shell',
      subject: node,
      path: '/nodes/$node',
      command: command,
      // Proxmox opens the shell itself for root alone. Anybody else signs in
      // to the node, with a user of its own system.
      hint: ref.read(pveTokenIdProvider).startsWith('root@pam!')
          ? null
          : 'The node asks who you are: sign in with a user of its own system, '
                'such as root. What you type goes to it and nowhere else.',
    ),
  ),
);

/// Opens the console of a guest: the shell of a container, the screen of a VM.
Future<void> openPveConsole(
  BuildContext context,
  WidgetRef ref,
  PveGuestRef guest,
  String name, {
  bool text = false,
}) => ref.throughPveGate(
  context,
  pveConsoleHold(ref.read(pveAccessProvider), guest),
  () => pushPvePage<void>(
    context,
    (_) => text || guest.kind == PveGuestKind.container
        ? PveTerminalPage(
            title: guest.kind == PveGuestKind.vm ? 'Text console' : 'Console',
            subject: name,
            path: guest.path,
            // A console says nothing until something is written to it.
            hint: 'If nothing shows, press Enter.',
          )
        : PveScreenPage(guest: guest, name: name),
  ),
);

class PveShellButton extends ConsumerWidget {
  const PveShellButton({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PveActionButton(
    label: 'Open shell of $node',
    hold: pveShellHold(ref.watch(pveAccessProvider), node),
    onPressed: () => openPveShell(context, ref, node),
  );
}

/// The line that installs the updates of a node, in the upgrade shell.
class PveUpgradeLine extends ConsumerWidget {
  const PveUpgradeLine({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PveLine(
    title: 'Install updates',
    detail: 'In the upgrade shell, which asks before it changes anything',
    held: pveShellHold(ref.watch(pveAccessProvider), node) != null,
    onTap: () => openPveShell(context, ref, node, command: 'upgrade'),
  );
}
