import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';

/// The keys of a console that are not characters.
enum ConsoleKey {
  escape('Esc', 'Escape'),
  tab('Tab', 'Tab'),
  enter('⏎', 'Enter'),
  backspace('⌫', 'Backspace'),
  up('↑', 'Arrow up'),
  down('↓', 'Arrow down'),
  left('←', 'Arrow left'),
  right('→', 'Arrow right'),
  home('Home', 'Home'),
  end('End', 'End'),
  pageUp('PgUp', 'Page up'),
  pageDown('PgDn', 'Page down'),
  insert('Ins', 'Insert'),
  delete('Del', 'Delete key'),
  f1('F1', 'F1'),
  f2('F2', 'F2'),
  f3('F3', 'F3'),
  f4('F4', 'F4'),
  f5('F5', 'F5'),
  f6('F6', 'F6'),
  f7('F7', 'F7'),
  f8('F8', 'F8'),
  f9('F9', 'F9'),
  f10('F10', 'F10'),
  f11('F11', 'F11'),
  f12('F12', 'F12');

  const ConsoleKey(this.label, this.spoken);

  final String label;
  final String spoken;

  static final Map<LogicalKeyboardKey, ConsoleKey> _physical = {
    LogicalKeyboardKey.escape: escape,
    LogicalKeyboardKey.tab: tab,
    LogicalKeyboardKey.enter: enter,
    LogicalKeyboardKey.numpadEnter: enter,
    LogicalKeyboardKey.backspace: backspace,
    LogicalKeyboardKey.arrowUp: up,
    LogicalKeyboardKey.arrowDown: down,
    LogicalKeyboardKey.arrowLeft: left,
    LogicalKeyboardKey.arrowRight: right,
    LogicalKeyboardKey.home: home,
    LogicalKeyboardKey.end: end,
    LogicalKeyboardKey.pageUp: pageUp,
    LogicalKeyboardKey.pageDown: pageDown,
    LogicalKeyboardKey.insert: insert,
    LogicalKeyboardKey.delete: delete,
    LogicalKeyboardKey.f1: f1,
    LogicalKeyboardKey.f2: f2,
    LogicalKeyboardKey.f3: f3,
    LogicalKeyboardKey.f4: f4,
    LogicalKeyboardKey.f5: f5,
    LogicalKeyboardKey.f6: f6,
    LogicalKeyboardKey.f7: f7,
    LogicalKeyboardKey.f8: f8,
    LogicalKeyboardKey.f9: f9,
    LogicalKeyboardKey.f10: f10,
    LogicalKeyboardKey.f11: f11,
    LogicalKeyboardKey.f12: f12,
  };

  static ConsoleKey? ofPhysical(LogicalKeyboardKey key) => _physical[key];
}

/// The modifiers that go with a key.
typedef ConsoleHeld = ({bool control, bool alt, bool shift, bool superKey});

/// What a person does to a console, from whichever keyboard: the phone's, one
/// that is plugged in, or the row of keys over the phone's.
///
/// Control and Alt of that row stay down for one key: a phone cannot hold two.
class ConsoleInput extends ChangeNotifier {
  ConsoleInput({required this.onText, required this.onKey, this.onPaste});

  final void Function(String text, ConsoleHeld held) onText;
  final void Function(ConsoleKey key, ConsoleHeld held) onKey;
  final void Function(String text)? onPaste;

  bool get control => _control;
  bool get alt => _alt;
  var _control = false;
  var _alt = false;

  void toggleControl() {
    _control = !_control;
    notifyListeners();
  }

  void toggleAlt() {
    _alt = !_alt;
    notifyListeners();
  }

  ConsoleHeld _held({
    bool control = false,
    bool alt = false,
    bool shift = false,
    bool superKey = false,
  }) {
    final held = (
      control: control || _control,
      alt: alt || _alt,
      shift: shift,
      superKey: superKey,
    );
    if (_control || _alt) {
      _control = false;
      _alt = false;
      notifyListeners();
    }
    return held;
  }

  void text(String text) {
    if (text.isEmpty) return;
    onText(text, _held());
  }

