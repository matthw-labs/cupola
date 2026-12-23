import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/domain/console/terminal.dart';
import 'package:cupola/features/proxmox/domain/console/vnc_keys.dart';
import 'package:cupola/features/proxmox/domain/console/vnc_screen.dart';

enum PveConsoleState { opening, open, closed }

/// A console of Proxmox's from the ticket to the last byte: what the text one
/// and the screen share.
///
/// Nothing that passes through is written anywhere: not the ticket, not what
/// is typed, not what is drawn.
abstract class PveConsoleSession extends ChangeNotifier {
  PveConsoleSession({required this.client, required this.path});

  final PveClient client;

  /// What the console is of: `/nodes/pve/qemu/100`, or `/nodes/pve`.
  final String path;

  PveConsoleState get state => _state;
  var _state = PveConsoleState.opening;

  /// Why it ended, or null when it was simply closed.
  Object? get failure => _failure;
  Object? _failure;

  WebSocket? _socket;
  StreamSubscription<Object?>? _incoming;
  Timer? _pulse;
  var _gone = false;

  /// The call that prepares it, and what it asks with.
  String get _route;
  Map<String, Object?> get _request;

  /// The first thing said on the socket, once it is open.
  void _greet(Map<String, dynamic> made);
  void _take(Uint8List bytes);

  /// Kept from closing for want of anything to say.
  void _keepAlive() {}

  Future<void> open() async {
    try {
      final made =
          mapOrNull(await client.post('$path/$_route', _request)) ?? const {};
      final port = intOrNull(made['port']);
      final ticket = stringOrNull(made['ticket']);
      if (port == null || ticket == null) throw const PveConsoleRefused();
      if (_gone) return;
      final socket = await client.openConsole(
        '$path/vncwebsocket',
        port: port,
        ticket: ticket,
      );
      if (_gone) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      _incoming = socket.listen(
        (message) {
          final bytes = switch (message) {
            final Uint8List bytes => bytes,
            final List<int> bytes => Uint8List.fromList(bytes),
            final String text => utf8.encode(text),
            _ => Uint8List(0),
          };
          try {
            _take(bytes);
          } on Exception catch (error) {
            _end(error);
          }
        },
        onError: _end,
        onDone: () => _end(null),
        cancelOnError: true,
      );
      _greet(made);
      _pulse = Timer.periodic(const Duration(seconds: 25), (_) => _keepAlive());
    } catch (error) {
      _end(error);
    }
  }

  void _opened() {
    if (_state != PveConsoleState.opening) return;
    _state = PveConsoleState.open;
    notifyListeners();
  }

  void _send(List<int> bytes) {
    if (_gone || _socket?.readyState != WebSocket.open) return;
    _socket!.add(bytes);
  }

  void _end(Object? failure) {
    if (_gone || _state == PveConsoleState.closed) return;
    // A socket that closes before the server let us in was refused.
    _failure =
        failure ??
        (_state == PveConsoleState.opening ? const PveConsoleRefused() : null);
    _state = PveConsoleState.closed;
    _hangUp();
    notifyListeners();
  }

  void _hangUp() {
    _pulse?.cancel();
    unawaited(_incoming?.cancel());
    unawaited(_socket?.close());
    _socket = null;
  }

  @override
  void dispose() {
    _gone = true;
    _hangUp();
    super.dispose();
  }
}

/// A shell: of a node, of a container, or the serial console of a VM.
class PveTerminalSession extends PveConsoleSession {
  PveTerminalSession({
    required super.client,
    required super.path,
    this.command,
    int columns = 80,
    int rows = 24,
  }) {
    terminal = Terminal(
      columns: columns,
      rows: rows,
      onReply: type,
      onChange: notifyListeners,
    );
  }

  /// A program of Proxmox's to run in place of the shell: `upgrade`.
  final String? command;
  late final Terminal terminal;

  @override
  String get _route => 'termproxy';

  @override
  Map<String, Object?> get _request => {'cmd': ?command};

  @override
  void _greet(Map<String, dynamic> made) =>
      _send(utf8.encode('${made['user']}:${made['ticket']}\n'));

  @override
  void _take(Uint8List bytes) {
    if (state == PveConsoleState.opening) {
      // `OK`, and whatever the shell wrote meanwhile right after it.
      if (bytes.length < 2 || bytes[0] != 0x4f || bytes[1] != 0x4b) {
        throw const PveConsoleRefused();
      }
      _opened();
      _tellSize();
      if (bytes.length == 2) return;
      bytes = Uint8List.sublistView(bytes, 2);
    }
    terminal.write(bytes);
  }

  @override
  void _keepAlive() => _send(const [0x32]);

  void type(String text) {
    if (text.isEmpty) return;
    final bytes = utf8.encode(text);
    _send([...utf8.encode('0:${bytes.length}:'), ...bytes]);
  }

  /// Types [text] as one piece: a program that asks for it is told that it was
  /// pasted, so its lines are not run one by one. Escapes are taken out: one
  /// in the text could say that the paste is over and run the rest.
  void paste(String text) {
    final lines = text
        .replaceAll('\x1b', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\n', '\r');
    type(terminal.bracketedPaste ? '\x1b[200~$lines\x1b[201~' : lines);
  }

  void resize(int columns, int rows) {
    if (columns == terminal.columns && rows == terminal.rows) return;
    terminal.resize(columns, rows);
    _tellSize();
  }

  void _tellSize() {
    if (state != PveConsoleState.open) return;
    _send(utf8.encode('1:${terminal.columns}:${terminal.rows}:'));
  }
}

/// The screen of a VM.
class PveScreenSession extends PveConsoleSession {
  PveScreenSession({
    required super.client,
    required super.path,
    this.onFrame,
    this.onClipboard,
  });

  /// A new picture is in [screen].
  final void Function()? onFrame;
  final void Function(String text)? onClipboard;

  VncScreen? get screen => _screen;
  VncScreen? _screen;

  @override
  String get _route => 'vncproxy';

  @override
  Map<String, Object?> get _request => const {
    'websocket': true,
    'generate-password': true,
  };

  @override
  void _greet(Map<String, dynamic> made) {
    _screen = VncScreen(
      password: stringOrNull(made['password']) ?? '',
      send: _send,
      onReady: _opened,
      onFrame: onFrame,
      onSize: notifyListeners,
      onClipboard: onClipboard,
    );
  }

  @override
  void _take(Uint8List bytes) => _screen!.receive(bytes);

  /// Presses [numbers] together and lets them go, last first.
  void press(List<int> numbers) {
    for (final number in numbers) {
      _screen?.key(number, down: true);
    }
    for (final number in numbers.reversed) {
      _screen?.key(number, down: false);
    }
  }

  /// Types [text] key by key, with Shift where the keyboard needs it.
  void type(String text, {List<int> held = const []}) {
    for (final code in text.runes) {
      press([
        ...held,
        if (VncKey.needsShift(code)) VncKey.shift,
        VncKey.of(code),
      ]);
    }
  }
}
