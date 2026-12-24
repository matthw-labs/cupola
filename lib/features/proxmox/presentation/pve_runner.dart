import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/platform/secure_clipboard.dart';
import 'package:cupola/core/platform/secure_screen.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/service_action.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/pve_form.dart';
import 'package:cupola/features/proxmox/presentation/pve_form_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_task_page.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Everything a write can have changed: the cluster and every open read of it.
List<ProviderOrFamily> get pveStale => [
  pveReadingProvider,
  pveGuestStatusProvider,
  pveReadProvider,
];

/// [text] with the names in braces taken from [scope].
String pveWords(String text, Map<String, String?> scope) =>
    text.replaceAllMapped(
      RegExp(r'\{([^}]+)\}'),
      (match) => scope[match.group(1)!] ?? match.group(0)!,
    );

/// Sends one write as [verb] says.
Future<Object?> pveSend(
  PveClient client,
  String verb,
  String path,
  Map<String, Object?> body,
) => switch (verb) {
  'POST' => client.post(path, body),
  'PUT' => client.put(path, body),
  'DELETE' => client.delete(path, body),
  _ => throw ArgumentError.value(verb, 'verb'),
};

/// Sends a write and stays with it as long as [follow] says: to its answer, to
/// the end of its task, or to the task's own page. Gives what the server
/// answered.
Future<Object?> pveCarry(
  PveClient client,
  PveFollow follow,
  Future<Object?> Function() send, {
  void Function(PveTask task)? onTask,
}) async {
  Object? answer;
  if (follow == PveFollow.wait) {
    await client.carryOut(() async => answer = await send());
    return answer;
  }
  answer = await send();
  if (follow == PveFollow.page && answer is String) {
    final task = PveTask.fromUpid(answer);
    if (task != null) onTask?.call(task);
  }
  return answer;
}

/// Runs [command] on what [scope] names: both locks first, then the question
/// it asks or its form, then the call, and what came of it.
///
/// [name] is the thing's own name, for the question. Gives whether it was
/// done.
Future<bool> runPveCommand(
  BuildContext context,
  WidgetRef ref,
  PveCommand command, {
  required PveScope scope,
  required String name,
  PveRow row = const {},
  String? key,
}) async {
  // The sentences say what the person sees; what is sent says what Proxmox
  // calls it, and an address in a set is not the name of the set.
  final said = {...scope, 'name': name};
  final names = {'name': name, ...scope};
  final hold = pveHoldForCommand(ref.read(pveAccessProvider), command, names);
  if (hold != null) {
    await showPveHold(context, ref, hold);
    return false;
  }

  if (command.form case final form?) {
    final done = await pushPvePage<bool>(
      context,
      (_) => PveFormPage(
        title: command.label,
        summary: name,
        form: form,
        row: command.held?.call(row) ?? const {},
        scope: names,
        mode: PveFormMode.command,
        submit: command.submit ?? command.label,
        doing: command.doing,
        warning: command.warning == null
            ? null
            : pveWords(command.warning!, said),
        care: command.care,
        careName: name,
        path: command.path,
        verb: command.verb,
        fixed: command.body,
        follow: command.follow,
        done: command.done == null ? null : pveWords(command.done!, said),
      ),
    );
    return done ?? false;
  }

  final picked = await _ask(context, command, name: name, names: said);
  if (picked == null || !context.mounted) return false;

  final path = pvePath(command.path, names);
  if (path == null) {
    throw StateError('${command.label} is missing a name of ${command.path}');
  }
  final body = pveBodyFor(command.path, {
    ...pveFilled(command.body, names),
    for (final MapEntry(:key, :value) in picked.entries)
      if (value) key: true,
  });
  final client = ref.read(pveClientProvider);
  final commands = ref.read(pveCommandsProvider.notifier);
  final host = Navigator.of(context, rootNavigator: true);
  Object? answer;
  final ran = await runServiceAction(
    context,
    ref,
    action: () => commands.during(
      pveCommandKey(ref.read(pveConnectionIdProvider), key ?? path),
      command.doing ?? 'Working',
      () async {
        answer = await pveCarry(
          client,
          command.follow,
          () => pveSend(client, command.verb, path, body),
          onTask: (task) => host.push(
            MaterialPageRoute<void>(builder: (_) => PveTaskPage(task: task)),
          ),
        );
      },
    ),
    successMessage:
        command.follow == PveFollow.page ||
            pveGivesSecret(command.verb, command.path)
        ? null
        : pveWords(command.done ?? 'Done', said),
    failureMessage: 'Could not ${_lowerFirst(command.label)}',
    invalidate: pveStale,
    refreshOnFailure: true,
  );
  if (ran && context.mounted && pveGivesSecret(command.verb, command.path)) {
    final secret = pveSecretOf(answer);
    if (secret != null) await showPveSecret(context, secret);
  }
  return ran;
}

