import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// The snapshots of a guest, newest first, and the button that takes one.
class PveSnapshotsPage extends ConsumerWidget {
  const PveSnapshotsPage({super.key, required this.guest});

  final PveGuest guest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final running =
        ref.watch(pveReadingProvider).value?.guest(guest.vmid)?.state.isUp ??
        guest.state.isUp;
    final take = pveSnapshotCommand(guest.kind, running: running);
    final underway = watchPveGuestCommand(ref, guest.vmid) != null;
    return PvePushedPage(
      title: 'Snapshots',
      summary: Text(guest.name),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PveActionButton(
            label: take.label,
            waiting: underway,
            hold: watchPveGuestHold(ref, guest, take),
            onPressed: () => runPveGuestCommand(context, ref, guest, take),
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        PveRead(
          query: PveQuery('${guest.ref.path}/snapshot'),
          consequence: 'the snapshots are not shown',
          builder: (context, body) {
            final snapshots = [
              for (final row in mapRows(body)) ?PveSnapshot.fromJson(row),
            ];
            // What the present was made from: the entry called `current`.
            final from = snapshots
                .where((snapshot) => snapshot.isNow)
                .firstOrNull
                ?.parent;
            final taken =
                snapshots.where((snapshot) => !snapshot.isNow).toList()..sort(
                  (a, b) => (b.takenAt ?? DateTime(0)).compareTo(
                    a.takenAt ?? DateTime(0),
                  ),
                );
            return [
              PveCard(
                children: [
                  if (taken.isEmpty)
                    const PveQuiet(
                      'None yet. A snapshot is a point to go back to, on the '
                      'same storage as the disks. It is not a backup.',
                    ),
                  for (final snapshot in taken)
                    PveLine(
                      key: ValueKey(snapshot.name),
                      title: snapshot.name,
                      detail: [
                        if (snapshot.takenAt case final at?)
                          formatRelativeDateTime(at),
                        if (snapshot.withMemory) 'with its memory',
                        ?snapshot.description?.split('\n').first,
                      ].join(dotSeparator),
                      state: snapshot.name == from ? 'Now follows it' : null,
                      onTap: () => pushPvePage<void>(
                        context,
                        (_) => _SnapshotPage(guest: guest, snapshot: snapshot),
                      ),
                    ),
                ],
              ),
            ];
          },
        ),
      ],
    );
  }
}

class _SnapshotPage extends ConsumerWidget {
  const _SnapshotPage({required this.guest, required this.snapshot});

  final PveGuest guest;
  final PveSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = {...pveGuestScope(guest.ref), 'snapname': snapshot.name};
    return PvePushedPage(
      title: snapshot.name,
      summary: Text('Snapshot of ${guest.name}'),
      children: (context) => [
        PveCard(
          children: [
            PveFact(
              'Taken',
              snapshot.takenAt == null
                  ? null
                  : formatDateTimeStamp(snapshot.takenAt),
            ),
            if (guest.kind == PveGuestKind.vm)
              PveFact('With its memory', snapshot.withMemory ? 'Yes' : 'No'),
            if (snapshot.parent case final parent?) PveFact('After', parent),
          ],
        ),
        const SizedBox(height: AppSpacing.l),
        Wrap(
          spacing: AppSpacing.m,
          runSpacing: AppSpacing.m,
          children: [
            for (final command in [
              pveRollbackCommand,
              pveDeleteSnapshotCommand,
            ])
              PveActionButton(
                label: command.label,
                hold: pveHoldForCommand(
                  ref.watch(pveAccessProvider),
                  command,
                  scope,
                ),
                onPressed: () async {
                  final navigator = Navigator.of(context);
                  final ran = await runPveCommand(
                    context,
                    ref,
                    command,
                    scope: scope,
                    name: snapshot.name,
                    key: pveGuestKey(guest.vmid),
                  );
                  if (ran && context.mounted) navigator.pop();
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.l),
        PveCard(
          children: [
            PveEntryLine(
              entry: pveSnapshotSettings,
              scope: scope,
              name: snapshot.name,
              detail: snapshot.description ?? 'Its notes',
            ),
          ],
        ),
      ],
    );
  }
}
