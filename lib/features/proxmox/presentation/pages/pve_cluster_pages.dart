import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_cluster_specs.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_root_only_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// The cluster itself: its nodes and their votes, what another node needs to
/// join it, and the commands that make one.
class PveClusterPage extends ConsumerWidget {
  const PveClusterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Cluster',
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      PveRead(
        query: const PveQuery('/cluster/status'),
        consequence: 'the cluster is not shown',
        builder: (context, body) {
          final rows = pveRows(body);
          final cluster = rows
              .where((row) => row['type'] == 'cluster')
              .firstOrNull;
          final nodes = [
            for (final row in rows)
              if (row['type'] == 'node') row,
          ];
          if (cluster == null) return [_Alone(node: nodes.firstOrNull)];
          return [
            PveCard(
              children: [
                PveFact('Name', stringOrNull(cluster['name'])),
                PveFact('Nodes', stringOrNull(cluster['nodes'])),
                PveFact(
                  'Quorum',
                  pveOn(cluster['quorate'])
                      ? 'Yes, enough of them agree'
                      : 'No, nothing can be changed until more are back',
                ),
                PveFact(
                  'Configuration',
                  stringOrNull(cluster['version']) == null
                      ? null
                      : 'Version ${cluster['version']}',
                ),
              ],
            ),
            const PveHeading('Nodes'),
            PveCard(
              children: [
                for (final row in nodes)
                  PveLine(
                    title: stringOrNull(row['name']) ?? '',
                    detail: [
                      ?stringOrNull(row['ip']),
                      if (pveOn(row['local'])) 'the one Cupola asks',
                    ].join(dotSeparator),
                    tone: pveOn(row['online'])
                        ? StatusTone.success
                        : StatusTone.error,
                    state: pveOn(row['online']) ? 'Running' : 'Did not answer',
                  ),
              ],
            ),
            const _Votes(),
            const _Join(),
          ];
        },
      ),
      const PveHeading('More'),
      PveCard(
        children: [
          PveLine(
            title: PvePage.clusterRootOnly.title,
            detail: 'Create a cluster, join one, remove a node',
            onTap: () => pushPvePage<void>(
              context,
              (_) => const PveRootOnlyPage.cluster(),
            ),
          ),
        ],
      ),
    ],
  );
}

class _Alone extends StatelessWidget {
  const _Alone({this.node});

  final PveRow? node;

  @override
  Widget build(BuildContext context) => Text(
    '${stringOrNull(node?['name']) ?? 'This node'} is on its own. Several nodes '
    'in a cluster are run from one place, and their guests can move between '
    'them.',
  );
}

/// The votes corosync counts, node by node.
class _Votes extends StatelessWidget {
  const _Votes();

  @override
  Widget build(BuildContext context) => PveRead(
    query: const PveQuery('/cluster/config/nodes'),
    consequence: 'the votes are not shown',
    builder: (context, body) {
      final rows = pveRows(body);
      if (rows.isEmpty) return const [];
      return [
        const PveHeading('Votes'),
        PveCard(
          children: [
            for (final row in rows)
              PveFact(
                stringOrNull(row['name']) ?? stringOrNull(row['node']) ?? '',
                [
                  '${row['quorum_votes'] ?? 1}',
                  for (var link = 0; link < 8; link++)
                    ?stringOrNull(row['ring${link}_addr']),
                ].join(dotSeparator),
              ),
          ],
        ),
      ];
    },
  );
}

/// What a node that joins has to be given, as Proxmox's own page packs it.
class _Join extends StatelessWidget {
  const _Join();

  @override
  Widget build(BuildContext context) => PveRead(
    query: const PveQuery('/cluster/config/join'),
    consequence: 'what a node needs to join is not shown',
    builder: (context, body) {
      final info = pveJoinInformation(body);
      if (info == null) return const [];
      return [
        const PveHeading(
          'Join information',
          note:
              'For Datacenter, Cluster, Join cluster on the node that joins. It '
              'has the address and the fingerprint of this cluster, and no '
              'password.',
        ),
        PveCard(
          children: [
            PveFact('Address', info.address, machine: true),
            PveFact('Fingerprint', info.fingerprint, machine: true),
          ],
        ),
        const SizedBox(height: AppSpacing.m),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton(
            onPressed: () => copyForPve(
              context,
              info.packed,
              said: 'Join information copied',
            ),
            child: const Text('Copy join information'),
          ),
        ),
      ];
    },
  );
}

