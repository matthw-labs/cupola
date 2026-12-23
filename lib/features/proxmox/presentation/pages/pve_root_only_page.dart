import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_root_only.dart';
import 'package:cupola/features/proxmox/presentation/console/pve_console.dart';
import 'package:cupola/features/proxmox/presentation/pve_allowance_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// What Proxmox takes only from root signed in with its password: what each is
/// set to, and the command that sets it, ready for the shell.
class PveRootOnlyPage extends ConsumerWidget {
  const PveRootOnlyPage.node({super.key, required String this.node})
    : settings = kPveNodeRootOnly,
      scope = const {},
      row = const {},
      summary = null;

  const PveRootOnlyPage.cluster({super.key})
    : settings = kPveClusterRootOnly,
      node = null,
      scope = const {},
      row = const {},
      summary = null;

  const PveRootOnlyPage.guest({
    super.key,
    required this.settings,
    required String this.node,
    required this.scope,
    required this.row,
    required this.summary,
  });

  final List<PveRootOnly> settings;

  /// The node whose shell is opened. Null for the first one of the cluster.
  final String? node;
  final PveScope scope;

  /// What the thing holds now, by setting.
  final PveRow row;
  final String? summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node =
        this.node ??
        ref
            .watch(pveReadingProvider)
            .value
            ?.nodes
            .where((node) => node.online ?? false)
            .firstOrNull
            ?.name;
    final names = {...scope, 'node': ?node};
    return PvePushedPage(
      title: 'Only from the shell',
      summary: summary == null ? null : Text(summary!),
      children: (context) => [
        const Text(
          'Proxmox takes these from root signed in with its password, and never '
          'from a token. Here is the command for each. What is in angle '
          'brackets is yours to fill in.',
        ),
        const SizedBox(height: AppSpacing.l),
        if (node != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PveShellButton(node: node),
          ),
        for (final setting in settings) ...[
          const SizedBox(height: AppSpacing.l),
          PveCommandCard(
            title: setting.label,
            detail: setting.detail,
            value: setting.key == null
                ? null
                : stringOrNull(row[setting.key]) ?? 'Not set',
            commands: [setting.commandFor(names)],
          ),
        ],
      ],
    );
  }
}
