import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_node_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_reports.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// What is saved and not applied yet, as a diff of the node's file. It follows
/// the list of cards, which every write here reads again.
final _pendingNetworkProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, node) {
      ref.watch(pveReadProvider(PveQuery('/nodes/$node/network')));
      return ref.watch(pveClientProvider).pendingNetwork(node);
    }, retry: noProviderRetry);

/// The network cards and bridges of a node, and the changes that wait to be
/// applied.
class PveNetworkPage extends ConsumerWidget {
  const PveNetworkPage({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = {'node': node};
    final pending = ref.watch(_pendingNetworkProvider(node)).value;
    return PvePushedPage(
      title: 'Network',
      summary: Text(node),
      onRefresh: () async => ref.invalidate(pveReadProvider),
      children: (context) => [
        if (pending != null) ...[
          NoticeLine(
            tone: StatusTone.info,
            title: 'Changes to apply',
            sentence:
                'They are saved, and the node still runs with the settings '
                'from before.',
          ),
          const SizedBox(height: AppSpacing.m),
          PveCard(
            padded: true,
            children: [PveMachineText(pending.trimRight())],
          ),
          const SizedBox(height: AppSpacing.m),
          PveCard(
            children: [
              for (final command in const [pveApplyNetwork, pveRevertNetwork])
                PveEntryLine(entry: command, scope: scope, name: node),
            ],
          ),
          const PveHeading('Interfaces'),
        ],
        PveCollectionRows(list: pveInterfaces, scope: scope),
      ],
    );
  }
}

/// The certificates a node shows, until when they are good, and what replaces
/// them.
class PveCertificatesPage extends ConsumerWidget {
  const PveCertificatesPage({super.key, required this.node});

  final String node;

  /// Proxmox renews its own at two weeks from the end, and so does ACME at a
  /// month: past this nobody did.
  static const _soon = Duration(days: 14);

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Certificates',
    summary: Text(node),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      PveRead(
        query: PveQuery('/nodes/$node/certificates/info'),
        consequence: 'the certificates are not shown',
        builder: (context, body) => [
          for (final row in pveRows(body)) ...[
            PveHeading(_title(stringOrNull(row['filename']))),
            PveCard(
              children: [
                PveFact('For', _names(row)),
                PveFact('Signed by', _name(stringOrNull(row['issuer']))),
                _Until(row: row, soon: _soon),
                PveFact(
                  'Fingerprint',
                  stringOrNull(row['fingerprint']),
                  machine: true,
                ),
              ],
            ),
          ],
        ],
      ),
      const PveHeading('Commands'),
      PveCard(
        children: [
          for (final command in pveCertificateCommands)
            PveEntryLine(entry: command, scope: {'node': node}, name: node),
        ],
      ),
    ],
  );

  static String _title(String? file) => switch (file) {
    'pve-root-ca.pem' => 'Authority of the cluster',
    'pve-ssl.pem' => 'Made by the node',
    'pveproxy-ssl.pem' => 'Uploaded or from ACME',
    _ => file ?? 'Certificate',
  };

  static String? _names(PveRow row) {
    final names = [
      for (final name in row['san'] is List ? row['san'] as List : const [])
        '$name',
    ];
    return names.isEmpty
        ? _name(stringOrNull(row['subject']))
        : names.join(', ');
  }

  /// `Proxmox Virtual Environment` out of `/CN=Proxmox Virtual
  /// Environment/OU=…`.
  static String? _name(String? subject) =>
      RegExp(
        r'(?:^|[/,]\s*)CN\s*=\s*([^/,]+)',
      ).firstMatch(subject ?? '')?.group(1)?.trim() ??
      subject;
}

class _Until extends StatelessWidget {
  const _Until({required this.row, required this.soon});

  final PveRow row;
  final Duration soon;

  @override
  Widget build(BuildContext context) {
    final seconds = intOrNull(row['notafter']);
    final until = pveMoment(seconds);
    if (seconds == null || until == null) return const PveFact('Until', null);
    final end = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    final left = end.difference(DateTime.now());
    if (left > soon) return PveFact('Until', until);
    return PveLine(
      title: 'Until',
      detail: until,
      tone: StatusTone.warning,
      state: left.isNegative
          ? 'Expired'
          : '${left.inDays} ${left.inDays == 1 ? 'day' : 'days'} left',
    );
  }
}

/// The support key of a node. Having none is how most homes run Proxmox, and
/// is said as a fact.
class PveSubscriptionPage extends ConsumerWidget {
  const PveSubscriptionPage({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Subscription',
    summary: Text(node),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      PveRead(
        query: PveQuery('/nodes/$node/subscription'),
        consequence: 'the subscription is not shown',
        builder: (context, body) {
          final row = mapOrNull(body) ?? const {};
          final status = stringOrNull(row['status'])?.toLowerCase();
          return [
            PveCard(
              children: [
                PveFact('Status', switch (status) {
                  'active' => 'Active',
                  'notfound' => 'No subscription',
                  'expired' => 'Expired',
                  'suspended' => 'Suspended',
                  'invalid' => 'Not valid',
                  null => null,
                  _ => pveCapital(status),
                }),
                if (status != 'notfound') ...[
                  PveFact('Product', stringOrNull(row['productname'])),
                  PveFact('Key', stringOrNull(row['key']), machine: true),
                  PveFact('Next payment', stringOrNull(row['nextduedate'])),
                  PveFact('Checked', pveMoment(row['checktime'])),
                ],
                PveFact('Sockets', stringOrNull(row['sockets'])),
                PveFact(
                  'Server ID',
                  stringOrNull(row['serverid']),
                  machine: true,
                ),
              ],
            ),
            if (stringOrNull(row['message']) case final message?)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.m),
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall!.copyWith(
                    color: CupolaThemeColors.of(context).dimText,
                  ),
                ),
              ),
          ];
        },
      ),
      const PveHeading('Commands'),
      PveCard(
        children: [
          for (final command in pveSubscriptionCommands)
            PveEntryLine(entry: command, scope: {'node': node}, name: node),
        ],
      ),
    ],
  );
}
