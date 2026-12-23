import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// The names a guest gives to the paths of its pages.
PveScope pveGuestScope(PveGuestRef guest) => {
  'node': guest.node,
  'kind': guest.kind.wire,
  'vmid': '${guest.vmid}',
};

/// What a guest's commands look at to say whether they are for it.
PveRow pveGuestRow(PveGuestState state) => {'state': state.name};

/// What a guest is called among the commands under way. By its number alone:
/// a migration changes its node halfway.
String pveGuestKey(int vmid) => 'guest/$vmid';

/// Runs [command] on [guest], whose row says so meanwhile.
Future<bool> runPveGuestCommand(
  BuildContext context,
  WidgetRef ref,
  PveGuest guest,
  PveCommand command, {
  PveGuestState? state,
}) => runPveCommand(
  context,
  ref,
  command,
  scope: pveGuestScope(guest.ref),
  name: guest.name,
  row: pveGuestRow(state ?? guest.state),
  key: pveGuestKey(guest.vmid),
);

/// The word of the command under way on a guest, or null.
String? watchPveGuestCommand(WidgetRef ref, int vmid) {
  final key = pveCommandKey(
    ref.watch(pveConnectionIdProvider),
    pveGuestKey(vmid),
  );
  return ref.watch(pveCommandsProvider.select((commands) => commands[key]));
}

/// The power commands that make sense for a guest as it stands. None for a
/// template, which never runs.
List<PveCommand> pvePowerFor(PveGuest guest, PveGuestState state) =>
    guest.isTemplate
    ? const []
    : [
        for (final command in pvePowerCommands(guest.kind))
          if (command.isFor(pveGuestRow(state))) command,
      ];

/// What holds back [command] on [guest].
PveHold? watchPveGuestHold(WidgetRef ref, PveGuest guest, PveCommand command) =>
    pveHoldForCommand(
      ref.watch(pveAccessProvider),
      command,
      pveGuestScope(guest.ref),
    );
