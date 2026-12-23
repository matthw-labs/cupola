import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/domain/pve_token_setup.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_node_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_allowance_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// A drive of a node, as `/nodes/{node}/disks/list` has it.
@immutable
class PveDisk {
  const PveDisk({
    required this.path,
    this.model,
    this.serial,
    this.vendor,
    this.type,
    this.size,
    this.used,
    this.health,
    this.wearLeft,
    this.rpm,
    this.wwn,
    this.partitioned = false,
  });

  static PveDisk? fromJson(PveRow row) {
    final path = stringOrNull(row['devpath']);
    if (path == null) return null;
    return PveDisk(
      path: path,
      model: _known(row['model']),
      serial: _known(row['serial']),
      vendor: _known(row['vendor']),
      type: _known(row['type']),
      size: intOrNull(row['size']),
      used: _known(row['used']),
      health: _known(row['health']),
      // `N/A` for a drive that wears nothing out. Proxmox gives what is left.
      wearLeft: intOrNull(row['wearout']),
      rpm: intOrNull(row['rpm']),
      wwn: _known(row['wwn']),
      partitioned: pveOn(row['gpt']),
    );
  }

  /// Proxmox writes `unknown` where the drive did not say.
  static String? _known(Object? wire) {
    final text = stringOrNull(wire)?.trim();
    return text == null || text.isEmpty || text.toLowerCase() == 'unknown'
        ? null
        : text;
  }

  final String path;
  final String? model;
  final String? serial;
  final String? vendor;

  /// `ssd`, `hdd`, `nvme`, `usb`.
  final String? type;
  final int? size;

  /// `LVM`, `ZFS`, `mounted`, `partitions`; null for a free one.
  final String? used;

  /// `PASSED`, `OK`, `FAILED`.
  final String? health;
  final int? wearLeft;
  final int? rpm;
  final String? wwn;
  final bool partitioned;

  bool get isFailing =>
      health != null && !const {'PASSED', 'OK'}.contains(health);

  String get typeWord => switch (type) {
    'ssd' => 'SSD',
    'hdd' => 'Hard disk',
    'nvme' => 'NVMe',
    'usb' => 'USB',
    final other? => other,
    null => 'Disk',
  };

  String get usedWord => switch (used) {
    null => 'Not in use',
    'mounted' => 'Mounted',
    'partitions' => 'Has partitions',
    final other => 'In use: $other',
  };

  /// Null where the drive says nothing: silence is not health.
  String? get healthWord => health == null
      ? null
      : isFailing
      ? 'Failing'
      : 'Healthy';
}

/// The drives of a node: what each is, whether it is well, and what it is used
/// for.
class PveDisksPage extends ConsumerWidget {
  const PveDisksPage({super.key, required this.node});

  final String node;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: 'Disks',
    summary: Text(node),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      PveRead(
        query: PveQuery('/nodes/$node/disks/list'),
        consequence: 'the disks are not shown',
        builder: (context, body) {
          final disks = [
            for (final row in pveRows(body)) ?PveDisk.fromJson(row),
          ];
          return [
            PveCard(
              children: [
                if (disks.isEmpty) const PveQuiet('Proxmox found no disk.'),
                for (final disk in disks)
                  PveLine(
                    title: disk.model ?? disk.path,
                    detail: [
                      if (disk.model != null) disk.path,
                      disk.typeWord,
                      if (disk.size case final size?) formatBytes(size),
                      disk.usedWord,
                      if (disk.wearLeft case final left?)
                        '${formatPercent(left)} life left',
                    ].join(dotSeparator),
                    tone: disk.health == null
                        ? null
                        : disk.isFailing
                        ? StatusTone.warning
                        : StatusTone.success,
                    state: disk.healthWord,
                    onTap: () => pushPvePage<void>(
                      context,
                      (_) => PveDiskPage(node: node, disk: disk),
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

/// One drive: its facts, what SMART says of it, and what can be done to it.
class PveDiskPage extends ConsumerWidget {
  const PveDiskPage({super.key, required this.node, required this.disk});

  final String node;
  final PveDisk disk;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PvePushedPage(
    title: disk.model ?? disk.path,
    summary: Text('${disk.path}\u00A0· $node'),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      PveCard(
        children: [
          PveFact('Type', disk.typeWord),
          PveFact('Size', disk.size == null ? null : formatBytes(disk.size!)),
          PveFact('Used for', disk.usedWord),
          PveFact('Serial', disk.serial, machine: true),
          if (disk.rpm case final rpm? when rpm > 0)
            PveFact('Speed', '$rpm rpm'),
          if (disk.wearLeft case final left?)
            PveFact('Life left', formatPercent(left)),
          if (disk.wwn case final wwn?) PveFact('WWN', wwn, machine: true),
        ],
      ),
      const PveHeading('SMART'),
      PveRead(
        query: PveQuery('/nodes/$node/disks/smart', {'disk': disk.path}),
        consequence: 'what SMART says is not shown',
        // A virtual drive and most USB boxes have none.
        onFailure: (error) => null,
        builder: _smart,
      ),
      if (disk.used == null) ...[
        const PveHeading('Commands'),
        PveCard(
          children: [
            PveEntryLine(
              entry: pveInitDisk,
              scope: {'node': node, 'devpath': disk.path},
              name: disk.path,
            ),
          ],
        ),
      ],
      const PveHeading('Only from the shell'),
      PveCommandCard(
        title: 'Wipe disk',
        detail:
            'Everything on it is lost. Proxmox takes it only from root signed '
            'in with its password.',
        commands: [
          'pvesh set ${pveShellWord('/nodes/$node/disks/wipedisk')} '
              '--disk ${pveShellWord(disk.path)}',
        ],
      ),
    ],
  );

  List<Widget> _smart(BuildContext context, Object? body) {
    final said = mapOrNull(body) ?? const {};
    final rows = mapRows(said['attributes']);
    final text = stringOrNull(said['text'])?.trimRight();
    return [
      PveCard(
        children: [
          PveFact('Health', stringOrNull(said['health'])),
          for (final row in rows)
            PveLine(
              title: pveSmartName('${row['name']}'),
              detail:
                  'Now ${row['value']}, worst ${row['worst']}, fails at '
                  '${row['threshold']}',
              state: stringOrNull(row['raw']),
              tone: _hasFailed(row) ? StatusTone.warning : null,
            ),
        ],
      ),
      if (rows.isEmpty && text != null && text.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.m),
        PveCard(padded: true, children: [PveMachineText(text)]),
      ],
    ];
  }

  /// `-` for an attribute that never failed.
  static bool _hasFailed(PveRow row) {
    final fail = stringOrNull(row['fail']);
    return fail != null && fail != '-' && fail.isNotEmpty;
  }
}

/// `Reallocated_Sector_Ct` as words.
String pveSmartName(String name) => name.replaceAll('_', ' ');