  void key(ConsoleKey key) => onKey(key, _held());

  Future<void> paste() async {
    final held = await Clipboard.getData(Clipboard.kTextPlain);
    final text = held?.text;
    if (text != null && text.isNotEmpty) (onPaste ?? onTextPlain)(text);
  }

  void onTextPlain(String text) => onText(text, _held());

  /// A key of a real keyboard. Gives whether it was the console's.
  KeyEventResult hardware(KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final held = (
      control: keyboard.isControlPressed,
      alt: keyboard.isAltPressed,
      shift: keyboard.isShiftPressed,
      superKey: false,
    );
    final special = ConsoleKey.ofPhysical(event.logicalKey);
    if (special != null) {
      onKey(special, held);
      return KeyEventResult.handled;
    }
    // Windows says AltGr as Control and the right Alt together. What it writes
    // (the @ of an Italian keyboard) comes as text, and is not a shortcut.
    if (defaultTargetPlatform == TargetPlatform.windows &&
        keyboard.physicalKeysPressed.containsAll(const [
          PhysicalKeyboardKey.controlLeft,
          PhysicalKeyboardKey.altRight,
        ]) &&
        (event.character?.codeUnitAt(0) ?? 0) > 0x20) {
      return KeyEventResult.ignored;
    }
    final letter = event.logicalKey.keyLabel;
    final isMac =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    // Command+V, or Control+Shift+V where Control belongs to the shell.
    final pastes =
        letter == 'V' &&
        (isMac ? keyboard.isMetaPressed : held.control && held.shift);
    if (pastes) {
      paste();
      return KeyEventResult.handled;
    }
    if (keyboard.isMetaPressed) return KeyEventResult.ignored;
    // On a Mac Option writes characters of its own.
    if (letter.length == 1 && (held.control || held.alt && !isMac)) {
      onText(held.shift ? letter : letter.toLowerCase(), held);
      return KeyEventResult.handled;
    }
    // The rest arrives as text, accents and all.
    return KeyEventResult.ignored;
  }
}

/// Brings the keyboard to [child]: a tap opens the phone's, and a real one is
/// heard while it has the focus.
class ConsoleKeyboard extends StatefulWidget {
  const ConsoleKeyboard({
    super.key,
    required this.input,
    required this.child,
    this.opensOnTap = true,
  });

  final ConsoleInput input;
  final Widget child;

  /// Whether a tap on it opens the keyboard. The screen of a VM keeps its taps
  /// for the machine's pointer.
  final bool opensOnTap;

  static ConsoleKeyboardState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<ConsoleKeyboardState>();

  @override
  State<ConsoleKeyboard> createState() => ConsoleKeyboardState();
}

class ConsoleKeyboardState extends State<ConsoleKeyboard> with TextInputClient {
  final _focus = FocusNode(debugLabel: 'Console');
  TextInputConnection? _connection;

