import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/platform/secure_screen.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/data/console/pve_console_session.dart';
import 'package:cupola/features/proxmox/domain/console/terminal.dart';
import 'package:cupola/features/proxmox/presentation/console/console_input.dart';
import 'package:cupola/features/proxmox/presentation/console/console_state_band.dart';
import 'package:cupola/features/proxmox/presentation/console/terminal_view.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// A shell in the app: a node's, a container's, or a VM's serial console.
///
/// It lives as long as the page. Going back closes it, and what was on it is
/// gone with it: nothing is kept.
class PveTerminalPage extends ConsumerStatefulWidget {
  const PveTerminalPage({
    super.key,
    required this.title,
    required this.subject,
    required this.path,
    this.command,
    this.hint,
    @visibleForTesting this.session,
  });

  final String title;

  /// Whose it is: the name of the node or of the guest.
  final String subject;
  final String path;
  final String? command;

  /// What to know before the first key, said until then.
  final String? hint;
  final PveTerminalSession? session;

  @override
  ConsumerState<PveTerminalPage> createState() => _PveTerminalPageState();
}

class _PveTerminalPageState extends ConsumerState<PveTerminalPage> {
  late PveTerminalSession _session;
  late final ConsoleInput _input;
  final _keyboard = GlobalKey();

  static const _scales = [0.7, 0.8, 0.9, 1.0, 1.15, 1.3, 1.5, 1.8];
  var _scale = 3;

  /// Whether a key was pressed: the hint has done its work.
  var _begun = false;

  @override
  void initState() {
    super.initState();
    _input = ConsoleInput(
      onText: (text, held) {
        _start();
        _type(text, held);
      },
      onKey: (key, held) {
        _start();
        _key(key, held);
      },
      onPaste: (text) {
        _start();
        _session.paste(text);
      },
    );
    _session = widget.session ?? _begin();
    _session.addListener(_changed);
  }

  PveTerminalSession _begin() => PveTerminalSession(
    client: ref.read(pveClientProvider),
    path: widget.path,
    command: widget.command,
  )..open();

  void _changed() {
    if (mounted) setState(() {});
  }

  void _start() {
    if (!_begun) setState(() => _begun = true);
  }

  @override
  void dispose() {
    _session
      ..removeListener(_changed)
      ..dispose();
    _input.dispose();
    super.dispose();
  }

  void _again() {
    final old = _session;
    setState(() {
      _session = _begin()..addListener(_changed);
      _session.terminal.resize(old.terminal.columns, old.terminal.rows);
    });
    old
      ..removeListener(_changed)
      ..dispose();
  }

  void _type(String text, ConsoleHeld held) {
    final said = held.control ? terminalControl(text) : text;
    _session.type(held.alt ? '\x1b$said' : said);
  }

  void _key(ConsoleKey key, ConsoleHeld held) {
    final sequence = switch (key) {
      ConsoleKey.enter => '\r',
      ConsoleKey.escape => '\x1b',
      ConsoleKey.tab => held.shift ? '\x1b[Z' : '\t',
      ConsoleKey.backspace => held.control ? '\x08' : '\x7f',
      _ =>
        TerminalKey.values
            .byName(key.name)
            .sequence(
              application: _session.terminal.applicationCursor,
              shift: held.shift,
              alt: held.alt,
              control: held.control,
            ),
    };
    final prefixed =
        held.alt &&
        const {
          ConsoleKey.enter,
          ConsoleKey.backspace,
          ConsoleKey.escape,
        }.contains(key);
    _session.type(prefixed ? '\x1b$sequence' : sequence);
  }

  @override
  Widget build(BuildContext context) {
    final terminal = _session.terminal;
    return SecureScreen(
      child: AmbientScaffold(
        accent: ServiceKey.proxmox.accent,
        appBar: GlassAppBar(
          title: ConsoleTitle(title: widget.title, subject: widget.subject),
          actions: [
            IconButton(
              tooltip: 'Smaller text',
              icon: const Icon(Symbols.text_decrease_rounded),
              onPressed: _scale == 0 ? null : () => setState(() => _scale--),
            ),
            IconButton(
              tooltip: 'Larger text',
              icon: const Icon(Symbols.text_increase_rounded),
              onPressed: _scale == _scales.length - 1
                  ? null
                  : () => setState(() => _scale++),
            ),
            IconButton(
              tooltip: 'Select text',
              icon: const Icon(Symbols.select_all_rounded),
              onPressed: () => pushPvePage<void>(
                context,
                (_) => _TextPage(title: widget.title, text: terminal.text),
              ),
            ),
          ],
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ConsoleStateBand(session: _session, onAgain: _again),
              if (widget.hint case final hint?
                  when !_begun && _session.state == PveConsoleState.open)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.l,
                    AppSpacing.m,
                    AppSpacing.l,
                    AppSpacing.l,
                  ),
                  child: Text(
                    hint,
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(
                      color: CupolaThemeColors.of(context).dimText,
                    ),
                  ),
                ),
              const SizedBox(height: AppSpacing.m),
              Expanded(
                child: TerminalView(
                  key: _keyboard,
                  terminal: terminal,
                  changes: _session,
                  input: _input,
                  scale: _scales[_scale],
                  onSize: _session.resize,
                ),
              ),
              ConsoleKeyRow(
                input: _input,
                leading: [
                  ConsoleKeyButton(
                    label: 'Paste',
                    spoken: 'Paste',
                    onTap: _input.paste,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the console wrote, as text to select. On the console itself a finger
/// scrolls and opens the keyboard.
class _TextPage extends StatelessWidget {
  const _TextPage({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => SecureScreen(
    child: PvePushedPage(
      title: 'Text of the console',
      actions: [
        IconButton(
          tooltip: 'Copy all',
          icon: const Icon(Symbols.content_copy_rounded),
          onPressed: () => copyForPve(context, text),
        ),
      ],
      children: (context) => [
        if (text.isEmpty)
          const PveQuiet('Nothing was written yet.')
        else
          SelectableText(
            text,
            style: Theme.of(context).textTheme.bodySmall!.mono,
          ),
        const SizedBox(height: AppSpacing.l),
      ],
    ),
  );
}
