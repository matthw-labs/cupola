import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_room.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_guest_tile.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/services/presentation/service_band_ink.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Which guests the tab shows.
enum PveGuestFilter {
  all('All'),
  running('Running'),
  stopped('Stopped'),
  templates('Templates');

  const PveGuestFilter(this.label);

  final String label;

  bool holds(PveGuest guest) => switch (this) {
    all => true,
    running => guest.state.isUp,
    stopped => !guest.state.isUp && !guest.isTemplate,
    templates => guest.isTemplate,
  };
}

/// The Guests tab: every virtual machine and container of the cluster.
class PveGuestsScreen extends ConsumerStatefulWidget {
  const PveGuestsScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  ConsumerState<PveGuestsScreen> createState() => _PveGuestsScreenState();
}

class _PveGuestsScreenState extends ConsumerState<PveGuestsScreen> {
  var _filter = PveGuestFilter.all;

  @override
  Widget build(BuildContext context) {
    if (!watchPveConfigured(ref)) return pveNotConfigured();
    ref.watchWhileLive(context, pvePollingProvider);
    final value = ref.watch(pveReadingProvider);
    final reading = value.value;
    final guests = reading?.guests ?? const <PveGuest>[];
    final several = (reading?.nodes.length ?? 0) > 1;
    int count(PveGuestFilter filter) => guests.where(filter.holds).length;

    return ServiceListPage<PveGuest>(
      service: ServiceKey.proxmox,
      topPadding: widget.topPadding,
      value: value.whenDataKept(
        (reading) => reading.guests.where(_filter.holds).toList(),
      ),
      serviceName: 'Proxmox guests',
      emptyIcon: Symbols.desktop_windows_rounded,
      emptyTitle: guests.isEmpty ? 'No guests here yet' : 'None of these',
      emptyMessage: guests.isEmpty
          ? 'Virtual machines and containers will appear here. One the token '
                'may not see is not listed.'
          : switch (_filter) {
              PveGuestFilter.running => 'No guest is running.',
              PveGuestFilter.stopped => 'Every guest is running.',
              _ => 'No guest is a template.',
            },
      onRetry: () => readPveAgain(ref),
      header: guests.isEmpty
          ? null
          : SelectionPills<PveGuestFilter>(
              values: [
                for (final filter in PveGuestFilter.values)
                  if (filter != PveGuestFilter.templates || count(filter) > 0)
                    filter,
              ],
              selected: _filter,
              labelBuilder: (filter) => filter.label,
              countBuilder: (filter) => '${count(filter)}',
              onSelected: (filter) => setState(() => _filter = filter),
            ),
      summary: _summary,
      rowBuilder: (guest) => PveGuestTile(
        key: ValueKey(guest.vmid),
        guest: guest,
        severalNodes: several,
      ),
    );
  }

  static String _summary(List<PveGuest> guests) {
    int of(PveGuestKind kind) =>
        guests.where((guest) => guest.kind == kind).length;
    final vms = of(PveGuestKind.vm);
    final containers = of(PveGuestKind.container);
    return joinDisplayParts([
      if (vms > 0) countLabel(vms, 'VM'),
      if (containers > 0) countLabel(containers, 'container'),
    ]);
  }
}

/// The header's `+`, on every tab: what Proxmox can make. It draws nothing on
/// a connection that was never set up.
class PveAddButton extends ConsumerWidget {
  const PveAddButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!watchPveConfigured(ref)) return const SizedBox.shrink();
    return IconButton(
      icon: Icon(
        Symbols.add_rounded,
        color: serviceBandInk(context, ServiceKey.proxmox),
      ),
      tooltip: 'New VM or container',
      onPressed: () => AppBottomSheet.show<void>(
        context: context,
        title: 'New guest',
        accent: ServiceKey.proxmox.accent,
        builder: (sheetContext) => PveCard(
          children: [
            for (final command in [pveNewVm, pveNewContainer])
              PveEntryLine(
                entry: command,
                name: command.label,
                detail: command == pveNewVm
                    ? 'A whole machine, with its own system'
                    : 'A Linux system that shares the node\'s kernel',
              ),
          ],
        ),
      ),
    );
  }
}
