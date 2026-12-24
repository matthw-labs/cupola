import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Runs [verb] on a stack, asking first when it interrupts something.
///
/// One copy for the row, the stack's page and the Overview, so a command cannot
/// be described or guarded two ways.
Future<void> runStackCommand(
  BuildContext context,
  WidgetRef ref, {
  required ServiceKey service,
  required String hostId,
  required ManagedStack stack,
  required StackVerb verb,
}) async {
  // Before the question: the answer is for the manager the row came from.
  final client = ref.read(containerClientProvider(service));
  final connectionId = ref.read(activeInstanceProvider(service))?.id ?? '';
  if (!await _confirmed(
    context,
    stackConfirmation(
      service,
      stack,
      verb,
      host: _hostToName(ref, service, hostId),
    ),
  )) {
    return;
  }
  if (!context.mounted) return;
  await _run(
    context,
    ref,
    service: service,
    key: containerCommandKey(connectionId, hostId, stack.id),
    name: stack.name,
    words: verb.words,
    success: verb == StackVerb.update && updatesAfterAnswering(service)
        ? '${service.title} is updating ${stack.name}'
        : null,
    action: () => client.runStack(hostId, stack, verb),
  );
}

/// Runs [verb] on a container, asking first when it interrupts something.
Future<void> runContainerCommand(
  BuildContext context,
  WidgetRef ref, {
  required ServiceKey service,
  required String hostId,
  required ManagedContainer container,
  required ContainerVerb verb,
}) async {
  final client = ref.read(containerClientProvider(service));
  final connectionId = ref.read(activeInstanceProvider(service))?.id ?? '';
  if (!await _confirmed(
    context,
    containerConfirmation(
      service,
      container,
      verb,
      host: _hostToName(ref, service, hostId),
    ),
  )) {
    return;
  }
  if (!context.mounted) return;
  await _run(
    context,
    ref,
    service: service,
    key: containerCommandKey(connectionId, hostId, container.id),
    name: container.name,
    words: verb.words,
    action: () => client.followingUpdates(
      hostId,
      container.ref,
      (now) => client.runContainer(hostId, now, verb),
    ),
  );
}

/// The name of [hostId], null when it is the manager's only host and there is
/// nothing to tell it from.
String? _hostToName(WidgetRef ref, ServiceKey service, String hostId) {
  final hosts = ref.read(containerHostsProvider(service)).value ?? const [];
  return hosts.length < 2
      ? null
      : hosts.where((host) => host.id == hostId).firstOrNull?.name;
}

Future<bool> _confirmed(
  BuildContext context,
  CommandConfirmation? question,
) async {
  if (question == null) return true;
  final answer = await showAppConfirmDialog(
    context: context,
    title: question.title,
    message: question.message,
    confirmLabel: question.confirmLabel,
  );
  return answer.confirmed;
}

/// The mark on the row goes on inside the action, so a Retry marks it too. The
/// rooms are read again by [ContainerCommands.during]; what is left for here is
/// the Stack's card.
Future<void> _run(
  BuildContext context,
  WidgetRef ref, {
  required ServiceKey service,
  required String key,
  required String name,
  required CommandWords words,
  required Future<void> Function() action,
  String? success,
}) {
  final commands = ref.read(containerCommandsProvider(service).notifier);
  return runServiceAction(
    context,
    ref,
    action: () => commands.during(key, words.doing, action),
    successMessage: success ?? '${words.done} $name',
    failureMessage: '${words.failed} $name',
    invalidate: [containerCensusProvider, serviceKpiProvider(service)],
    refreshOnFailure: true,
  );
}
