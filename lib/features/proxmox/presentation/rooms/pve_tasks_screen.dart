import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/presentation/pages/pve_task_history_page.dart';
import 'package:cupola/features/proxmox/presentation/rooms/pve_room.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_task_tile.dart';

/// Which tasks the tab shows.
enum PveTaskFilter {
  all('All'),
  running('In progress'),
  failed('Failed');

  const PveTaskFilter(this.label);

  final String label;

  bool holds(PveTask task) => switch (this) {
    all => true,
    running => task.isRunning,
    failed => task.failed || task.hasWarnings,
  };
}

/// The Tasks tab: what the cluster is doing and what it did last, whoever asked
/// for it. The older ones are each node's own.
class PveTasksScreen extends ConsumerStatefulWidget {
  const PveTasksScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  ConsumerState<PveTasksScreen> createState() => _PveTasksScreenState();
}

class _PveTasksScreenState extends ConsumerState<PveTasksScreen> {
  var _filter = PveTaskFilter.all;

  @override
  Widget build(BuildContext context) => PveRoom(
    name: 'Proxmox tasks',
    topPadding: widget.topPadding,
    children: (context, ref, reading) {
      final running = reading.tasks.where((task) => task.isRunning).toList();
      final shown = reading.tasks.where(_filter.holds).toList();
      final ended = _filter == PveTaskFilter.all
          ? shown.where((task) => !task.isRunning).toList()
          : shown;
      return [
        const SizedBox(height: AppSpacing.m),
        SelectionPills<PveTaskFilter>(
          values: PveTaskFilter.values,
          selected: _filter,
          padding: EdgeInsets.zero,
          labelBuilder: (filter) => filter.label,
          countBuilder: (filter) => filter == PveTaskFilter.all
              ? null
              : '${reading.tasks.where(filter.holds).length}',
          onSelected: (filter) => setState(() => _filter = filter),
        ),
        if (_filter == PveTaskFilter.all && running.isNotEmpty) ...[
          const PveHeading('In progress'),
          _TaskCard(tasks: running, reading: reading),
        ],
        PveHeading(switch (_filter) {
          PveTaskFilter.all => 'Latest',
          PveTaskFilter.running => 'In progress',
          PveTaskFilter.failed => 'Failed or with warnings',
        }),
        if (ended.isEmpty)
          PveCard(
            children: [
              PveQuiet(switch (_filter) {
                PveTaskFilter.all => 'Nothing ran lately.',
                PveTaskFilter.running => 'Nothing is in progress.',
                PveTaskFilter.failed => 'None of the latest ones failed.',
              }),
            ],
          )
        else
          _TaskCard(tasks: ended, reading: reading),
        const PveHeading(
          'Older ones',
          note: 'Each node keeps its own, for months.',
        ),
        PveCard(
          children: [
            for (final node in reading.nodes)
              PveLine(
                title: node.name,
                onTap: () => pushPvePage<void>(
                  context,
                  (_) => PveTaskHistoryPage(node: node.name),
                ),
              ),
          ],
        ),
      ];
    },
  );
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.tasks, required this.reading});

  final List<PveTask> tasks;
  final PveReading reading;

  @override
  Widget build(BuildContext context) => PveCard(
    children: [
      for (final task in tasks)
        PveTaskLine(key: ValueKey(task.upid), task: task, reading: reading),
    ],
  );
}
