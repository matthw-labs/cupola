/// The screen of a machine over VNC (RFB 3.8, RFC 6143): reads what the server
/// sends into a picture, and writes what the person does. Pure: no widget and
/// no socket.
library;

import 'dart:io' show RawZLibFilter;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cupola/features/proxmox/domain/console/vnc_password.dart';

/// Why the screen ended before it began: the server's own words where it had
/// some.
class VncRefused implements Exception {
  const VncRefused(this.reason);

  final String reason;

  @override
  String toString() => 'VncRefused($reason)';
}

enum _Step {
  version,
  securityCount,
  securityTypes,
  challenge,
  securityResult,
  reasonLength,
  reason,
  serverInit,
  serverName,
  message,
  updateHead,
  rectangle,
  raw,
  copy,
  hextile,
  zrleLength,
  zrle,
  cursor,
  screens,
  screensRest,
  colours,
  coloursRest,
  clipboard,
  clipboardText,
}

abstract final class _Encoding {
  static const raw = 0;
  static const copy = 1;
  static const hextile = 5;
  static const zrle = 16;
  static const desktopSize = -223;
  static const lastRectangle = -224;
  static const cursor = -239;
  static const extendedDesktopSize = -308;
}

/// What the pointer's buttons are, as bits.
abstract final class VncButton {
  static const left = 1;
  static const middle = 2;
  static const right = 4;
  static const wheelUp = 8;
  static const wheelDown = 16;
}

class VncScreen {
  VncScreen({
    required this.password,
    required this.send,
    this.onReady,
    this.onFrame,
    this.onSize,
    this.onBell,
    this.onClipboard,
  });

  /// The one Proxmox made for this connection.
  final String password;
  final void Function(Uint8List bytes) send;

  /// The server let us in, and the picture is on its way.
  final void Function()? onReady;

  /// A whole update has been drawn. The next one is not asked for here: whoever
  /// shows it calls [ask] once it is shown, so a slow phone is never behind.
  final void Function()? onFrame;
  final void Function()? onSize;
  final void Function()? onBell;

  /// The guest copied some text.
  final void Function(String text)? onClipboard;

  int width = 0;
  int height = 0;

  /// The name the server gives the machine.
  String name = '';

  /// The picture, four bytes to a point: red, green, blue, and one that is
  /// always full.
  Uint8List pixels = Uint8List(0);

  /// The largest screen drawn. A server that claims more is not believed: it
  /// would only be memory.
  static const maxSide = 8192;

  bool get isReady => _ready;
  var _ready = false;

  // ─── What comes in ───────────────────────────────────────────────────────

  var _step = _Step.version;
  final _held = BytesBuilder(copy: false);
  Uint8List _buffer = Uint8List(0);
  int _at = 0;

  int _need = 12;
  int _rectangles = 0;
  int _x = 0;
  int _y = 0;
  int _w = 0;
  int _h = 0;
  int _rowsDone = 0;
  int _tileX = 0;
  int _tileY = 0;
  final _paper = Uint8List.fromList([0, 0, 0, 255]);
  final _ink = Uint8List.fromList([255, 255, 255, 255]);
  var _whole = true;
  RawZLibFilter? _inflater;

