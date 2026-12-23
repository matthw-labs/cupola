import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_guest_config.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// The settings a running guest takes only when it starts again: what each is
/// now, what it becomes, and the way to take it back.
class PvePendingPage extends ConsumerWidget {
  const PvePendingPage({super.key, required this.guest});

  final PveGuest guest;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Waiting for a restart',
    summary: Text(guest.name),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      PveRead(
        query: PveQuery('${guest.ref.path}/pending'),
        consequence: 'the changes are not shown',
        builder: (context, body) {
          final config = PveGuestConfig.fromPending(body);
          final waiting = config.waitingSettings;
          if (waiting.isEmpty) {
            return const [
              PveQuiet('Nothing waits. It runs with the settings it has.'),
            ];
          }
          return [
            for (final key in waiting)
              _Change(guest: guest, config: config, setting: key),
          ];
        },
      ),
    ],
  );
}

class _Change extends ConsumerWidget {
  const _Change({
    required this.guest,
    required this.config,
    required this.setting,
  });

  final PveGuest guest;
  final PveGuestConfig config;
  final String setting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = config.now[setting];
    final next = config.next[setting];
    final name = pveSettingName(
      guest.kind,
      setting,
      value: '${next ?? now ?? ''}',
    );
    final undo = pveRevertCommand(setting);
    final scope = pveGuestScope(guest.ref);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.l),
      child: PveCard(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              AppSpacing.l,
              AppSpacing.l,
              AppSpacing.s,
            ),
            child: Text(name, style: Theme.of(context).textTheme.titleMedium),
          ),
          PveFact(
            'Now',
            now == null ? 'Not set' : '$now',
            machine: now != null,
          ),
          PveFact(
            'After a restart',
            next == null ? 'Not set' : '$next',
            machine: next != null,
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.l),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: PveActionButton(
                label: undo.label,
                hold: pveHoldForCommand(
                  ref.watch(pveAccessProvider),
                  undo,
                  scope,
                ),
                onPressed: () =>
                    runPveCommand(context, ref, undo, scope: scope, name: name),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
