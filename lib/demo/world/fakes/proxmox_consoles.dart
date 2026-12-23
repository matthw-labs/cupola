/// The consoles of the demo's Proxmox: a shell that knows a few words, and the
/// screen of a machine waiting for somebody to sign in.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupola/demo/world/fake_socket.dart';

/// `termproxy`'s side: `user:ticket` in, `OK` out, then the terminal.
///
/// A node's asks who is there, as it does for every token that is not root's,
/// and here any name and any password will do. A container's goes straight in.
class PveShellPeer extends WebSocketPeer {
  PveShellPeer(this.name, {required this.isNode});

  final String name;
  final bool isNode;

  var _open = false;
  late var _asking = isNode ? _Asking.name : null;
  var _line = '';

  String get _prompt => 'root@$name:~# ';

  void _write(String text) => sendBytes(Uint8List.fromList(utf8.encode(text)));

  @override
  void onText(String text) {}

  @override
  void onBytes(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    if (!_open) {
      _open = true;
      _write('OK');
      isNode ? _write('$name login: ') : _welcome();
      return;
    }
    // `0:<length>:<what was typed>`. A size and a ping need no answer.
    if (!text.startsWith('0:')) return;
    final typed = text.substring(text.indexOf(':', 2) + 1);
    for (final char in typed.split('')) {
      switch (char) {
        case '\r' || '\n' when _asking == _Asking.name:
          if (_line.trim().isEmpty) {
            _write('\r\n$name login: ');
          } else {
            _asking = _Asking.password;
            _write('\r\nPassword: ');
          }
          _line = '';
        case '\r' || '\n' when _asking == _Asking.password:
          _asking = null;
          _line = '';
          _write('\r\n');
          _welcome();
        case '\r' || '\n':
          final said = _answer(_line.trim());
          _line = '';
          _write('\r\n${said.isEmpty ? '' : '$said\r\n'}$_prompt');
        case '\x7f' || '\b':
          if (_line.isEmpty) break;
          _line = _line.substring(0, _line.length - 1);
          if (_asking != _Asking.password) _write('\b \b');
        case '\x03':
          _line = '';
          if (_asking != null) _asking = _Asking.name;
          _write('^C\r\n${_asking == null ? _prompt : '$name login: '}');
        case '\x0c' when _asking == null:
          _write('\x1b[2J\x1b[H$_prompt$_line');
        case final char when char.codeUnitAt(0) >= 0x20:
          _line += char;
          if (_asking != _Asking.password) _write(char);
      }
    }
  }

  void _welcome() => _write(
    '${isNode ? 'Linux $name 6.17.9-1-pve #1 SMP PREEMPT_DYNAMIC x86_64' : 'Debian GNU/Linux 13 $name'}\r\n'
    'This is the demo: try uptime, pveversion, ls or help.\r\n\r\n$_prompt',
  );

  String _answer(String line) => switch (line.split(' ').first) {
    '' => '',
    'clear' => '\x1b[2J\x1b[H',
    'help' => 'clear  hostname  ls  pveversion  uptime  whoami',
    'hostname' => name,
    'ls' => '\x1b[1;34mbackups\x1b[0m  notes.txt',
    'pveversion' when isNode =>
      'pve-manager/9.3.1/4cbab754a7da645d (running kernel: 6.17.9-1-pve)',
    'uptime' => ' 09:41:07 up 41 days,  6:02,  1 user,  load average: 0.61',
    'whoami' => 'root',
    final word => '-bash: $word: command not found',
  };
}

/// What the sign-in of a node waits for.
enum _Asking { name, password }

/// A VNC server with one picture: the sign-in of a machine.
class PveScreenPeer extends WebSocketPeer {
  PveScreenPeer(this.name);

  final String name;

  static const _width = 720;
  static const _height = 400;

  var _step = 0;
  final _held = BytesBuilder();
  Uint8List? _picture;

  void _long(BytesBuilder out, int number) => out.add([
    number >> 24 & 255,
    number >> 16 & 255,
    number >> 8 & 255,
    number & 255,
  ]);

  @override
  void onOpen() => sendBytes(Uint8List.fromList('RFB 003.008\n'.codeUnits));

  @override
  void onText(String text) {}

  @override
  void onBytes(Uint8List bytes) {
    _held.add(bytes);
    while (true) {
      final held = _held.toBytes();
      final used = _take(held);
      if (used == 0) return;
      _held
        ..clear()
        ..add(Uint8List.sublistView(held, used));
    }
  }

  /// Answers one message at the head of [held] and gives its length, or 0 when
  /// it is not whole yet.
  int _take(Uint8List held) {
    if (held.isEmpty) return 0;
    switch (_step) {
      case 0:
        if (held.length < 12) return 0;
        _step = 1;
        // One way in, and it asks for nothing.
        sendBytes(Uint8List.fromList([1, 1]));
        return 12;
      case 1:
        _step = 2;
        sendBytes(Uint8List(4));
        return 1;
      case 2:
        _step = 3;
        final hello = BytesBuilder()
          ..add([_width >> 8, _width & 255, _height >> 8, _height & 255])
          // 32 bits a point, 24 of them colour, true colour, red first.
          ..add([32, 24, 0, 1, 0, 255, 0, 255, 0, 255, 0, 8, 16, 0, 0, 0]);
        _long(hello, name.length);
        hello.add(name.codeUnits);
        sendBytes(hello.takeBytes());
        return 1;
    }
    final length = switch (held[0]) {
      0 => 20,
      2 => held.length < 4 ? 0 : 4 + (held[2] << 8 | held[3]) * 4,
      3 => 10,
      4 => 8,
      5 => 6,
      6 =>
        held.length < 8
            ? 0
            : 8 + (held[4] << 24 | held[5] << 16 | held[6] << 8 | held[7]),
      _ => held.length,
    };
    if (length == 0 || held.length < length) return 0;
    // Only the first picture is ever new: nothing happens on this machine.
    if (held[0] == 3 && _picture == null) unawaited(_draw());
    return length;
  }

  Future<void> _draw() async {
    _picture = Uint8List(0);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawRect(
        const ui.Rect.fromLTWH(0, 0, _width * 1.0, _height * 1.0),
        ui.Paint()..color = const ui.Color(0xFF000000),
      );
    final words =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontFamily: 'Geist Mono',
              fontSize: 16,
              height: 1.3,
            ),
          )
          ..pushStyle(ui.TextStyle(color: const ui.Color(0xFFBDBDBD)))
          ..addText('Debian GNU/Linux 13 $name tty1\n\n$name login: _');
    canvas.drawParagraph(
      words.build()
        ..layout(const ui.ParagraphConstraints(width: _width - 24.0)),
      const ui.Offset(12, 12),
    );
    final image = await recorder.endRecording().toImage(_width, _height);
    final pixels = await image.toByteData();
    image.dispose();
    if (pixels == null) return;
    final update = BytesBuilder()
      ..add([0, 0, 0, 1])
      ..add([0, 0, 0, 0])
      ..add([_width >> 8, _width & 255, _height >> 8, _height & 255]);
    _long(update, 0);
    update.add(pixels.buffer.asUint8List());
    sendBytes(update.takeBytes());
  }
}
