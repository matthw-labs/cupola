import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/platform/secure_screen.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/data/pve_command_fate.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_collection.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_guest_specs.dart';
import 'package:cupola/features/proxmox/domain/specs/pve_reports.dart';
import 'package:cupola/features/proxmox/presentation/pve_collection_page.dart';
import 'package:cupola/features/proxmox/presentation/pve_entries.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_guest_commands.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// What the guest agent of a VM says and can do.
class PveAgentPage extends StatelessWidget {
  const PveAgentPage({super.key, required this.guest});

  final PveGuest guest;

  @override
  Widget build(BuildContext context) => PvePushedPage(
    title: 'Inside the VM',
    summary: Text(guest.name),
    children: (context) => [
      const Text(
        'Asked of the QEMU guest agent, which has to be installed in the '
        'system and turned on in Options.',
      ),
      const SizedBox(height: AppSpacing.l),
      PveCard(
        children: [
          PveLine(
            title: 'Run a command',
            detail: 'A program inside it, and what it writes',
            onTap: () => pushPvePage<void>(
              context,
              (_) => PveAgentCommandPage(guest: guest),
            ),
          ),
          PveLine(
            title: 'Read a file',
            detail: 'Up to 16\u00A0MB, as text',
            onTap: () => pushPvePage<void>(
              context,
              (_) => PveAgentFilePage(guest: guest),
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.m),
      PveAreas(
        areas: [
          PveArea('What it says', pveAgentReports),
          PveArea('What it can do', [...pveAgentCommands, pveAgentWriteFile]),
        ],
        scope: pveGuestScope(guest.ref),
        name: guest.name,
      ),
    ],
  );
}

/// Asks something of a machine and shows its answer: one line to type, one
/// button, and what came back under it. The answers go with the page.
class _AskPage extends ConsumerStatefulWidget {
  const _AskPage({
    required this.title,
    required this.summary,
    required this.about,
    required this.label,
    required this.hint,
    required this.button,
    required this.hold,
    required this.ask,
    required this.consequence,
    this.unsure,
  });

  final String title;
  final String summary;
  final String about;
  final String label;
  final String hint;
  final String button;
  final PveHold? Function(PveAccess access) hold;

  /// Gives the text to show and a word for how it ended.
  final Future<(String text, String? ending)> Function(
    PveClient client,
    String typed,
  )
  ask;

  /// What is missing when it fails: `the command was not run`.
  final String consequence;

  /// What to do before asking again, when it may have been carried out
  /// already: `Check in the VM before you run it again.` Null for a question
  /// that changes nothing, which can always be asked again.
  final String? unsure;

  @override
  ConsumerState<_AskPage> createState() => _AskPageState();
}

class _AskPageState extends ConsumerState<_AskPage> {
  final _typed = TextEditingController();
  var _busy = false;
  String? _asked;
  (String, String?)? _answer;
  Object? _failure;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final typed = _typed.text.trim();
    if (typed.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _asked = typed;
      _answer = null;
      _failure = null;
    });
    (String, String?)? answer;
    Object? failure;
    try {
      answer = await widget.ask(ref.read(pveClientProvider), typed);
    } on Exception catch (error) {
      failure = error;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _answer = answer;
      _failure = failure;
    });
  }

