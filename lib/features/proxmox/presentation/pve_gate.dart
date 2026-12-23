import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/presentation/pve_allowance_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// What holds back a control that sends [verb] to [path] and needs [need], or
/// null when it may go.
PveHold? pveHoldFor(
  PveAccess access, {
  required String verb,
  required String path,
  PveNeed? need,
  Map<String, String?> scope = const {},
}) => access.hold(
  pveControlFor(verb, pvePlainPath(path)),
  pveNeedFor(need, scope),
);

PveHold? pveHoldForCommand(
  PveAccess access,
  PveCommand command,
  Map<String, String?> scope,
) => pveHoldFor(
  access,
  verb: command.verb,
  path: command.path,
  need: command.need,
  scope: scope,
);

/// A template with names that fit the rules of [pveControlFor]: a guest's
/// number is digits there.
String pvePlainPath(String path) => path
    .replaceAll('{kind}', 'qemu')
    .replaceAll('{vmid}', '1')
    .replaceAll(RegExp(r'\{[^}]+\}'), 'x');

extension PveGate on WidgetRef {
  /// Runs [then] when [hold] is null, and otherwise says what holds it back
  /// and where that changes.
  Future<void> throughPveGate(
    BuildContext context,
    PveHold? hold,
    VoidCallback then,
  ) async {
    if (hold == null) return then();
    await showPveHold(context, this, hold);
  }
}

/// Says which of the two locks is closed, and opens the page where it is.
Future<void> showPveHold(
  BuildContext context,
  WidgetRef ref,
  PveHold hold,
) async {
  final (title, message, verb) = switch (hold) {
    PveHeldByControl(:final needed) => (
      switch (ref.read(pveAccessProvider).control) {
        PveControl.look => 'Cupola only looks at this Proxmox',
        _ => 'Cupola stops at everyday commands here',
      },
      'This needs ${pveControlTitle(needed)}. You choose how far Cupola goes '
          'on this server, and its token still has the last word.',
      'Choose how far it goes',
    ),
    PveHeldByToken(:final need) => (
      'The token may not do this',
      'It needs ${need.words}. Proxmox gives it under Datacenter, '
          'Permissions, and what the token has now is one tap away.',
      'See what it may do',
    ),
  };
  final answer = await showAppConfirmDialog(
    context: context,
    title: title,
    message: message,
    confirmLabel: verb,
    cancelLabel: 'Not now',
    enterConfirms: true,
  );
  if (!answer.confirmed || !context.mounted) return;
  await pushPvePage<void>(
    context,
    (_) => PveAllowancePage(missing: hold is PveHeldByToken ? hold.need : null),
  );
}

/// The name of a level, inside a sentence.
String pveControlTitle(PveControl control) => switch (control) {
  PveControl.look => 'Look only',
  PveControl.operate => 'Everyday commands',
  PveControl.full => 'Full control',
};

/// Puts [text] on the clipboard and says so.
Future<void> copyForPve(
  BuildContext context,
  String text, {
  String said = 'Copied',
}) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) SnackBarHelper.info(context, said);
}
