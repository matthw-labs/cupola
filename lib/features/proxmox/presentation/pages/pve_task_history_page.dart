import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_task_tile.dart';

/// Every task a node remembers, newest first, a page at a time: all of them, or
/// a guest's.
class PveTaskHistoryPage extends ConsumerStatefulWidget {
  const PveTaskHistoryPage({
    super.key,
    required this.node,
    this.vmid,
    this.subject,
  });

  final String node;

  /// Only what was done to this guest.
  final int? vmid;

  /// The guest's name.
  final String? subject;

  @override
  ConsumerState<PveTaskHistoryPage> createState() => _PveTaskHistoryPageState();
}

class _PveTaskHistoryPageState extends ConsumerState<PveTaskHistoryPage> {
  static const _step = 50;
  var _limit = _step;
  var _onlyFailed = false;

  /// What is on the page while an older stretch is read.
  List<PveTask>? _last;

  @override
  Widget build(BuildContext context) {
    final query = PveQuery('/nodes/${widget.node}/tasks', {
      'limit': '$_limit',
      'source': 'all',
      if (_onlyFailed) 'errors': '1',
      if (widget.vmid case final vmid?) 'vmid': '$vmid',
    });
    final read = ref.watch(pveReadProvider(query));
    final tasks = read.hasValue
        ? _last = [
            for (final row in mapRows(read.value)) ?PveTask.fromJson(row),
          ]
        : _last;
    final reading = ref.watch(pveReadingProvider).value;
    return PvePushedPage(
      title: 'Tasks',
      summary: Text(widget.subject ?? widget.node),
      onRefresh: () async => ref.invalidate(pveReadProvider(query)),
      children: (context) => [
        SelectionPills<bool>(
          values: const [false, true],
          selected: _onlyFailed,
          padding: EdgeInsets.zero,
          labelBuilder: (failed) => failed ? 'Failed' : 'All',
          onSelected: (failed) => setState(() {
            _onlyFailed = failed;
            _limit = _step;
            _last = null;
          }),
        ),
        const SizedBox(height: AppSpacing.l),
        if (read.hasError)
          PveFailure(
            error: read.error,
            consequence: tasks == null
                ? 'the tasks are not shown'
                : 'these are from the last read',
            onRetry: () => ref.invalidate(pveReadProvider(query)),
          ),
        if (tasks == null && !read.hasError)
          const ListRowsShimmer(count: 6)
        else if (tasks != null)
          PveCard(
            children: [
              if (tasks.isEmpty)
                PveQuiet(_onlyFailed ? 'None failed.' : 'Nothing ran here.'),
              for (final task in tasks)
                PveTaskLine(
                  key: ValueKey(task.upid),
                  task: task,
                  reading: reading,
                  pushed: true,
                ),
            ],
          ),
        // A page that came back full can have more behind it.
        if (tasks != null && tasks.length >= _limit)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.l),
            child: OutlinedButton(
              onPressed: () => setState(() => _limit += _step * 2),
              child: const Text('Show older tasks'),
            ),
          ),
      ],
    );
  }
}
