import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/platform/secure_screen.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/data/console/pve_console_session.dart';
import 'package:cupola/features/proxmox/domain/console/vnc_keys.dart';
import 'package:cupola/features/proxmox/domain/console/vnc_screen.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/presentation/console/console_input.dart';
import 'package:cupola/features/proxmox/presentation/console/console_state_band.dart';
import 'package:cupola/features/proxmox/presentation/console/terminal_view.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The screen of a VM: a tap is a click, a long press the other button, two
/// fingers move and enlarge the view.
class PveScreenPage extends ConsumerStatefulWidget {
  const PveScreenPage({super.key, required this.guest, required this.name});

  final PveGuestRef guest;
  final String name;

  @override
  ConsumerState<PveScreenPage> createState() => _PveScreenPageState();
}

class _PveScreenPageState extends ConsumerState<PveScreenPage> {
  late PveScreenSession _session;
  late final ConsoleInput _input;
  final _keyboard = GlobalKey<ConsoleKeyboardState>();
  final _view = TransformationController();
  ui.Image? _picture;

  /// Whether a finger that moves holds the button of the VM's mouse down, in
  /// place of moving the view.
  var _drags = false;
  var _drawing = false;
  var _drawAgain = false;

  @override
  void initState() {
    super.initState();
    _input = ConsoleInput(onText: _type, onKey: _key, onPaste: _paste);
    _session = _begin();
  }

  PveScreenSession _begin() {
    late final PveScreenSession session;
    session = PveScreenSession(
      client: ref.read(pveClientProvider),
      path: widget.guest.path,
      onFrame: () => _draw(session),
      onClipboard: (text) {
        if (!mounted) return;
        Clipboard.setData(ClipboardData(text: text));
        SnackBarHelper.info(context, 'Copied from ${widget.name}');
      },
    )..addListener(_changed);
    session.open();
    return session;
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _session
      ..removeListener(_changed)
      ..dispose();
    _picture?.dispose();
    _view.dispose();
    _input.dispose();
    super.dispose();
  }

  void _again() {
    final old = _session;
    setState(() => _session = _begin());
    old
      ..removeListener(_changed)
      ..dispose();
  }