  /// A command that may have run is never offered again as if it had not.
  Widget _failed(Object failure) {
    final unsure = widget.unsure;
    final fate = unsure == null
        ? PveCommandFate.notRun
        : pveCommandFate(failure);
    final cause = failure is PveCommandUnfollowed ? failure.cause : failure;
    final said = describeFailureOf(ServiceKey.proxmox, cause).headline;
    return switch (fate) {
      PveCommandFate.notRun => PveFailure(
        error: failure,
        consequence: widget.consequence,
        onRetry: _ask,
      ),
      PveCommandFate.unknown => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.l),
        child: NoticeLine(
          tone: StatusTone.warning,
          title: 'The command may have run',
          sentence: '$said. $unsure',
        ),
      ),
      PveCommandFate.started => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.l),
        child: NoticeLine(
          tone: StatusTone.warning,
          title: 'The command started',
          sentence:
              '$said, so how it ended is not known. It is process '
              '${(failure as PveCommandUnfollowed).pid} in the VM.',
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final hold = widget.hold(ref.watch(pveAccessProvider));
    return SecureScreen(
      child: PvePushedPage(
        title: widget.title,
        summary: Text(widget.summary),
        children: (context) => [
          Text(widget.about),
          const SizedBox(height: AppSpacing.l),
          TextField(
            controller: _typed,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.go,
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint,
            ),
            onSubmitted: (_) =>
                unawaited(ref.throughPveGate(context, hold, _ask)),
          ),
          const SizedBox(height: AppSpacing.l),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: PveActionButton(
              label: widget.button,
              waiting: _busy,
              hold: hold,
              onPressed: _ask,
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: AppSpacing.l),
            const LinearProgressIndicator(),
          ],
          if (_failure case final failure?) _failed(failure),
          if (_answer case (final text, final ending)) ...[
            PveHeading(
              _asked!,
              note: ending,
              action: text.isEmpty
                  ? null
                  : TextButton(
                      onPressed: () => copyForPve(context, text),
                      child: const Text('Copy all'),
                    ),
            ),
            PveCard(
              padded: true,
              children: [
                if (text.isEmpty)
                  const Text('It wrote nothing.')
                else
                  PveMachineText(text),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

const _unrestricted = 'VM.GuestAgent.Unrestricted';

/// A program run inside a VM by its agent, as the agent's own user.
class PveAgentCommandPage extends StatelessWidget {
  const PveAgentCommandPage({super.key, required this.guest});

  final PveGuest guest;

  /// How long the page waits for the program to end.
  static const _patience = Duration(minutes: 2);

  @override
  Widget build(BuildContext context) => _AskPage(
    title: 'Run a command',
    summary: guest.name,
    about:
        'It runs as the agent does: as root on Linux, as the system on '
        'Windows. There is no terminal, so nothing can be answered.',
    label: 'Command',
    hint: 'systemctl status nginx',
    button: 'Run command',
    consequence: 'the command did not run',
    unsure: 'Check in the VM before you run it again.',
    hold: (access) => pveHoldFor(
      access,
      verb: 'POST',
      path: '${guest.ref.path}/agent/exec',
      need: PveNeed([guest.ref.aclPath], const [_unrestricted]),
    ),
    ask: (client, typed) async {
      final started = mapOrNull(
        await client.post('${guest.ref.path}/agent/exec', {
          'command': pveArguments(typed),
        }),
      );
      final pid = intOrNull(started?['pid']);
      if (pid == null) return ('', 'It started, and its output is not known');
      final until = DateTime.now().add(_patience);
      while (DateTime.now().isBefore(until)) {
        final Map<String, dynamic>? now;
        try {
          now = mapOrNull(
            await client.read(
              '${guest.ref.path}/agent/exec-status',
              query: {'pid': pid},
            ),
          );
        } on Exception catch (error) {
          throw PveCommandUnfollowed(pid, error);
        }
        if (now != null && pveOn(now['exited'])) {
          final code = intOrNull(now['exitcode']);
          return (
            [
              ?stringOrNull(now['out-data']),
              ?stringOrNull(now['err-data']),
            ].join('\n').trimRight(),
            [
              switch (code) {
                0 => 'It ended well',
                final code? => 'It ended with $code',
                null => 'It was stopped',
              },
              if (pveOn(now['out-truncated']) || pveOn(now['err-truncated']))
                'and wrote more than fits here',
            ].join(' '),
          );
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      return ('', 'It is still running in the VM, as process $pid');
    },
  );
}

/// [line] as the words of a command: a space parts them, quotes keep it.
///
/// The agent runs a program with its words, not a line of a shell: a pipe or a
/// `*` needs `sh -c "…"`, which this lets through whole.
List<String> pveArguments(String line) {
  final words = <String>[];
  final word = StringBuffer();
  var started = false;
  String? quote;
  for (var at = 0; at < line.length; at++) {
    final char = line[at];
    if (quote != null) {
      if (char == quote) {
        quote = null;
      } else if (char == r'\' &&
          quote == '"' &&
          at + 1 < line.length &&
          (line[at + 1] == '"' || line[at + 1] == r'\')) {
        word.write(line[++at]);
      } else {
        word.write(char);
      }
    } else if (char == '"' || char == "'") {
      quote = char;
      started = true;
    } else if (char == ' ' || char == '\t') {
      if (started) words.add(word.toString());
      word.clear();
      started = false;
    } else {
      word.write(char);
      started = true;
    }
  }
  if (started) words.add(word.toString());
  return words;
}

/// A text file inside a VM, read by its agent.
class PveAgentFilePage extends StatelessWidget {
  const PveAgentFilePage({super.key, required this.guest});

  final PveGuest guest;

  @override
  Widget build(BuildContext context) => _AskPage(
    title: 'Read a file',
    summary: guest.name,
    about: 'Its whole path. A file that is not text will not read well.',
    label: 'Path',
    hint: '/etc/os-release',
    button: 'Read file',
    consequence: 'the file is not shown',
    hold: (access) => pveHoldFor(
      access,
      verb: 'GET',
      path: '${guest.ref.path}/agent/file-read',
      need: PveNeed(
        [guest.ref.aclPath],
        const ['VM.GuestAgent.FileRead', _unrestricted],
      ),
    ),
    ask: (client, typed) async {
      final body = mapOrNull(
        await client.read(
          '${guest.ref.path}/agent/file-read',
          query: {'file': typed},
        ),
      );
      return (
        stringOrNull(body?['content'])?.trimRight() ?? '',
        pveOn(body?['truncated']) ? 'The file is longer than this' : null,
      );
    },
  );
}

/// The monitor of QEMU: commands for the machine rather than for the system in
/// it.
class PveMonitorPage extends StatelessWidget {
  const PveMonitorPage({super.key, required this.guest});

  final PveGuest guest;

  @override
  Widget build(BuildContext context) => _AskPage(
    title: 'QEMU monitor',
    summary: guest.name,
    about:
        'For somebody who knows it: a command here can stop the machine or '
        'lose what it was writing. help lists them, and info shows without '
        'changing anything.',
    label: 'Command',
    hint: 'info block',
    button: 'Send command',
    consequence: 'the command was not sent',
    unsure: 'Check the machine before you send it again.',
    hold: (access) => pveHoldFor(
      access,
      verb: 'POST',
      path: '${guest.ref.path}/monitor',
      need: PveNeed(
        [guest.ref.aclPath],
        // The first two from 9 on, the last one before it.
        const ['Sys.Audit', 'Sys.Modify', 'VM.Monitor'],
      ),
    ),
    ask: (client, typed) async {
      final answer = await client.post('${guest.ref.path}/monitor', {
        'command': typed,
      });
      return ('${answer ?? ''}'.replaceAll('\r\n', '\n').trimRight(), null);
    },
  );
}
