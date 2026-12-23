import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_storage_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_room.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_task_tile.dart';

/// The storages that can hold backups, one of each: the node named with it is
/// one that has it.
List<PveStorage> pveBackupStorages(PveReading reading, {String? node}) => [
  for (final storage
      in node == null
          ? reading.distinctStorages
          : reading.storages.where((storage) => storage.node == node))
    if (storage.holds('backup')) storage,
];

/// How many backups of a storage are drawn here; the rest are on its page.
const _shown = 5;

/// The Backups tab: the jobs, the guests none of them covers, how the last
/// ones went and where they are.
class PveBackupsScreen extends StatelessWidget {
  const PveBackupsScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context) => PveRoom(
    name: 'Proxmox backups',
    topPadding: topPadding,
    children: (context, ref, reading) {
      final latest = reading.tasks
          .where((task) => task.type == 'vzdump')
          .take(_shown)
          .toList();
      return [
        const PveHeading('Jobs', note: 'What Proxmox backs up on its own.'),
        PveCollectionRows(list: pveBackupJobs, scope: const {}),
        _NotCovered(reading: reading),
        const PveHeading('Latest runs'),
        PveCard(
          children: [
            if (latest.isEmpty) const PveQuiet('No backup ran lately.'),
            for (final task in latest)
              PveTaskLine(
                key: ValueKey(task.upid),
                task: task,
                reading: reading,
              ),
          ],
        ),
        for (final storage in pveBackupStorages(reading))
          _KeptOn(
            key: ValueKey('${storage.node}/${storage.name}'),
            storage: storage,
            ofNode: reading.nodes.length > 1 && !storage.shared,
          ),
      ];
    },
  );
}

/// The backups a storage keeps. One that may keep some and has none takes no
/// room: every node has a `local` that never held any.
class _KeptOn extends ConsumerWidget {
  const _KeptOn({super.key, required this.storage, required this.ofNode});

  final PveStorage storage;
  final bool ofNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = PveVolumeRows(
      node: storage.node,
      storage: storage.name,
      content: 'backup',
      limit: _shown,
      onMore: () => context.push(
        ServiceRoutes.proxmoxStore(storage.name, node: storage.node),
      ),
    );
    if (storage.available) {
      final body = ref.watch(pveReadProvider(rows.query)).value;
      if (body is List && body.isEmpty) return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PveHeading(
          'On ${storage.name}',
          note: ofNode ? 'Of ${storage.node}' : null,
        ),
        if (storage.available)
          rows
        else
          const PveCard(
            children: [
              PveQuiet('The node cannot reach this storage right now.'),
            ],
          ),
      ],
    );
  }
}

/// The guests no job backs up. Nothing while there is none, or while Proxmox
/// has not said.
class _NotCovered extends ConsumerWidget {
  const _NotCovered({required this.reading});

  final PveReading reading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const query = PveQuery('/cluster/backup-info/not-backed-up');
    final rows = mapRows(ref.watch(pveReadProvider(query)).value);
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PveHeading(
          'Without a backup job',
          note:
              'Nothing backs up '
              '${rows.length == 1 ? 'this guest' : 'these guests'} on its own.',
        ),
        PveCard(
          children: [
            for (final row in rows)
              if (intOrNull(row['vmid']) case final vmid?)
                PveLine(
                  title: stringOrNull(row['name']) ?? 'Guest $vmid',
                  detail: reading.guest(vmid)?.ref.label ?? '$vmid',
                  onTap: () => context.push(ServiceRoutes.proxmoxGuest(vmid)),
                ),
          ],
        ),
      ],
    );
  }
}
