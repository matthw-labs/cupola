import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/widgets/app_dialog.dart';

/// The two questions an instance's Stop and Restart ask before they run.
///
/// One definition for every server whose instances can be stopped or restarted
/// (TrueNAS's VMs and containers, Unraid's VMs): the same action has to ask the
/// same question on both, or the second server teaches the user to read past it.
///
/// Both interrupt whatever runs inside the instance, so both ask, and Cancel is
/// the safe default. Starting is one tap: it interrupts nothing. Neither is red:
/// red means the host did not answer, and a stop somebody chose is not damage.
Future<bool> confirmInstanceStopOrRestart(
  BuildContext context, {
  required String name,
  required bool restart,
  bool turnsOff = false,
}) async {
  final result = restart
      ? await showAppConfirmDialog(
          context: context,
          title: 'Restart $name?',
          message:
              'It goes down and comes back up. Anything running inside it '
              'stops for a moment.'
              '${turnsOff ? ' If it does not shut down in time, it is turned '
                        'off.' : ''}',
          confirmLabel: 'Restart instance',
        )
      : await showAppConfirmDialog(
          context: context,
          title: 'Stop $name?',
          message: 'It stops running until you start it again.',
          confirmLabel: 'Stop instance',
        );
  return result.confirmed;
}
