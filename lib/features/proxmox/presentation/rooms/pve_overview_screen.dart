import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_attention.dart';
import 'package:cupola/features/proxmox/domain/pve_task_words.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_room.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_system_screen.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_task_tile.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// How many rows a section draws before it leaves the rest to its tab.
const int pvePreviewRows = 5;

const _service = ServiceKey.proxmox;

/// The first tab of Proxmox's room: what needs somebody, the guests, the nodes,
/// and beside them the last tasks and how full the storages are. All of it is
/// one reading of the cluster.
class PveOverviewScreen extends StatelessWidget {
  const PveOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  final double topPadding;

  @override
  Widget build(BuildContext context) => ServiceOverviewPage(
    service: _service,
    topPadding: topPadding,
    poller: pvePollingProvider,
    kpis: (ref) => ref.watch(pveReadingProvider).whenDataKept(pveKpisOf),
    refresh: readPveAgain,
    sections: (ref) => const [
      _NeedsYou(),
      _Guests(),
      _Nodes(),
      ServiceOverviewPlaced.side(child: _Tasks()),
      ServiceOverviewPlaced.side(child: _Storages()),
      ServiceOverviewPlaced.side(child: _Allowance()),
    ],
  );
}

// ─── Needs you ──────────────────────────────────────────────────────────────

/// Where a concern is looked into.
AttentionDoor pveConcernDoor(PveConcern concern) => switch (concern) {
  PveConcern(:final guest?) => AttentionDoor.page(
    location: ServiceRoutes.proxmoxGuest(guest.vmid),
    hint: 'opens ${guest.name}',
  ),
  PveConcern(:final node?) => AttentionDoor.page(
    location: ServiceRoutes.proxmoxNode(node.name),
    hint: 'opens ${node.name}',
  ),
  PveConcern(:final storage?) => AttentionDoor.page(
    location: ServiceRoutes.proxmoxStore(storage.name, node: storage.node),
    hint: 'opens ${storage.name}',
  ),
  PveConcern(:final task?) => AttentionDoor.page(
    location: ServiceRoutes.proxmoxTask(task.upid),
    hint: 'opens the backup, with its log',
  ),
  _ => const AttentionDoor.tab(ServiceTab.system),
};

class _NeedsYou extends ConsumerWidget {
  const _NeedsYou();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(pveReadingProvider).value;
    final concerns = reading == null
        ? const <PveConcern>[]
        : pveConcerns(reading);
    // Nothing while the read is on its way either: an empty section would say
    // that all is well before anybody looked.
    if (concerns.isEmpty) return const SizedBox.shrink();
    return ServiceOverviewSection(
      service: _service,
      title: 'Needs you',
      subtitle: countLabel(concerns.length, 'fault'),
      child: Column(
        children: [
          for (final concern in concerns)
            _door(
              context,
              pveConcernDoor(concern),
              spoken: '${concern.title}, ${concern.detail}',
              tone: concern.tone,
              title: concern.title,
              detail: concern.detail,
            ),
        ],
      ),
    );
  }
}

ServiceOverviewRow _door(
  BuildContext context,
  AttentionDoor door, {
  required String spoken,
  required StatusTone tone,
  required String title,
  required String detail,
  String? trailing,
  double? progress,
  ServiceOverviewRowAction? action,
}) => ServiceOverviewRow(
  spoken: spoken,
  leading: _Dot(tone: tone),
  title: title,
  detail: detail,
  trailing: trailing,
  progress: progress,
  onTap: () => openAttentionDoor(context, _service, door),
  doorHint: attentionDoorHint(_service, door),
  action: action,
);

/// What a section says while the cluster is on its way, or did not answer.
class _FromReading extends ConsumerWidget {
  const _FromReading({
    required this.title,
    required this.consequence,
    required this.empty,
    required this.emptyIcon,
    required this.rows,
    this.destination,
    this.subtitle,
  });

  final String title;
  final ServiceTab? destination;
  final String? Function(PveReading reading)? subtitle;

  /// `the guests are not shown`.
  final String consequence;
  final String empty;
  final IconData emptyIcon;
  final List<Widget> Function(PveReading reading) rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(pveReadingProvider);
    final reading = value.value;
    return ServiceOverviewSection(
      service: _service,
      title: title,
      subtitle: reading == null ? null : subtitle?.call(reading),
      destination: destination,
      child: AsyncValueWidget<List<Widget>>.section(
        value: value.whenDataKept(rows),
        service: _service,
        consequence: consequence,
        loadingLabel: 'Loading ${title.toLowerCase()}',
        onRetry: () => ref.invalidate(pveReadingProvider),
        skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
        isEmpty: (rows) => rows.isEmpty,
        emptyBuilder: ServiceOverviewEmpty(icon: emptyIcon, label: empty),
        data: (rows) => Column(children: rows),
      ),
    );
  }
}

// ─── Guests ─────────────────────────────────────────────────────────────────

/// The guests a preview draws: those with a fault, those that run, then the
/// rest, each by number as Proxmox lists them. Templates are left to the tab.
List<PveGuest> pveGuestsPreview(
  List<PveGuest> guests, {
  int limit = pvePreviewRows,
}) {
  final machines = guests.where((guest) => !guest.isTemplate);
  return [
    ...machines.where((guest) => guest.hasFault),
    ...machines.where((guest) => !guest.hasFault && guest.state.isUp),
    ...machines.where((guest) => !guest.hasFault && !guest.state.isUp),
  ].take(limit).toList();
}

