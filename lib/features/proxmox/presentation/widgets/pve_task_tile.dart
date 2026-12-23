import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_task_words.dart';
import 'package:cupola/features/proxmox/presentation/pve_task_page.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// The line under a task's name: when, where and by whom.
String pveTaskDetail(PveTask task, {required bool severalNodes}) =>
    joinDisplayParts([
      if (task.startedAt case final at?) formatRelativeDateTime(at),
      if (severalNodes) task.node,
      task.user,
      if (task.failed) task.outcome,
    ]);

/// One task as a line of a card.
class PveTaskLine extends ConsumerWidget {
  const PveTaskLine({
    super.key,
    required this.task,
    this.reading,
    this.pushed = false,
  });

  final PveTask task;
  final PveReading? reading;

  /// Whether the page it is on is itself pushed over the shell, so the task's
  /// opens over it rather than under.
  final bool pushed;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PveLine(
    title: pveTaskTitle(task, reading),
    detail: pveTaskDetail(task, severalNodes: (reading?.nodes.length ?? 0) > 1),
    tone: task.tone,
    state: pveTaskState(task),
    onTap: () => pushed
        ? pushPvePage<void>(context, (_) => PveTaskPage(task: task))
        : context.push(ServiceRoutes.proxmoxTask(task.upid)),
  );
}
