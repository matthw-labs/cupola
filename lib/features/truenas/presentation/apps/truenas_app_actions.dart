import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

enum AppAction { start, stop, upgrade, delete }

/// The question an app action asks before it runs, or null for one that runs
/// at once. One definition for the list, the detail page and the catalog's
/// scene, so the words cannot drift apart.
({String title, String message, String confirmLabel})? appActionQuestion(
  AppAction action,
  String title,
) => switch (action) {
  AppAction.start => null,
  AppAction.stop => (
    title: 'Stop $title?',
    message: 'It stops serving until you start it again.',
    confirmLabel: 'Stop app',
  ),
  AppAction.upgrade => (
    title: 'Upgrade $title?',
    message:
        'It restarts on the new version for a moment. Its data stays where it is.',
    confirmLabel: 'Upgrade app',
  ),
  AppAction.delete => (
    title: 'Delete $title?',
    message:
        'This removes the app and its Docker volumes, and cannot be undone. '
        'Folders it uses on your pools stay there.',
    confirmLabel: 'Delete app',
  ),
};

/// The question a rollback asks before it runs. Neutral in style, like the
/// other confirmations: going back is not a fault, and the data stays.
({String title, String message, String confirmLabel}) appRollbackQuestion(
  String appTitle,
  String version,
) => (
  title: 'Go back to package $version?',
  message:
      '$appTitle stops, goes back to package $version and starts again. Its data stays as it is.',
  confirmLabel: 'Go back',
);

/// Upgrades every app that has an update available, one after another, then
/// reports a combined outcome. No-op (with a friendly note) when everything is
/// already up to date.
Future<void> updateAllApps(
  BuildContext context,
  WidgetRef ref, {
  required List<TrueNasApp> apps,
}) async {
  final upgradable = apps.where((a) => a.upgradeAvailable).toList();
  if (upgradable.isEmpty) {
    SnackBarHelper.success(context, 'All apps are up to date');
    return;
  }

  final plural = upgradable.length > 1 ? 's' : '';
  final result = await showAppConfirmDialog(
    context: context,
    title: 'Update ${upgradable.length} app$plural?',
    message: upgradable.map((a) => a.title).join(', '),
    confirmLabel: 'Update all',
    enterConfirms: true,
  );
  if (!result.confirmed || !context.mounted) return;

  final api = ref.read(truenasAppsApiProvider);
  final failures = <String>[];
  for (final app in upgradable) {
    try {
      await api.upgrade(app.name);
    } catch (_) {
      failures.add(app.title);
    }
  }

  ref.invalidate(truenasAppsProvider);
  if (!context.mounted) return;
  if (failures.isEmpty) {
    SnackBarHelper.success(context, 'Updated ${upgradable.length} app$plural');
  } else {
    SnackBarHelper.error(context, 'Could not update: ${failures.join(', ')}');
  }
}

/// Runs an app lifecycle action, confirming destructive ones. Returns true on
/// success (callers pop the detail screen after a delete).
Future<bool> appLifecycleAction(
  BuildContext context,
  WidgetRef ref, {
  required TrueNasApp app,
  required AppAction action,
}) async {
  final api = ref.read(truenasAppsApiProvider);

  // Stop and upgrade interrupt the app and delete takes its data: each asks
  // first, Cancel being the safe default. Start interrupts nothing: one tap.
  final question = appActionQuestion(action, app.title);
  if (question != null) {
    final result = await showAppConfirmDialog(
      context: context,
      title: question.title,
      message: question.message,
      confirmLabel: question.confirmLabel,
    );
    if (!result.confirmed || !context.mounted) return false;
  }

  Future<void> call() {
    switch (action) {
      case AppAction.start:
        return api.start(app.name);
      case AppAction.stop:
        return api.stop(app.name);
      case AppAction.upgrade:
        return api.upgrade(app.name);
      case AppAction.delete:
        return api.delete(app.name);
    }
  }

  const verbs = {
    AppAction.start: 'start',
    AppAction.stop: 'stop',
    AppAction.upgrade: 'upgrade',
    AppAction.delete: 'delete',
  };
  const messages = {
    AppAction.start: 'Starting',
    AppAction.stop: 'Stopping',
    AppAction.upgrade: 'Upgrading',
    AppAction.delete: 'Deleting',
  };

  return runTrueNasAction(
    context,
    ref,
    action: call,
    successMessage: '${messages[action]} ${app.title}',
    failureMessage: 'Could not ${verbs[action]} ${app.title}',
    invalidate: [
      truenasAppsProvider,
      truenasAppProvider(app.name),
      // An upgrade changes the version, so the rollback shelf and the
      // update summary read before it are stale, as after a rollback.
      if (action == AppAction.upgrade) ...[
        truenasAppRollbackVersionsProvider(app.name),
        truenasAppUpgradeSummaryProvider(app.name),
      ],
    ],
  );
}

/// Goes back to an earlier [version] of [app], behind its question. The job
/// keeps the app's data (`app.rollback` with `rollback_snapshot: false`, see
/// `TrueNasAppsApi.rollback`). Returns true when the rollback finished.
Future<bool> appRollbackAction(
  BuildContext context,
  WidgetRef ref, {
  required TrueNasApp app,
  required String version,
}) async {
  final question = appRollbackQuestion(app.title, version);
  final result = await showAppConfirmDialog(
    context: context,
    title: question.title,
    message: question.message,
    confirmLabel: question.confirmLabel,
  );
  if (!result.confirmed || !context.mounted) return false;

  final api = ref.read(truenasAppsApiProvider);
  return runTrueNasAction(
    context,
    ref,
    action: () => api.rollback(app.name, version),
    successMessage: 'Going back to package $version',
    failureMessage: 'Could not go back to package $version',
    invalidate: [
      truenasAppsProvider,
      truenasAppProvider(app.name),
      truenasAppRollbackVersionsProvider(app.name),
      truenasAppUpgradeSummaryProvider(app.name),
    ],
  );
}
