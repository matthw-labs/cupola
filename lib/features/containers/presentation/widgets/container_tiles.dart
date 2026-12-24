import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/container_actions.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/containers/presentation/widgets/container_glyphs.dart';
import 'package:cupola/features/containers/presentation/widgets/container_record_tile.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The word of the command under way on [id], or null. Watched by the row it
/// belongs to alone, so a command redraws one row.
String? watchCommandUnderWay(
  WidgetRef ref,
  ServiceKey service,
  String hostId,
  String id,
) {
  final key = containerCommandKey(
    ref.watch(
      activeInstanceProvider(service).select((instance) => instance?.id ?? ''),
    ),
    hostId,
    id,
  );
  return ref.watch(
    containerCommandsProvider(service).select((commands) => commands[key]),
  );
}

/// A stack in the Stacks list. Its button is the one command most asked for:
/// start what is down, stop what is up. The rest are on its page.
class StackTile extends ConsumerWidget {
  const StackTile({
    super.key,
    required this.service,
    required this.hostId,
    required this.stack,
  });

  final ServiceKey service;
  final String hostId;
  final ManagedStack stack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offered = stack.offeredVerbs;
    final verb = offered.contains(StackVerb.stop)
        ? StackVerb.stop
        : offered.contains(StackVerb.start)
        ? StackVerb.start
        : null;
    return ContainerRecordTile(
      icon: stackGlyph,
      tone: stack.tone,
      title: stack.name,
      detail: stack.summary,
      updateAvailable: stack.updateAvailable,
      underway: watchCommandUnderWay(ref, service, hostId, stack.id),
      hint: 'opens ${stack.name}',
      onTap: () =>
          context.push(ServiceRoutes.containerStack(service, stack.id)),
      command: verb == null
          ? null
          : ContainerRowCommand(
              icon: rowCommandGlyph(starts: verb == StackVerb.start),
              tooltip: '${verb.words.label} ${stack.name}',
              starts: verb == StackVerb.start,
              onPressed: () => runStackCommand(
                context,
                ref,
                service: service,
                hostId: hostId,
                stack: stack,
                verb: verb,
              ),
            ),
    );
  }
}

/// A container in the Containers list and, [inStacks], on its stack's page: its
/// own page opens in the tab it was tapped in, so Back returns there.
class ContainerTile extends ConsumerWidget {
  const ContainerTile({
    super.key,
    required this.service,
    required this.hostId,
    required this.container,
    this.stackId,
    this.inStacks = false,
  });

  final ServiceKey service;
  final String hostId;
  final ManagedContainer container;

  /// Its stack, when known: a command on the whole stack holds its rows too.
  final String? stackId;

  final bool inStacks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final verb = container.offeredVerbs.firstOrNull;
    final stackId = this.stackId;
    return ContainerRecordTile(
      icon: containerGlyph(container.condition),
      tone: container.tone,
      title: container.name,
      detail: container.summary,
      updateAvailable: container.updateAvailable,
      underway:
          watchCommandUnderWay(ref, service, hostId, container.id) ??
          (stackId == null
              ? null
              : watchCommandUnderWay(ref, service, hostId, stackId)),
      hint: 'opens ${container.name}',
      onTap: () => context.push(
        ServiceRoutes.managedContainer(
          service,
          container.name,
          inStacks: inStacks,
        ),
      ),
      command: verb == null
          ? null
          : ContainerRowCommand(
              icon: rowCommandGlyph(starts: verb == ContainerVerb.start),
              tooltip: '${verb.words.label} ${container.name}',
              starts: verb == ContainerVerb.start,
              onPressed: () => runContainerCommand(
                context,
                ref,
                service: service,
                hostId: hostId,
                container: container,
                verb: verb,
              ),
            ),
    );
  }
}
