import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_storage_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_room.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The Storage tab: every storage once, and how full it is. A local one is a
/// different disk on each node, so it is a row for each.
class PveStorageScreen extends ConsumerWidget {
  const PveStorageScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!watchPveConfigured(ref)) return pveNotConfigured();
    ref.watchWhileLive(context, pvePollingProvider);
    final value = ref.watch(pveReadingProvider);
    final several = (value.value?.nodes.length ?? 0) > 1;
    return ServiceListPage<PveStorage>(
      service: ServiceKey.proxmox,
      topPadding: topPadding,
      value: value.whenDataKept((reading) => reading.distinctStorages),
      serviceName: 'Proxmox storage',
      emptyIcon: Symbols.hard_drive_rounded,
      emptyTitle: 'No storage to show',
      emptyMessage:
          'Proxmox always has one, so the token may not see it. It needs '
          'Datastore.Audit on /storage.',
      onRetry: () => readPveAgain(ref),
      summary: (storages) => countLabel(storages.length, 'storage'),
      rowBuilder: (storage) => ServiceRecordRow(
        key: ValueKey('${storage.node}/${storage.name}'),
        icon: storage.shared ? Symbols.lan_rounded : Symbols.hard_drive_rounded,
        tone: storage.tone,
        title: storage.name,
        detail: pveStorageDetail(storage, severalNodes: several),
        trailing: switch (storage.usedShare) {
          final share? => formatPercent(share * 100),
          null => storage.available ? '—' : pveStorageStateWord(storage),
        },
        semanticLabel:
            '${storage.name}, ${pveStorageStateWord(storage)}, '
            '${pveStorageDetail(storage, severalNodes: several)}',
        onTap: () => context.push(
          ServiceRoutes.proxmoxStore(storage.name, node: storage.node),
        ),
        semanticHint: 'opens ${storage.name}',
      ),
      footer: PveCard(
        children: [
          PveEntryLine(
            entry: pveStorages,
            detail: 'Add one, or change what one is for and what it keeps',
          ),
        ],
      ),
    );
  }
}
