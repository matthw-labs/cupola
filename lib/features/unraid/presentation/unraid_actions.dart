/// Every write Unraid's tabs make: a container's start and stop, a parity
/// check's four verbs, and archiving a notification (one, or all).
///
/// One definition per write, so the words a list, a row and the catalog's
/// scene draw cannot drift apart. The screens call these; nothing here draws.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/capability/capability_copy.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/presentation/unraid_capability.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

/// The question a container's start or stop asks before it runs, or null for
/// one that runs at once.
///
/// The same words TrueNAS's apps ask with (`appActionQuestion`), with the
/// container's own name: a start interrupts nothing and is one tap, a stop says
/// what it does before it does it. One definition for the row and for the
/// catalog's scene, so the two cannot drift.
({String title, String message, String confirmLabel})? unraidContainerQuestion(
  UnraidDockerAction action,
  String name,
) => switch (action) {
  UnraidDockerAction.start => null,
  UnraidDockerAction.stop => (
    title: 'Stop $name?',
    message: 'It stops serving until you start it again.',
    confirmLabel: 'Stop container',
  ),
};

/// The verb as a user would name it, rather than as GraphQL spells it.
String unraidContainerVerb(UnraidDockerAction action) => switch (action) {
  UnraidDockerAction.start => 'start',
  UnraidDockerAction.stop => 'stop',
};

/// Starts or stops [container], asking first where the action asks.
///
/// The row is redrawn from **the mutation's reply**, which is the container as
/// the server now holds it. A failure whose outcome is unknown (a timeout after
/// the request went out, a 5xx, an unreadable reply) reads the list back before
/// the control is offered again: the services take no idempotency key, so the
/// only safe answer is what the server holds now.
Future<void> runUnraidContainerAction(
  BuildContext context,
  WidgetRef ref, {
  required UnraidDockerContainer container,
  required UnraidDockerAction action,
  required String connectionId,
}) async {
  // The scope is gated at the tap (`CapabilityGatedAction.icon`), before the
  // confirmation is ever drawn.
  final question = unraidContainerQuestion(action, container.name);
  if (question != null) {
    final result = await showAppConfirmDialog(
      context: context,
      title: question.title,
      message: question.message,
      confirmLabel: question.confirmLabel,
    );
    if (!result.confirmed || !context.mounted) return;
  }

  try {
    final reply = await ref
        .read(unraidClientProvider)
        .runContainerAction(container.id, action);
    ref.read(unraidDockerProvider.notifier).replace(reply);
  } catch (error) {
    if (!context.mounted) return;
    // A `FORBIDDEN` is the key answering the question the probe asked: it marks
    // the connection read-only and says so, rather than reading as a failure.
    if (reportCapabilityRefusal(
      context,
      ref,
      CapabilityTarget(connectionId: connectionId, copy: unraidDockerCopy),
      error,
    )) {
      return;
    }
    if (writeMayHaveLanded(error)) {
      await readBackUnraidContainers(ref);
      if (!context.mounted) return;
    }
    SnackBarHelper.error(
      context,
      'Could not ${unraidContainerVerb(action)} ${container.name}. '
      '${writeFailureReason(ServiceKey.unraid, error)}',
      cause: error,
    );
  }
}

/// Re-reads the container list and waits for the answer, so the rows say what
/// the server holds before the user is offered the write again. A read that
/// fails is the section's own error state to report, not this one's.
Future<void> readBackUnraidContainers(WidgetRef ref) async {
  ref.invalidate(unraidDockerProvider);
  try {
    await ref.read(unraidDockerProvider.future);
  } on Object {
    // The section draws its own failure; the write is over.
  }
}

/// The parity check's four verbs, after the question each one asks.
///
/// Start asks, with one switch: whether the check writes what it can repair
/// back to parity, off by default because a check that only reads is the
/// reversible choice. Cancel asks, because a canceled check starts over. Pause
/// and Resume ask nothing: both keep the progress the check has made.
Future<void> runUnraidParityAction(
  BuildContext context,
  WidgetRef ref, {
  required UnraidParityAction action,
  required String connectionId,
}) async {
  var correct = false;
  switch (action) {
    case UnraidParityAction.start:
      final result = await showAppConfirmDialog(
        context: context,
        title: 'Start a parity check?',
        message:
            'A parity check reads every disk and compares them against '
            'parity. It can take hours and adds disk load, but is safe to run.',
        confirmLabel: 'Start check',
        confirmLabelFor: (checked) =>
            checked('correct') ? 'Start check and correct' : 'Start check',
        options: const [
          AppConfirmOption(
            key: 'correct',
            label: 'Write corrections to parity',
            subtitle:
                'On, each block parity can rebuild is repaired as it is '
                'found. Off, the check only reports what it found.',
          ),
        ],
        icon: Icons.fact_check_outlined,
      );
      if (!result.confirmed || !context.mounted) return;
      correct = result.option('correct');
      break;
    case UnraidParityAction.cancel:
      final result = await showAppConfirmDialog(
        context: context,
        title: 'Cancel the parity check?',
        message: 'The next check starts from the beginning.',
        confirmLabel: 'Cancel check',
        cancelLabel: 'Keep checking',
        icon: Icons.stop_circle_outlined,
      );
      if (!result.confirmed || !context.mounted) return;
      break;
    case UnraidParityAction.pause:
    case UnraidParityAction.resume:
      break;
  }

  try {
    await ref
        .read(unraidClientProvider)
        .runParityAction(action, correct: correct);
    ref.invalidate(unraidArrayProvider);
  } catch (error) {
    if (!context.mounted) return;
    if (reportCapabilityRefusal(
      context,
      ref,
      CapabilityTarget(connectionId: connectionId, copy: unraidArrayCopy),
      error,
    )) {
      return;
    }
    if (writeMayHaveLanded(error)) {
      // The check may have started, paused or stopped: read the array so the
      // card says which, before the verb is offered again.
      await readBackUnraidArray(ref);
      if (!context.mounted) return;
    }
    SnackBarHelper.error(
      context,
      '${unraidParityFailure(action)} '
      '${writeFailureReason(ServiceKey.unraid, error)}',
      cause: error,
    );
  }
}