/// What the person answered: the switches they set, or null when they did not
/// go on.
Future<Map<String, bool>?> _ask(
  BuildContext context,
  PveCommand command, {
  required String name,
  required Map<String, String?> names,
}) async {
  if (command.care == PveCare.none) return const {};
  final label = command.submit ?? command.label;
  final message = pveWords(command.warning ?? '', names);
  var picked = const <String, bool>{};
  if (command.care == PveCare.ask || command.options.isNotEmpty) {
    final answer = await showAppConfirmDialog(
      context: context,
      title: '$label?',
      message: command.care == PveCare.typed ? null : message,
      note: name,
      confirmLabel: command.care == PveCare.typed ? 'Go on' : label,
      options: [
        for (final option in command.options)
          AppConfirmOption(
            key: option.parameter,
            label: option.label,
            subtitle: option.detail,
            initialValue: option.on,
          ),
      ],
    );
    if (!answer.confirmed) return null;
    picked = answer.options;
  }
  if (command.care == PveCare.typed) {
    if (!context.mounted) return null;
    final sure = await showAppTypedConfirmDialog(
      context,
      title: '$label?',
      message: '$message Type $name to go on.',
      phrase: name,
      confirmLabel: label,
    );
    if (!sure) return null;
  }
  return picked;
}

String _lowerFirst(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);

/// Whether a write to [path] answers with a token's secret, which Proxmox
/// shows one time only.
bool pveGivesSecret(String verb, String path) =>
    verb != 'DELETE' && path.contains('/token/');

/// The secret in such an answer.
String? pveSecretOf(Object? answer) =>
    stringOrNull(mapOrNull(answer)?['value']);

/// How long a copied secret may stay on the clipboard, where the system can
/// take it off by itself.
const _secretStays = Duration(minutes: 1);

Future<void> _copySecret(BuildContext context, String secret) async {
  final kept = await SecureClipboard.copySecret(
    secret,
    expiresIn: _secretStays,
  );
  if (!context.mounted) return;
  if (kept) {
    SnackBarHelper.info(context, 'Secret copied');
  } else {
    await copyForPve(context, secret, said: 'Secret copied');
  }
}

/// Shows a token's secret, the one time it can be seen.
Future<void> showPveSecret(BuildContext context, String secret) =>
    AppBottomSheet.show<void>(
      context: context,
      title: 'The token\'s secret',
      accent: ServiceKey.proxmox.accent,
      showClose: true,
      isDismissible: false,
      enableDrag: false,
      builder: (sheetContext) => SecureScreen(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Proxmox shows it this one time. Cupola does not keep it.',
            ),
            const SizedBox(height: AppSpacing.l),
            SelectableText(
              secret,
              style: Theme.of(sheetContext).textTheme.bodyLarge!.mono,
            ),
            const SizedBox(height: AppSpacing.gutter),
            FilledButton(
              onPressed: () => _copySecret(sheetContext, secret),
              child: const Text('Copy secret'),
            ),
          ],
        ),
      ),
    );

/// The commands of a row or a page, in a menu, each with its own two locks: a
/// command that is held back is listed too, and says why when it is tapped.
class PveCommandMenu extends ConsumerWidget {
  const PveCommandMenu({
    super.key,
    required this.commands,
    required this.scope,
    required this.name,
    this.row = const {},
    this.commandKey,
    this.onDone,
  });

  final List<PveCommand> commands;
  final PveScope scope;
  final String name;
  final PveRow row;

  /// What the thing is called among the commands under way.
  final String? commandKey;

  /// After a command that was carried out.
  final void Function(PveCommand command)? onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offered = [
      for (final command in commands)
        if (command.isFor(row)) command,
    ];
    if (offered.isEmpty) return const SizedBox.shrink();
    final access = ref.watch(pveAccessProvider);
    return PopupMenuButton<PveCommand>(
      tooltip: 'More for $name',
      onSelected: (command) async {
        final ran = await runPveCommand(
          context,
          ref,
          command,
          scope: scope,
          name: name,
          row: row,
          key: commandKey,
        );
        if (ran) onDone?.call(command);
      },
      itemBuilder: (context) => [
        for (final command in offered)
          PopupMenuItem(
            value: command,
            child: PveCommandLabel(
              command.label,
              hold: pveHoldForCommand(access, command, scope),
            ),
          ),
      ],
    );
  }
}

/// A command's words, dimmed while something holds it back.
class PveCommandLabel extends StatelessWidget {
  const PveCommandLabel(this.label, {super.key, this.hold});

  final String label;
  final PveHold? hold;

  @override
  Widget build(BuildContext context) => Text(
    label,
    semanticsLabel: hold == null ? null : '$label, not allowed yet',
    style: hold == null
        ? null
        : TextStyle(color: CupolaThemeColors.of(context).dimText),
  );
}

/// Says that a save was taken, and [after] when something more has to happen
/// for it to count.
void sayPveSaved(BuildContext context, String saved, String? after) =>
    after == null
    ? SnackBarHelper.success(context, saved)
    : SnackBarHelper.info(context, after);
