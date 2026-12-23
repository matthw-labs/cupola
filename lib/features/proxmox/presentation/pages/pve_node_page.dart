import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_administration.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_node_specs.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_console.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_graphs_page.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_task_history_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_runner.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_guest_tile.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_usage.dart';

/// One machine of the cluster: how it stands, its shell, its guests, and
/// everything that is set up on it.
class PveNodePage extends ConsumerWidget {
  const PveNodePage({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watchWhileLive(context, pvePollingProvider);
    final read = ref.watch(pveReadingProvider);
    final reading = read.value;
    final held = reading?.node(node);
    final scope = {'node': node};
    final up = held?.online ?? false;
    final guests = reading?.guestsOn(node) ?? const <PveGuest>[];
    return PvePushedPage(
      title: node,
      summary: held == null
          ? null
          : Text(
              [
                pveNodeStateWord(held),
                ?held.address,
                if (held.uptime case final up?) 'up ${formatTimeSpan(up)}',
              ].join(dotSeparator),
            ),
      onRefresh: () async => ref
        ..invalidate(pveReadingProvider)
        ..invalidate(pveReadProvider),
      actions: [
        PveCommandMenu(
          commands: [
            if (up) ...pveNodePower else pveNodeWake,
            if ((reading?.nodes.length ?? 0) > 1) ...pveNodeMaintenance,
          ],
          scope: scope,
          name: node,
        ),
      ],
      children: (context) => [
        if (read.hasError)
          PveFailure(
            error: read.error,
            consequence: held == null
                ? 'the node is not shown'
                : 'this is from the last read',
            onRetry: () => ref.invalidate(pveReadingProvider),
          ),
        if (reading == null && !read.hasError)
          const ListRowsShimmer(count: 5)
        else if (reading != null && held == null)
          PveQuiet(
            'Proxmox has no node called $node, or the token may not see it.',
          )
        else if (held != null) ...[
          if (held.online == false)
            const NoticeLine(
              tone: StatusTone.error,
              title: 'The cluster cannot reach it',
              sentence:
                  'It is off, or its network is. Wake node, in the menu above, '
                  'turns it on if it is set up for Wake-on-LAN.',
            )
          else ...[
            PveShellButton(node: node),
            const SizedBox(height: AppSpacing.l),
            _NodeState(node: held),
          ],
          if (guests.isNotEmpty) ...[
            const PveHeading('Guests'),
            for (final guest in guests) ...[
              PveGuestTile(
                key: ValueKey(guest.vmid),
                guest: guest,
                severalNodes: false,
              ),
              const SizedBox(height: AppSpacing.m),
            ],
          ],
          if (up) ...[
            const PveHeading('History'),
            PveCard(
              children: [
                PveLine(
                  title: 'Graphs',
                  onTap: () => pushPvePage<void>(
                    context,
                    (_) => PveGraphsPage.node(node: node),
                  ),
                ),
                PveLine(
                  title: 'Tasks',
                  onTap: () => pushPvePage<void>(
                    context,
                    (_) => PveTaskHistoryPage(node: node),
                  ),
                ),
              ],
            ),
            const PveHeading('Administration'),
            PveAreaLines(areas: pveNodeAreas, scope: scope, name: node),
          ],
        ],
      ],
    );
  }
}

/// What the machine is and how much of it is taken.
class _NodeState extends ConsumerWidget {
  const _NodeState({required this.node});

  final PveNode node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // What the cluster's list does not say. It moves slowly, so it is read
    // when the page opens and when it is pulled.
    final status = mapOrNull(
      ref.watch(pveReadProvider(PveQuery('/nodes/${node.name}/status'))).value,
    );
    final cpu = mapOrNull(status?['cpuinfo']) ?? const {};
    final swap = mapOrNull(status?['swap']) ?? const {};
    final load = status?['loadavg'];
    final kernel = mapOrNull(status?['current-kernel'])?['release'];
    final swapTotal = intOrNull(swap['total']) ?? 0;
    final swapUsed = intOrNull(swap['used']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PveCard(
          padded: true,
          children: [
            PveUsage(
              label: 'CPU',
              words: node.cpu == null
                  ? null
                  : [
                      formatPercent(node.cpu! * 100),
                      if (node.cpus case final cores?)
                        'of ${countLabel(cores, 'thread')}',
                    ].join(' '),
              share: node.cpu,
              sayShare: false,
            ),
            PveUsage(
              label: 'Memory',
              words: pveOfTotal(node.memory, node.maxMemory),
              share: _share(node.memory, node.maxMemory),
            ),
            if (swapTotal > 0)
              PveUsage(
                label: 'Swap',
                words: pveOfTotal(swapUsed, swapTotal),
                share: _share(swapUsed, swapTotal),
              ),
            PveUsage(
              label: 'Root disk',
              words: pveOfTotal(node.disk, node.maxDisk),
              share: _share(node.disk, node.maxDisk),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.m),
        PveCard(
          children: [
            PveFact(
              'Release',
              stringOrNull(
                status?['pveversion'],
              )?.split('/').elementAtOrNull(1),
            ),
            PveFact('Processor', stringOrNull(cpu['model'])),
            PveFact('Load', load is List ? load.join(', ') : null),
            PveFact('Kernel', stringOrNull(kernel), machine: true),
          ],
        ),
      ],
    );
  }

  static double? _share(int? used, int? total) =>
      used == null || total == null || total == 0 ? null : used / total;
}