  /// Takes a piece of what the server sent, of any length.
  void receive(List<int> bytes) {
    _held.add(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
    if (_held.length < _need) return;
    _buffer = _held.takeBytes();
    _at = 0;
    while (_buffer.length - _at >= _need) {
      final missing = _run();
      if (missing) break;
    }
    if (_at < _buffer.length) {
      _held.add(Uint8List.sublistView(_buffer, _at));
    }
    _buffer = Uint8List(0);
  }

  void _next(_Step step, int need) {
    _step = step;
    _need = need;
  }

  int _byte() => _buffer[_at++];
  int _short() => _byte() << 8 | _byte();
  int _long() => _short() << 16 | _short();
  int _signed() => _long().toSigned(32);

  Uint8List _bytes(int count) {
    final out = Uint8List.sublistView(_buffer, _at, _at + count);
    _at += count;
    return out;
  }

  /// Runs one step. Gives whether it needs more than there is.
  bool _run() {
    switch (_step) {
      case _Step.version:
        final said = String.fromCharCodes(_bytes(12));
        if (!said.startsWith('RFB ')) {
          throw const VncRefused('This is not a VNC server.');
        }
        send(Uint8List.fromList('RFB 003.008\n'.codeUnits));
        _next(_Step.securityCount, 1);

      case _Step.securityCount:
        final count = _byte();
        count == 0
            ? _next(_Step.reasonLength, 4)
            : _next(_Step.securityTypes, count);

      case _Step.securityTypes:
        final offered = _bytes(_need).toSet();
        if (offered.contains(2)) {
          send(Uint8List.fromList([2]));
          _next(_Step.challenge, 16);
        } else if (offered.contains(1)) {
          send(Uint8List.fromList([1]));
          _next(_Step.securityResult, 4);
        } else {
          throw const VncRefused(
            'It asks for a kind of sign-in Cupola does not know.',
          );
        }

      case _Step.challenge:
        send(vncChallengeAnswer(Uint8List.fromList(_bytes(16)), password));
        _next(_Step.securityResult, 4);

      case _Step.securityResult:
        if (_long() != 0) {
          _next(_Step.reasonLength, 4);
        } else {
          // Shared: somebody else's console stays open.
          send(Uint8List.fromList([1]));
          _next(_Step.serverInit, 24);
        }

      case _Step.reasonLength:
        _next(_Step.reason, math.min(_long(), 4096));

      case _Step.reason:
        throw VncRefused(String.fromCharCodes(_bytes(_need)).trim());

      case _Step.serverInit:
        final w = _short();
        final h = _short();
        _bytes(16);
        _resize(w, h);
        _next(_Step.serverName, _long());
        if (_need > 4096) throw const VncRefused('Its answer makes no sense.');

      case _Step.serverName:
        name = String.fromCharCodes(_bytes(_need));
        _askFormat();
        _ready = true;
        ask(whole: true);
        onReady?.call();
        _next(_Step.message, 1);

      case _Step.message:
        switch (_byte()) {
          case 0:
            _next(_Step.updateHead, 3);
          case 1:
            _next(_Step.colours, 5);
          case 2:
            onBell?.call();
            _next(_Step.message, 1);
          case 3:
            _next(_Step.clipboard, 7);
          case final other:
            throw VncRefused('It sent something Cupola does not know: $other.');
        }

      case _Step.colours:
        _bytes(3);
        _next(_Step.coloursRest, _short() * 6);

      case _Step.coloursRest:
        _bytes(_need);
        _next(_Step.message, 1);

      case _Step.clipboard:
        _bytes(3);
        final length = _long();
        if (length > 1 << 22) {
          throw const VncRefused('Its clipboard is too long.');
        }
        _next(_Step.clipboardText, length);

      case _Step.clipboardText:
        final text = String.fromCharCodes(_bytes(_need));
        _next(_Step.message, 1);
        onClipboard?.call(text);

      case _Step.updateHead:
        _byte();
        _rectangles = _short();
        _rectangle();

      case _Step.rectangle:
        _x = _short();
        _y = _short();
        _w = _short();
        _h = _short();
        _begin(_signed());

      case _Step.raw:
        _copyRow(_bytes(_w * 4), _y + _rowsDone);
        if (++_rowsDone == _h) _rectangle();

      case _Step.copy:
        _copyWithin(_short(), _short());
        _rectangle();

      case _Step.hextile:
        return !_tile();

      case _Step.zrleLength:
        final length = _long();
        if (length > 1 << 27) {
          throw const VncRefused('It sent more than a screen can hold.');
        }
        _next(_Step.zrle, length);

      case _Step.zrle:
        _drawZrle(_bytes(_need));
        _rectangle();

      case _Step.cursor:
        // Its shape: the pointer here is the person's own.
        _bytes(_need);
        _rectangle();

      case _Step.screens:
        _next(_Step.screensRest, _byte() * 16 + 3);

      case _Step.screensRest:
        _bytes(_need);
        // A refusal of a size we asked for changes nothing.
        if (_y == 0) _resize(_w, _h);
        _rectangle();
    }
    return false;
  }

  /// Goes on to the next rectangle, or ends the update.
  void _rectangle() {
    if (_rectangles == 0) return _end();
    _rectangles--;
    _next(_Step.rectangle, 12);
  }

  void _end() {
    _next(_Step.message, 1);
    onFrame?.call();
  }

  void _begin(int encoding) {
    _rowsDone = 0;
    final drawn = switch (encoding) {
      _Encoding.raw ||
      _Encoding.copy ||
      _Encoding.hextile ||
      _Encoding.zrle => true,
      _ => false,
    };
    if (drawn && (_x + _w > width || _y + _h > height)) {
      throw const VncRefused('It drew outside its own screen.');
    }
    switch (encoding) {
      case _Encoding.raw:
        _w == 0 || _h == 0 ? _rectangle() : _next(_Step.raw, _w * 4);
      case _Encoding.copy:
        _next(_Step.copy, 4);
      case _Encoding.hextile:
        _tileX = 0;
        _tileY = 0;
        _w == 0 || _h == 0 ? _rectangle() : _next(_Step.hextile, 1);
      case _Encoding.zrle:
        _next(_Step.zrleLength, 4);
      case _Encoding.desktopSize:
        _resize(_w, _h);
        _rectangle();
      case _Encoding.extendedDesktopSize:
        // The answer to a size somebody asked for says in y how it went, and
        // only 0 is a yes.
        _next(_Step.screens, 1);
      case _Encoding.lastRectangle:
        _end();
      case _Encoding.cursor:
        _next(_Step.cursor, _w * _h * 4 + (_w + 7) ~/ 8 * _h);
      default:
        throw VncRefused('It draws in a way Cupola does not know: $encoding.');
    }
  }

  void _resize(int w, int h) {
    if (w > maxSide || h > maxSide) {
      throw const VncRefused('Its screen is too large.');
    }
    if (w == width && h == height) return;
    width = w;
    height = h;
    pixels = Uint8List(w * h * 4);
    for (var at = 3; at < pixels.length; at += 4) {
      pixels[at] = 255;
    }
    _whole = true;
    onSize?.call();
  }

  void _copyRow(Uint8List row, int y) {
    final to = (y * width + _x) * 4;
    pixels.setRange(to, to + row.length, row);
    for (var at = to + 3; at < to + row.length; at += 4) {
      pixels[at] = 255;
    }
  }

  void _copyWithin(int fromX, int fromY) {
    if (fromX + _w > width || fromY + _h > height) return;
    final down = fromY < _y;
    for (var step = 0; step < _h; step++) {
      final row = down ? _h - 1 - step : step;
      final from = ((fromY + row) * width + fromX) * 4;
      final to = ((_y + row) * width + _x) * 4;
      pixels.setRange(to, to + _w * 4, pixels, from);
    }
  }

  void _fill(int x, int y, int w, int h, Uint8List colour) {
    for (var row = y; row < y + h; row++) {
      var at = (row * width + x) * 4;
      for (var column = 0; column < w; column++) {
        pixels[at++] = colour[0];
        pixels[at++] = colour[1];
        pixels[at++] = colour[2];
        pixels[at++] = 255;
      }
    }
  }

  /// Draws one tile of a hextile rectangle, or gives false when all of it has
  /// not come yet.
  bool _tile() {
    final from = _at;
    final left = _buffer.length - _at;
    final w = math.min(16, _w - _tileX);
    final h = math.min(16, _h - _tileY);
    final how = _buffer[_at];
    var need = 1;
    var parts = 0;
    if (how & 1 != 0) {
      need += w * h * 4;
    } else {
      if (how & 2 != 0) need += 4;
      if (how & 4 != 0) need += 4;
      if (how & 8 != 0) {
        need += 1;
        if (left < need) return _wait(need);
        parts = _buffer[from + need - 1];
        need += parts * (how & 16 != 0 ? 6 : 2);
      }
    }
    if (left < need) return _wait(need);
    _at++;
    final x = _x + _tileX;
    final y = _y + _tileY;
    if (how & 1 != 0) {
      for (var row = 0; row < h; row++) {
        final to = ((y + row) * width + x) * 4;
        pixels.setRange(to, to + w * 4, _bytes(w * 4));
        for (var at = to + 3; at < to + w * 4; at += 4) {
          pixels[at] = 255;
        }
      }
    } else {
      if (how & 2 != 0) _paper.setRange(0, 4, _bytes(4));
      if (how & 4 != 0) _ink.setRange(0, 4, _bytes(4));
      _fill(x, y, w, h, _paper);
      if (how & 8 != 0) _byte();
      for (var part = 0; part < parts; part++) {
        final colour = how & 16 != 0 ? Uint8List.fromList(_bytes(4)) : _ink;
        final place = _byte();
        final size = _byte();
        final partX = place >> 4;
        final partY = place & 15;
        _fill(
          x + partX,
          y + partY,
          math.min((size >> 4) + 1, w - partX),
          math.min((size & 15) + 1, h - partY),
          colour,
        );
      }
    }
    _tileX += 16;
    if (_tileX >= _w) {
      _tileX = 0;
      _tileY += 16;
    }
    _need = 1;
    if (_tileY >= _h) _rectangle();
    return true;
  }

  bool _wait(int need) {
    _need = need;
    return false;
  }

  /// ZRLE: tiles of 64, each in the fewest bytes, all of it in one stream of
  /// zlib that lasts as long as the connection.
  void _drawZrle(Uint8List packed) {
    final inflater = _inflater ??= RawZLibFilter.inflateFilter();
    inflater.process(packed, 0, packed.length);
    final whole = BytesBuilder(copy: false);
    // No rectangle is larger than this, however it is packed.
    final most = _w * _h * 5 + 4096;
    while (true) {
      final piece = inflater.processed(end: false);
      if (piece == null || piece.isEmpty) break;
      whole.add(piece);
      if (whole.length > most) {
        throw const VncRefused('It sent more than a screen can hold.');
      }
    }
    final data = whole.takeBytes();
    var at = 0;
    int next() {
      if (at >= data.length) {
        throw const VncRefused('A part of its picture is missing.');
      }
      return data[at++];
    }

    final colour = Uint8List(4);
    void take(Uint8List into, [int offset = 0]) {
      into[offset] = next();
      into[offset + 1] = next();
      into[offset + 2] = next();
      into[offset + 3] = 255;
    }

    int run() {
      var length = 1;
      int byte;
      do {
        byte = next();
        length += byte;
      } while (byte == 255);
      return length;
    }

    for (var top = _y; top < _y + _h; top += 64) {
      final h = math.min(64, _y + _h - top);
      for (var left = _x; left < _x + _w; left += 64) {
        final w = math.min(64, _x + _w - left);
        final how = next();
        final colours = how & 127;
        final palette = Uint8List(colours * 4);
        for (var i = 0; i < colours; i++) {
          take(palette, i * 4);
        }
        void dot(int index, Uint8List from, int offset) {
          final to = ((top + index ~/ w) * width + left + index % w) * 4;
          pixels[to] = from[offset];
          pixels[to + 1] = from[offset + 1];
          pixels[to + 2] = from[offset + 2];
          pixels[to + 3] = 255;
        }

        final count = w * h;
        if (how == 0) {
          for (var i = 0; i < count; i++) {
            take(colour);
            dot(i, colour, 0);
          }
        } else if (how == 1) {
          _fill(left, top, w, h, palette);
        } else if (how <= 16) {
          final bits = colours == 2
              ? 1
              : colours <= 4
              ? 2
              : 4;
          for (var row = 0; row < h; row++) {
            var held = 0;
            var have = 0;
            for (var column = 0; column < w; column++) {
              if (have == 0) {
                held = next();
                have = 8;
              }
              have -= bits;
              final index = held >> have & (1 << bits) - 1;
              if (index < colours) dot(row * w + column, palette, index * 4);
            }
          }
        } else if (how == 128) {
          var i = 0;
          while (i < count) {
            take(colour);
            for (var left = run(); left > 0 && i < count; left--) {
              dot(i++, colour, 0);
            }
          }
        } else if (how >= 130) {
          var i = 0;
          while (i < count) {
            final index = next();
            final length = index & 128 == 0 ? 1 : run();
            final which = index & 127;
            for (var left = length; left > 0 && i < count; left--) {
              if (which < colours) dot(i, palette, which * 4);
              i++;
            }
          }
        } else {
          throw const VncRefused('A part of its picture makes no sense.');
        }
      }
    }
  }

  // ─── What goes out ───────────────────────────────────────────────────────

  static void _put32(List<int> out, int value) => out.addAll([
    value >> 24 & 255,
    value >> 16 & 255,
    value >> 8 & 255,
    value & 255,
  ]);

  /// Asks for points as four bytes, red first, which is how a picture is made
  /// here, and names the ways of drawing we know, best first.
  void _askFormat() {
    send(
      Uint8List.fromList([
        0, 0, 0, 0, //
        32, 24, 0, 1, // Bits, depth, the low byte first, true colour.
        0, 255, 0, 255, 0, 255, // The most of each colour.
        0, 8, 16, // Where each is.
        0, 0, 0,
      ]),
    );
    const known = [
      _Encoding.zrle,
      _Encoding.copy,
      _Encoding.hextile,
      _Encoding.raw,
      _Encoding.desktopSize,
      _Encoding.extendedDesktopSize,
      _Encoding.lastRectangle,
    ];
    final out = <int>[2, 0, known.length >> 8, known.length & 255];
    for (final encoding in known) {
      _put32(out, encoding);
    }
    send(Uint8List.fromList(out));
  }

  /// Asks for the picture: all of it, or what changed since.
  void ask({required bool whole}) {
    if (!_ready) return;
    final all = whole || _whole;
    _whole = false;
    send(
      Uint8List.fromList([
        3,
        all ? 0 : 1,
        0, 0, 0, 0, //
        width >> 8, width & 255,
        height >> 8, height & 255,
      ]),
    );
  }

  void pointer(int x, int y, int buttons) {
    if (!_ready || width == 0 || height == 0) return;
    final toX = x.clamp(0, width - 1);
    final toY = y.clamp(0, height - 1);
    send(
      Uint8List.fromList([
        5, buttons, //
        toX >> 8, toX & 255,
        toY >> 8, toY & 255,
      ]),
    );
  }

  /// A key, by its number in [VncKey], going down or up.
  void key(int number, {required bool down}) {
    if (!_ready) return;
    final out = <int>[4, down ? 1 : 0, 0, 0];
    _put32(out, number);
    send(Uint8List.fromList(out));
  }

  /// Gives the guest some text to paste. VNC carries Latin letters only.
  void clipboard(String text) {
    if (!_ready) return;
    final bytes = [for (final code in text.runes) code < 0x100 ? code : 0x3f];
    final out = <int>[6, 0, 0, 0];
    _put32(out, bytes.length);
    send(Uint8List.fromList([...out, ...bytes]));
  }
}