  /// Makes a picture of what came, and only then asks for what changed since:
  /// a phone that is slow to draw gets fewer pictures, never a queue of them.
  Future<void> _draw(PveScreenSession session) async {
    if (_drawing) {
      _drawAgain = true;
      return;
    }
    _drawing = true;
    try {
      do {
        _drawAgain = false;
        final screen = session.screen;
        if (screen == null || screen.width == 0 || screen.height == 0) return;
        final done = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          Uint8List.fromList(screen.pixels),
          screen.width,
          screen.height,
          ui.PixelFormat.rgba8888,
          done.complete,
        );
        final picture = await done.future;
        if (!mounted || session != _session) {
          picture.dispose();
          return;
        }
        final old = _picture;
        setState(() => _picture = picture);
        // The frame that still shows it is on its way out.
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
        screen.ask(whole: false);
      } while (_drawAgain);
    } finally {
      _drawing = false;
    }
  }

  // ─── The keyboard ────────────────────────────────────────────────────────

  List<int> _heldKeys(ConsoleHeld held, {bool shift = true}) => [
    if (held.control) VncKey.control,
    if (held.alt) VncKey.alt,
    if (held.shift && shift) VncKey.shift,
    if (held.superKey) VncKey.superKey,
  ];

  void _type(String text, ConsoleHeld held) =>
      _session.type(text, held: _heldKeys(held, shift: false));

  /// VNC gives the guest a clipboard only where an agent reads it, and most
  /// have none: a paste is typed.
  void _paste(String text) => _session.type(text.replaceAll('\r\n', '\n'));

  void _key(ConsoleKey key, ConsoleHeld held) =>
      _session.press([..._heldKeys(held), _number(key)]);

  static int _number(ConsoleKey key) => switch (key) {
    ConsoleKey.escape => VncKey.escape,
    ConsoleKey.tab => VncKey.tab,
    ConsoleKey.enter => VncKey.enter,
    ConsoleKey.backspace => VncKey.backspace,
    ConsoleKey.up => VncKey.up,
    ConsoleKey.down => VncKey.down,
    ConsoleKey.left => VncKey.left,
    ConsoleKey.right => VncKey.right,
    ConsoleKey.home => VncKey.home,
    ConsoleKey.end => VncKey.end,
    ConsoleKey.pageUp => VncKey.pageUp,
    ConsoleKey.pageDown => VncKey.pageDown,
    ConsoleKey.insert => VncKey.insert,
    ConsoleKey.delete => VncKey.delete,
    _ => VncKey.function(key.index - ConsoleKey.f1.index + 1),
  };

  // ─── Drawing ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final open = _session.state == PveConsoleState.open;
    return SecureScreen(
      child: AmbientScaffold(
        accent: ServiceKey.proxmox.accent,
        appBar: GlassAppBar(
          title: ConsoleTitle(title: 'Console', subject: widget.name),
          actions: [
            IconButton(
              tooltip: _drags ? 'Drag moves the mouse' : 'Drag moves the view',
              isSelected: _drags,
              icon: const Icon(Symbols.pan_tool_rounded),
              selectedIcon: const Icon(Symbols.drag_click_rounded),
              onPressed: () {
                setState(() => _drags = !_drags);
                SnackBarHelper.info(
                  context,
                  _drags
                      ? 'A drag now holds the button of its mouse'
                      : 'A drag now moves the view',
                );
              },
            ),
            IconButton(
              tooltip: 'Whole screen in view',
              icon: const Icon(Symbols.fit_screen_rounded),
              onPressed: () => _view.value = Matrix4.identity(),
            ),
          ],
        ),
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              ConsoleStateBand(session: _session, onAgain: _again),
              Expanded(
                child: ColoredBox(
                  color: ConsoleColors.paper,
                  child: ConsoleKeyboard(
                    key: _keyboard,
                    input: _input,
                    opensOnTap: false,
                    child: Semantics(
                      label:
                          'Screen of ${widget.name}. It is a picture, which '
                          'a screen reader cannot read.',
                      image: true,
                      child: _picture == null
                          ? const SizedBox.expand()
                          : _Screen(
                              picture: _picture!,
                              session: _session,
                              view: _view,
                              drags: _drags,
                            ),
                    ),
                  ),
                ),
              ),
              ConsoleKeyRow(
                input: _input,
                leading: [
                  ConsoleKeyButton(
                    label: 'Keyboard',
                    spoken: 'Keyboard',
                    icon: Symbols.keyboard_rounded,
                    onTap: () => _keyboard.currentState?.toggle(),
                  ),
                  ConsoleKeyButton(
                    label: 'Ctrl+Alt+Del',
                    spoken: 'Control, Alt, Delete',
                    onTap: () {
                      if (!open) return;
                      _session.press(const [
                        VncKey.control,
                        VncKey.alt,
                        VncKey.delete,
                      ]);
                    },
                  ),
                  ConsoleKeyButton(
                    label: 'Super',
                    spoken: 'Super, the Windows key',
                    onTap: () => _session.press(const [VncKey.superKey]),
                  ),
                  ConsoleKeyButton(
                    label: 'Paste',
                    spoken: 'Paste, typed key by key',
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

/// The picture and what a finger or a mouse does on it.
class _Screen extends StatefulWidget {
  const _Screen({
    required this.picture,
    required this.session,
    required this.view,
    required this.drags,
  });

  final ui.Image picture;
  final PveScreenSession session;
  final TransformationController view;
  final bool drags;

  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> {
  /// A real mouse moves the VM's own, buttons and wheel included.
  var _mouse = false;
  Size _size = Size.zero;

  VncScreen? get _vnc => widget.session.screen;

  (int, int) _at(Offset local) => (
    (local.dx / _size.width * widget.picture.width).floor(),
    (local.dy / _size.height * widget.picture.height).floor(),
  );

  void _point(Offset local, [int buttons = 0]) {
    final (x, y) = _at(local);
    _vnc?.pointer(x, y, buttons);
  }

  void _click(Offset local, int button) {
    _point(local);
    _point(local, button);
    _point(local);
  }

  static int _buttons(int held) =>
      (held & kPrimaryButton != 0 ? VncButton.left : 0) |
      (held & kSecondaryButton != 0 ? VncButton.right : 0) |
      (held & kMiddleMouseButton != 0 ? VncButton.middle : 0);

  void _heard(PointerEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    if (!_mouse) setState(() => _mouse = true);
    _point(event.localPosition, _buttons(event.buttons));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final picture = widget.picture;
      final fit = math.min(
        box.maxWidth / picture.width,
        box.maxHeight / picture.height,
      );
      _size = Size(picture.width * fit, picture.height * fit);
      return InteractiveViewer(
        transformationController: widget.view,
        maxScale: 8,
        panEnabled: !widget.drags && !_mouse,
        // A mouse's wheel is the machine's.
        scaleEnabled: !_mouse,
        child: Center(
          child: SizedBox.fromSize(
            size: _size,
            child: Listener(
              onPointerHover: _heard,
              onPointerDown: _heard,
              onPointerMove: _heard,
              onPointerUp: _heard,
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent) return;
                final wheel = event.scrollDelta.dy < 0
                    ? VncButton.wheelUp
                    : VncButton.wheelDown;
                _click(event.localPosition, wheel);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                supportedDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                },
                onTapUp: (tap) => _click(tap.localPosition, VncButton.left),
                onLongPressStart: (press) =>
                    _click(press.localPosition, VncButton.right),
                onPanStart: widget.drags
                    ? (drag) => _point(drag.localPosition, VncButton.left)
                    : null,
                onPanUpdate: widget.drags
                    ? (drag) => _point(drag.localPosition, VncButton.left)
                    : null,
                onPanEnd: widget.drags
                    ? (drag) => _point(drag.localPosition)
                    : null,
                child: RawImage(
                  image: picture,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