/// The sentence a parity write that failed leads with: the cause follows it
/// (`writeFailureReason`), because a failure states the cause once and leads
/// with its remedy.
String unraidParityFailure(UnraidParityAction action) => switch (action) {
  UnraidParityAction.start => 'Could not start the parity check.',
  UnraidParityAction.pause => 'Could not pause the parity check.',
  UnraidParityAction.resume => 'Could not resume the parity check.',
  UnraidParityAction.cancel => 'Could not cancel the parity check.',
};

/// Re-reads the array and waits for the answer. See [readBackUnraidContainers].
Future<void> readBackUnraidArray(WidgetRef ref) async {
  ref.invalidate(unraidArrayProvider);
  try {
    await ref.read(unraidArrayProvider.future);
  } on Object {
    // The section draws its own failure; the write is over.
  }
}

/// Archives one notification, then re-reads both lists: archiving moves it from
/// the unread list to the archived one, so the two are one change.
Future<void> archiveUnraidNotification(
  BuildContext context,
  WidgetRef ref, {
  required UnraidNotification notification,
  required String connectionId,
}) async {
  try {
    await ref.read(unraidClientProvider).archiveNotification(notification.id);
    _readNotificationsBack(ref);
  } catch (error) {
    if (!context.mounted) return;
    if (reportCapabilityRefusal(
      context,
      ref,
      CapabilityTarget(
        connectionId: connectionId,
        copy: unraidNotificationsCopy,
      ),
      error,
    )) {
      return;
    }
    if (writeMayHaveLanded(error)) {
      await readBackUnraidNotifications(ref);
      if (!context.mounted) return;
    }
    SnackBarHelper.error(
      context,
      'Could not archive this notification. '
      '${writeFailureReason(ServiceKey.unraid, error)}',
      cause: error,
    );
  }
}

/// Archives every notification Unraid holds, after asking.
///
/// The mutation takes an importance it may leave out, and this leaves it out:
/// "Archive all" means all of them, not one band of them.
Future<void> archiveAllUnraidNotifications(
  BuildContext context,
  WidgetRef ref, {
  required String connectionId,
}) async {
  final host =
      ref.read(serviceSummaryProvider(ServiceKey.unraid)).asData?.value.host ??
      'this Unraid host';
  final result = await showAppConfirmDialog(
    context: context,
    title: 'Archive all notifications?',
    message:
        'Every unread notification on $host moves to the archive. Unraid '
        'keeps them there.',
    confirmLabel: 'Archive all',
    icon: Icons.archive_outlined,
  );
  if (!result.confirmed || !context.mounted) return;

  try {
    await ref.read(unraidClientProvider).archiveAllNotifications();
    _readNotificationsBack(ref);
  } catch (error) {
    if (!context.mounted) return;
    if (reportCapabilityRefusal(
      context,
      ref,
      CapabilityTarget(
        connectionId: connectionId,
        copy: unraidNotificationsCopy,
      ),
      error,
    )) {
      return;
    }
    if (writeMayHaveLanded(error)) {
      await readBackUnraidNotifications(ref);
      if (!context.mounted) return;
    }
    SnackBarHelper.error(
      context,
      'Could not archive the notifications. '
      '${writeFailureReason(ServiceKey.unraid, error)}',
      cause: error,
    );
  }
}

void _readNotificationsBack(WidgetRef ref) {
  ref.invalidate(unraidNotificationsProvider);
  ref.invalidate(unraidArchivedNotificationsProvider);
}

/// Re-reads both notification lists and waits for the unread one. See
/// [readBackUnraidContainers].
Future<void> readBackUnraidNotifications(WidgetRef ref) async {
  _readNotificationsBack(ref);
  try {
    await ref.read(unraidNotificationsProvider.future);
  } on Object {
    // The section draws its own failure; the write is over.
  }
}
