import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_storage_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_backups_screen.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// The backups of one guest on every storage its node has for them, and the
/// button that makes one.
class PveGuestBackupsPage extends ConsumerWidget {
  const PveGuestBackupsPage({super.key, required this.guest});

  final PveGuest guest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(pveReadingProvider).value;
    final storages = reading == null
        ? const <PveStorage>[]
        : pveBackupStorages(reading, node: guest.ref.node);
    return PvePushedPage(
      title: 'Backups',
      summary: Text(guest.name),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PveActionButton(
            label: pveBackUpNow.label,
            hold: watchPveGuestHold(ref, guest, pveBackUpNow),
            onPressed: () =>
                runPveGuestCommand(context, ref, guest, pveBackUpNow),
          ),
        ),
        if (reading != null && storages.isEmpty)
          PveQuiet('No storage of ${guest.ref.node} is set to hold backups.'),
        for (final storage in storages) ...[
          PveHeading('On ${storage.name}'),
          if (storage.available)
            PveVolumeRows(
              node: storage.node,
              storage: storage.name,
              content: 'backup',
              vmid: guest.vmid,
              none: 'None of ${guest.name} here.',
            )
          else
            const PveCard(
              children: [
                PveQuiet('The node cannot reach this storage right now.'),
              ],
            ),
        ],
      ],
    );
  }
}