/// The three things a joining node wants, and all of it as Proxmox's page
/// writes it: JSON in base64. Null where the answer has no node to join
/// through.
({String address, String fingerprint, String packed})? pveJoinInformation(
  Object? body,
) {
  final said = mapOrNull(body);
  final nodes = mapRows(said?['nodelist']);
  final through =
      nodes
          .where((node) => node['name'] == said?['preferred_node'])
          .firstOrNull ??
      nodes.firstOrNull;
  final address = stringOrNull(through?['pve_addr']);
  final fingerprint = stringOrNull(through?['pve_fp']);
  if (address == null || fingerprint == null) return null;
  final links = {
    for (var link = 0; link < 8; link++)
      '$link': ?stringOrNull(through!['ring${link}_addr']),
  };
  return (
    address: address,
    fingerprint: fingerprint,
    packed: base64.encode(
      utf8.encode(
        jsonEncode({
          'ipAddress': address,
          'fingerprint': fingerprint,
          'peerLinks': links,
          'ring_addr': links.values.toList(),
          'totem': said?['totem'],
        }),
      ),
    ),
  );
}

/// What the high-availability manager watches now, and the switch that lets go
/// of all of it.
class PveHighAvailabilityPage extends ConsumerWidget {
  const PveHighAvailabilityPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(pveVersionProvider).value;
    return PvePushedPage(
      title: 'High availability',
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        PveRead(
          query: const PveQuery('/cluster/ha/status/current'),
          consequence: 'its status is not shown',
          builder: (context, body) => _status(pveRows(body)),
        ),
        if (version?.atLeast(9) ?? true) ...[
          const PveHeading('Commands'),
          PveCard(
            children: [
              for (final command in pveHaCommands)
                PveEntryLine(entry: command, name: 'High availability'),
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _status(List<PveRow> rows) {
    final services = [
      for (final row in rows)
        if (row['type'] == 'service') row,
    ];
    final rest = [
      for (final row in rows)
        if (row['type'] != 'service') row,
    ];
    return [
      PveCard(
        children: [
          for (final row in rest)
            PveLine(
              title: switch (row['type']) {
                'quorum' => 'Quorum',
                'master' => 'Manager on ${row['node']}',
                'lrm' => 'Agent on ${row['node']}',
                'fencing' => 'Fencing',
                _ => pveKeyWords('${row['id'] ?? row['type']}'),
              },
              detail: row['type'] == 'quorum'
                  ? null
                  : stringOrNull(row['status']),
              tone: row['type'] == 'quorum'
                  ? pveOn(row['quorate'])
                        ? StatusTone.success
                        : StatusTone.warning
                  : null,
              state: row['type'] == 'quorum'
                  ? stringOrNull(row['status'])
                  : null,
            ),
        ],
      ),
      const PveHeading('Guests'),
      PveCard(
        children: [
          if (services.isEmpty) const PveQuiet('It is not watching any guest.'),
          for (final row in services)
            PveLine(
              title: pveHaName(stringOrNull(row['sid']) ?? ''),
              detail: [
                if (stringOrNull(row['node']) case final node?) 'On $node',
                if (stringOrNull(row['request_state']) case final asked?)
                  'asked to be $asked',
              ].join(dotSeparator),
              state: pveCapital(
                stringOrNull(row['state']) ?? stringOrNull(row['status']) ?? '',
              ),
              tone: row['state'] == 'error'
                  ? StatusTone.warning
                  : row['state'] == 'started'
                  ? StatusTone.success
                  : StatusTone.neutral,
            ),
        ],
      ),
    ];
  }
}