class _Guests extends ConsumerWidget {
  const _Guests();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _FromReading(
    title: 'Guests',
    destination: ServiceTab.guests,
    subtitle: (reading) => reading.machineCount > pvePreviewRows
        ? '$pvePreviewRows of ${reading.machineCount}'
        : null,
    consequence: 'its guests are not shown',
    empty: 'No VMs or containers here yet',
    emptyIcon: Symbols.desktop_windows_rounded,
    rows: (reading) => [
      for (final guest in pveGuestsPreview(reading.guests))
        _GuestRow(
          key: ValueKey(guest.vmid),
          guest: guest,
          severalNodes: reading.nodes.length > 1,
        ),
    ],
  );
}

class _GuestRow extends ConsumerWidget {
  const _GuestRow({super.key, required this.guest, required this.severalNodes});

  final PveGuest guest;
  final bool severalNodes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final underway = watchPveGuestCommand(ref, guest.vmid);
    final detail =
        underway ?? pveGuestDetail(guest, severalNodes: severalNodes);
    final start = pvePowerCommands(guest.kind).first;
    // Starting adds, so it is one tap, as a stopped stack's is.
    final offersStart =
        underway == null &&
        guest.state == PveGuestState.stopped &&
        guest.lock == null &&
        watchPveGuestHold(ref, guest, start) == null;
    return _door(
      context,
      AttentionDoor.page(
        location: ServiceRoutes.proxmoxGuest(guest.vmid),
        hint: 'opens ${guest.name}',
      ),
      spoken: '${guest.name}, ${guest.state.word}, $detail',
      tone: underway == null ? pveGuestTone(guest) : StatusTone.info,
      title: guest.name,
      detail: detail,
      action: offersStart
          ? ServiceOverviewRowAction(
              label: start.label,
              hint: 'starts ${guest.name}',
              onPressed: () => runPveGuestCommand(context, ref, guest, start),
            )
          : null,
    );
  }
}

// ─── Nodes ──────────────────────────────────────────────────────────────────

class _Nodes extends StatelessWidget {
  const _Nodes();

  @override
  Widget build(BuildContext context) => _FromReading(
    title: 'Nodes',
    destination: ServiceTab.system,
    subtitle: (reading) => reading.clusterName,
    consequence: 'its nodes are not shown',
    empty: 'The token may not see any node',
    emptyIcon: Symbols.dns_rounded,
    rows: (reading) => [
      for (final node in reading.nodes)
        _door(
          context,
          AttentionDoor.page(
            location: ServiceRoutes.proxmoxNode(node.name),
            hint: 'opens ${node.name}',
          ),
          spoken:
              '${node.name}, ${pveNodeStateWord(node)}, '
              '${pveNodeDetail(node, reading)}',
          tone: node.tone,
          title: node.name,
          detail: node.online ?? false
              ? pveNodeDetail(node, reading)
              : pveNodeStateWord(node),
        ),
    ],
  );
}

// ─── Beside ─────────────────────────────────────────────────────────────────

class _Tasks extends StatelessWidget {
  const _Tasks();

  @override
  Widget build(BuildContext context) => _FromReading(
    title: 'Latest tasks',
    destination: ServiceTab.tasks,
    consequence: 'its tasks are not shown',
    empty: 'Nothing ran lately',
    emptyIcon: Symbols.checklist_rounded,
    rows: (reading) => [
      for (final task in reading.tasks.take(pvePreviewRows))
        _door(
          context,
          AttentionDoor.page(
            location: ServiceRoutes.proxmoxTask(task.upid),
            hint: 'opens the task, with its log',
          ),
          spoken:
              '${pveTaskTitle(task, reading)}, ${pveTaskState(task)}, '
              '${pveTaskDetail(task, severalNodes: false)}',
          tone: task.tone,
          title: pveTaskTitle(task, reading),
          detail:
              '${pveTaskState(task)}\u00A0· '
              '${pveTaskDetail(task, severalNodes: reading.nodes.length > 1)}',
        ),
    ],
  );
}

class _Storages extends StatelessWidget {
  const _Storages();

  @override
  Widget build(BuildContext context) => _FromReading(
    title: 'Storage',
    destination: ServiceTab.storage,
    consequence: 'its storages are not shown',
    empty: 'The token may not see any storage',
    emptyIcon: Symbols.hard_drive_rounded,
    rows: (reading) => [
      for (final storage in reading.distinctStorages.take(pvePreviewRows))
        _door(
          context,
          AttentionDoor.page(
            location: ServiceRoutes.proxmoxStore(
              storage.name,
              node: storage.node,
            ),
            hint: 'opens ${storage.name}',
          ),
          spoken:
              '${storage.name}, ${pveStorageStateWord(storage)}, '
              '${pveStorageDetail(storage, severalNodes: false)}',
          tone: storage.tone,
          title: storage.name,
          detail: pveStorageDetail(
            storage,
            severalNodes: reading.nodes.length > 1,
          ),
          trailing: switch (storage.usedShare) {
            final share? => formatPercent(share * 100),
            null => null,
          },
          progress: storage.usedShare,
        ),
    ],
  );
}

class _Allowance extends StatelessWidget {
  const _Allowance();

  @override
  Widget build(BuildContext context) => const ServiceOverviewSection(
    service: _service,
    title: 'Control',
    child: PveCard(children: [PveAllowanceLine()]),
  );
}

class _Dot extends StatelessWidget {
  const _Dot({required this.tone});

  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: 8,
      height: 8,
      margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
      decoration: BoxDecoration(
        color: statusToneColor(
          colorScheme,
          tone,
          surface: colorScheme.surfaceContainerLow,
        ),
        shape: BoxShape.circle,
      ),
    );
  }
}