  /// The keyboard edits these two spaces: one less is a Backspace, and
  /// anything after them was typed. There is no text of ours to correct.
  static const _still = TextEditingValue(
    text: '  ',
    selection: TextSelection.collapsed(offset: 2),
  );
  var _value = _still;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_follow);
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_follow)
      ..dispose();
    _connection?.close();
    super.dispose();
  }

  void _follow() => _focus.hasFocus ? _attach() : _detach();

  /// Opens the keyboard, or closes it when it is open.
  void toggle() {
    if (_focus.hasFocus && (_connection?.attached ?? false)) {
      _focus.unfocus();
    } else {
      show();
    }
  }

  void show() {
    if (!_focus.hasFocus) {
      _focus.requestFocus();
    } else {
      _attach();
    }
  }

  void _attach() {
    if (_connection?.attached ?? false) {
      _connection!.show();
      return;
    }
    _value = _still;
    _connection = TextInput.attach(
      this,
      const TextInputConfiguration(
        // No guesses, no corrections, and nothing for the keyboard to learn:
        // passwords are typed here.
        inputType: TextInputType.visiblePassword,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
        inputAction: TextInputAction.newline,
        keyboardAppearance: Brightness.dark,
      ),
    );
    _connection!
      ..setEditingState(_still)
      ..show();
  }

  void _detach() {
    _connection?.close();
    _connection = null;
  }

  @override
  TextEditingValue get currentTextEditingValue => _value;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    // A character being put together (an accent, a syllable) is not typed yet.
    if (value.isComposingRangeValid && !value.composing.isCollapsed) {
      _value = value;
      return;
    }
    final text = value.text;
    if (text == _still.text) {
      _value = value;
      return;
    }
    if (text.startsWith(_still.text)) {
      final typed = text.substring(_still.text.length);
      final lines = typed.split('\n');
      for (final (index, line) in lines.indexed) {
        if (index > 0) widget.input.key(ConsoleKey.enter);
        widget.input.text(line);
      }
    } else {
      final gone = _still.text.length - text.length;
      for (var i = 0; i < (gone < 1 ? 1 : gone); i++) {
        widget.input.key(ConsoleKey.backspace);
      }
    }
    _value = _still;
    _connection?.setEditingState(_still);
  }

  @override
  void performAction(TextInputAction action) =>
      widget.input.key(ConsoleKey.enter);

  @override
  void connectionClosed() => _connection = null;

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    autofocus: true,
    onKeyEvent: (_, event) => widget.input.hardware(event),
    child: widget.opensOnTap
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: show,
            child: widget.child,
          )
        : widget.child,
  );
}

/// The keys a phone's keyboard does not have, in a row over it.
class ConsoleKeyRow extends StatelessWidget {
  const ConsoleKeyRow({
    super.key,
    required this.input,
    this.leading = const [],
    this.functionKeys = true,
  });

  final ConsoleInput input;

  /// The console's own buttons, before the keys.
  final List<Widget> leading;
  final bool functionKeys;

  static const _keys = [
    ConsoleKey.up,
    ConsoleKey.down,
    ConsoleKey.left,
    ConsoleKey.right,
  ];
  static const _more = [
    ConsoleKey.home,
    ConsoleKey.end,
    ConsoleKey.pageUp,
    ConsoleKey.pageDown,
    ConsoleKey.insert,
    ConsoleKey.delete,
  ];

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: 48,
        child: ListenableBuilder(
          listenable: input,
          builder: (context, _) => ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
            children: [
              ...leading,
              _key(ConsoleKey.escape),
              _key(ConsoleKey.tab),
              ConsoleKeyButton(
                label: 'Ctrl',
                spoken: 'Control, for the next key',
                held: input.control,
                onTap: input.toggleControl,
              ),
              ConsoleKeyButton(
                label: 'Alt',
                spoken: 'Alt, for the next key',
                held: input.alt,
                onTap: input.toggleAlt,
              ),
              for (final key in _keys) _key(key),
              for (final sign in const ['/', '-', '|', '~'])
                ConsoleKeyButton(
                  label: sign,
                  spoken: sign,
                  onTap: () => input.text(sign),
                ),
              for (final key in _more) _key(key),
              if (functionKeys)
                for (final key in ConsoleKey.values)
                  if (key.index >= ConsoleKey.f1.index) _key(key),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _key(ConsoleKey key) => ConsoleKeyButton(
    label: key.label,
    spoken: key.spoken,
    onTap: () => input.key(key),
  );
}

class ConsoleKeyButton extends StatelessWidget {
  const ConsoleKeyButton({
    super.key,
    required this.label,
    required this.spoken,
    required this.onTap,
    this.held = false,
    this.icon,
  });

  final String label;
  final String spoken;
  final IconData? icon;
  final bool held;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: spoken,
      toggled: held ? true : null,
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        // It must not take the focus: the keyboard would close.
        canRequestFocus: false,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
          decoration: held
              ? BoxDecoration(color: theme.colorScheme.surfaceContainerHighest)
              : null,
          child: icon != null
              ? Icon(icon, size: DesignTokens.sizeIcon)
              : Text(
                  label,
                  style: theme.textTheme.labelLarge!.weight(FontWeight.w600),
                ),
        ),
      ),
    );
  }
}
