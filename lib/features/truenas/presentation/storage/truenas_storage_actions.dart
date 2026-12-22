import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/truenas/presentation/storage/truenas_storage_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// The scrub actions the pool page and a disk's page both offer. One
/// definition, so the words and the confirmations cannot drift apart.

/// The one confirmation a scrub start asks, wherever it is started from:
/// the pool page, a disk page, a scrub row or a task sheet. Returns whether
/// the user confirmed (and the context is still mounted).
Future<bool> confirmStartScrub(BuildContext context, String poolName) async {
  final result = await showAppConfirmDialog(
    context: context,
    title: 'Start scrub?',
    message:
        'A scrub verifies all data in "$poolName". It can take hours and '
        'adds disk load, but is safe to run.',
    confirmLabel: 'Start scrub',
    enterConfirms: true,
    icon: Symbols.cleaning_services_rounded,
  );
  return result.confirmed && context.mounted;
}

/// Starts a scrub of [poolName] after the one confirmation a scrub asks.
Future<void> runPoolScrub(
  BuildContext context,
  WidgetRef ref,
  String poolName,
) async {
  if (!await confirmStartScrub(context, poolName)) return;
  if (!context.mounted) return;
  await runTrueNasAction(
    context,
    ref,
    action: () => ref.read(truenasStorageApiProvider).startScrub(poolName),
    successMessage: 'Scrub started on $poolName',
    failureMessage: 'Could not start scrub',
    invalidate: [truenasPoolProvider(poolName)],
  );
}

/// Pauses the running scrub of [poolName]. Starting it again with
/// [resumePoolScrub] starts the scrub again; it is not verified to pick up
/// where the pause left it.
Future<void> pausePoolScrub(
  BuildContext context,
  WidgetRef ref,
  String poolName,
) => runTrueNasAction(
  context,
  ref,
  action: () => ref.read(truenasStorageApiProvider).pauseScrub(poolName),
  successMessage: 'Scrub stopped on $poolName',
  failureMessage: 'Could not stop the scrub',
  invalidate: [truenasPoolProvider(poolName)],
);

/// Starts a paused scrub of [poolName] again. The words say only that: the
/// START call is not verified to resume from the paused place.
Future<void> resumePoolScrub(
  BuildContext context,
  WidgetRef ref,
  String poolName,
) => runTrueNasAction(
  context,
  ref,
  action: () => ref.read(truenasStorageApiProvider).resumeScrub(poolName),
  successMessage: 'Scrub started again on $poolName',
  failureMessage: 'Could not start the scrub again',
  invalidate: [truenasPoolProvider(poolName)],
);

/// Cancels the scrub of [poolName] after asking. A canceled scrub does not
/// resume: the next one starts from the beginning. Not red: a destructive
/// confirmation is never red (red means unreachable).
Future<void> cancelPoolScrub(
  BuildContext context,
  WidgetRef ref,
  String poolName,
) async {
  final result = await showAppConfirmDialog(
    context: context,
    title: 'Cancel the scrub of $poolName?',
    message: 'The next scrub starts from the beginning.',
    confirmLabel: 'Cancel scrub',
    cancelLabel: 'Keep scrubbing',
    icon: Symbols.stop_circle_rounded,
  );
  if (!result.confirmed || !context.mounted) return;
  await runTrueNasAction(
    context,
    ref,
    action: () => ref.read(truenasStorageApiProvider).stopScrub(poolName),
    successMessage: 'Scrub canceled on $poolName',
    failureMessage: 'Could not cancel the scrub',
    invalidate: [truenasPoolProvider(poolName)],
  );
}
