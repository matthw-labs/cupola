/// A text terminal: takes the bytes a shell writes and keeps the screen they
/// draw. Pure: no widget and no socket.
///
/// It speaks what a Linux shell, `apt`, `nano`, `vim`, `top` and `dialog` ask
/// of `xterm-256color`, which is what Proxmox announces: the cursor, colours,
/// the scrolling region, the second screen, line drawing, wide characters.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// How a cell is drawn, as bits.
abstract final class TerminalStyle {
  static const bold = 1;
  static const dim = 2;
  static const italic = 4;
  static const underline = 8;
  static const inverse = 16;
  static const hidden = 32;
  static const strike = 64;

  /// The cell holds a character two cells wide, or is the second half of one.
  static const wide = 128;
  static const wideTail = 256;
}

/// A colour of a cell: 0 is the terminal's own, 1 to 256 the palette, and
/// anything from [rgb] up a colour of its own.
abstract final class TerminalColor {
  static const own = 0;
  static const rgb = 1 << 24;

  static int palette(int index) => index + 1;
  static int of(int red, int green, int blue) =>
      rgb | (red & 255) << 16 | (green & 255) << 8 | (blue & 255);
}

/// One line of cells.
class TerminalLine {
  TerminalLine(int columns)
    : codes = Int32List(columns),
      styles = Int32List(columns),
      inks = Int32List(columns),
      papers = Int32List(columns);

  /// The character of each cell, 0 for an empty one.
  Int32List codes;
  Int32List styles;
  Int32List inks;
  Int32List papers;

  /// Marks above and below a character, by its cell.
  Map<int, String>? marks;

  /// Whether the line goes on in the next one because it was full, so that a
  /// copy joins them again.
  bool goesOn = false;

  /// Goes up with every change, for whoever keeps a drawing of it.
  int version = 0;

  int get length => codes.length;

  void _resize(int columns) {
    if (columns <= length) return;
    Int32List grown(Int32List from) => Int32List(columns)..setAll(0, from);
    codes = grown(codes);
    styles = grown(styles);
    inks = grown(inks);
    papers = grown(papers);
    version++;
  }

  void _clear(int from, int to, int paper) {
    final end = math.min(to, length);
    if (from >= end) return;
    codes.fillRange(from, end, 0);
    styles.fillRange(from, end, 0);
    inks.fillRange(from, end, 0);
    papers.fillRange(from, end, paper);
    marks?.removeWhere((cell, _) => cell >= from && cell < end);
    version++;
  }

  /// Moves the cells from [from] on by [by], to the right or to the left.
  void _shift(int from, int by, int columns, int paper) {
    final end = math.min(columns, length);
    if (by > 0) {
      final keep = end - from - by;
      if (keep > 0) {
        for (final list in [codes, styles, inks, papers]) {
          list.setRange(from + by, from + by + keep, list, from);
        }
      }
      marks = null;
      _clear(from, math.min(from + by, end), paper);
    } else {
      final keep = end - from + by;
      if (keep > 0) {
        for (final list in [codes, styles, inks, papers]) {
          list.setRange(from, from + keep, list, from - by);
        }
      }
      marks = null;
      _clear(math.max(from, end + by), end, paper);
    }
    version++;
  }

  /// The words of the line, without the empty end.
  String text([int from = 0, int? to]) {
    final end = math.min(to ?? length, length);
    final out = StringBuffer();
    var blanks = 0;
    for (var cell = from; cell < end; cell++) {
      if (styles[cell] & TerminalStyle.wideTail != 0) continue;
      final code = codes[cell];
      if (code == 0 || code == 0x20) {
        blanks++;
        continue;
      }
      out
        ..write(' ' * blanks)
        ..writeCharCode(code);
      blanks = 0;
      if (marks?[cell] case final marks?) out.write(marks);
    }
    return out.toString();
  }
}

/// The place and the look of what is written next.
class _Pen {
  int row = 0;
  int column = 0;
  int style = 0;
  int ink = 0;
  int paper = 0;
  bool originMode = false;
  List<bool> drawing = [false, false];
  int set = 0;

  _Pen copy() => _Pen()
    ..row = row
    ..column = column
    ..style = style
    ..ink = ink
    ..paper = paper
    ..originMode = originMode
    ..drawing = [...drawing]
    ..set = set;
}

enum _State { ground, escape, sequence, command, text, textEnd, charset, skip }

class Terminal {
  Terminal({
    this.columns = 80,
    this.rows = 24,
    this.history = 5000,
    this.onReply,
    this.onChange,
  }) {
    _main = [for (var i = 0; i < rows; i++) TerminalLine(columns)];
    _bottom = rows - 1;
    _tabs = _everyEighth();
    _decoder = const Utf8Decoder(
      allowMalformed: true,
    ).startChunkedConversion(_RuneSink(_take));
  }

  int columns;
  int rows;

  /// How many lines that scrolled away are kept.
  final int history;

  /// What the terminal answers to a question of the program: where the cursor
  /// is, what kind it is.
  final void Function(String reply)? onReply;
  final void Function()? onChange;

  late List<TerminalLine> _main;
  List<TerminalLine>? _second;
  late final ByteConversionSink _decoder;
  late Set<int> _tabs;
  var _pen = _Pen();
  var _saved = _Pen();
  _Pen? _savedMain;
  var _top = 0;
  late int _bottom;
  var _wraps = true;
  var _inserts = false;
  var _wrapWaits = false;
  int? _lastCode;

  /// Whether the arrow keys are asked for in their application form.
  bool applicationCursor = false;

  /// Whether a paste is asked to be marked as one.
  bool bracketedPaste = false;
  bool cursorShown = true;

  /// The name the program gave the window.
  String title = '';

  /// Goes up with every write.
  int version = 0;

  /// The lines that are kept, the screen being the last [rows] of them.
  List<TerminalLine> get lines => _second ?? _main;

  /// Whether a program has the whole screen to itself, which has no history.
  bool get isFullScreen => _second != null;
  int get screenStart => lines.length - rows;
  int get cursorRow => _pen.row;
  int get cursorColumn => math.min(_pen.column, columns - 1);

  // ─── Input ───────────────────────────────────────────────────────────────

  void write(List<int> bytes) {
    _decoder.add(bytes);
    version++;
    onChange?.call();
  }

  void writeText(String text) => write(utf8.encode(text));

  void resize(int columns, int rows) {
    if (columns == this.columns && rows == this.rows) return;
    if (columns < 1 || rows < 1) return;
    // Under a program that took the whole screen, the shell's cursor is the
    // one it left.
    final screens = [
      (_main, _second == null ? _pen.row : _savedMain?.row ?? this.rows - 1),
      if (_second case final second?) (second, _pen.row),
    ];
    for (final (screen, cursor) in screens) {
      final taller = rows - this.rows;
      if (taller > 0) {
        // Lines that scrolled away do not come back: the program is told the
        // new size and draws again.
        screen.addAll([for (var i = 0; i < taller; i++) TerminalLine(columns)]);
      } else {
        // The empty lines under the cursor go first.
        var spare = math.min(-taller, this.rows - 1 - cursor);
        while (spare-- > 0) {
          screen.removeLast();
        }
      }
      for (final line in screen) {
        line._resize(columns);
      }
    }
    final wasFrom = this.rows;
    this.columns = columns;
    this.rows = rows;
    _top = 0;
    _bottom = rows - 1;
    _tabs = _everyEighth();
    for (final pen in [_pen, ?_savedMain]) {
      if (rows < wasFrom) {
        final lost = wasFrom - rows - (wasFrom - 1 - pen.row);
        if (lost > 0) pen.row -= lost;
      }
      pen
        ..row = pen.row.clamp(0, rows - 1)
        ..column = math.min(pen.column, columns - 1);
    }
    _saved
      ..row = math.min(_saved.row, rows - 1)
      ..column = math.min(_saved.column, columns - 1);
    _wrapWaits = false;
    version++;
    onChange?.call();
  }

  /// Everything written so far, as text, wrapped lines joined.
  String get text => textBetween(0, lines.length);

  String textBetween(int from, int to) {
    final out = StringBuffer();
    for (var i = from; i < to; i++) {
      final line = lines[i];
      out.write(line.text(0, columns));
      if (!line.goesOn && i < to - 1) out.write('\n');
    }
    return out.toString().trimRight();
  }

  // ─── The parser ──────────────────────────────────────────────────────────

  var _state = _State.ground;
  final _parameters = <int?>[];
  var _digits = false;
  var _mark = '';
  var _between = '';
  final _command = StringBuffer();
  var _slot = 0;

  void _take(int code) {
    // A cancel ends whatever was under way.
    if (code == 0x18 || code == 0x1a) {
      _state = _State.ground;
      return;
    }
    switch (_state) {
      case _State.ground:
        code < 0x20 || code == 0x7f ? _control(code) : _put(code);
      case _State.escape:
        _escape(code);
      case _State.sequence:
        _sequence(code);
      case _State.charset:
        _pen.drawing[_slot] = code == 0x30;
        _state = _State.ground;
      case _State.skip:
        _state = _State.ground;
      case _State.command:
        // A name for the window, and the like: ended by a bell or by ESC \.
        if (code == 0x07) {
          _finishCommand();
        } else if (code == 0x1b) {
          _state = _State.textEnd;
        } else if (_command.length < 4096) {
          _command.writeCharCode(code);
        }
      case _State.text:
        // Words for a device nobody has here: read and dropped.
        if (code == 0x1b) _state = _State.textEnd;
        if (code == 0x07) _state = _State.ground;
      case _State.textEnd:
        if (code == 0x5c) {
          _finishCommand();
        } else {
          _command.clear();
          _state = _State.escape;
          _escape(code);
        }
    }
  }

  void _finishCommand() {
    final said = _command.toString();
    _command.clear();
    _state = _State.ground;
    final at = said.indexOf(';');
    if (at > 0 && const {'0', '2'}.contains(said.substring(0, at))) {
      title = said.substring(at + 1);
    }
  }

  void _control(int code) {
    switch (code) {
      case 0x08:
        if (_pen.column > 0) _pen.column = cursorColumn - 1;
        _wrapWaits = false;
      case 0x09:
        _tab();
      case 0x0a || 0x0b || 0x0c:
        _down();
      case 0x0d:
        _pen.column = 0;
        _wrapWaits = false;
      case 0x0e:
        _pen.set = 1;
      case 0x0f:
        _pen.set = 0;
      case 0x1b:
        _state = _State.escape;
    }
  }

  void _escape(int code) {
    _state = _State.ground;
    switch (String.fromCharCode(code)) {
      case '[':
        _parameters.clear();
        _digits = false;
        _mark = '';
        _between = '';
        _state = _State.sequence;
      case ']':
        _command.clear();
        _state = _State.command;
      case 'P' || 'X' || '^' || '_':
        _state = _State.text;
      case '(':
        _slot = 0;
        _state = _State.charset;
      case ')':
        _slot = 1;
        _state = _State.charset;
      case '*' || '+' || '-' || '.' || '/' || '#' || '%' || ' ':
        _state = _State.skip;
      case '7':
        _saved = _pen.copy();
      case '8':
        _restore();
      case 'D':
        _down();
      case 'E':
        _pen.column = 0;
        _down();
      case 'H':
        _tabs.add(_pen.column);
      case 'M':
        _up();
      case 'c':
        _reset();
    }
  }

  void _sequence(int code) {
    if (code >= 0x30 && code <= 0x39) {
      if (!_digits) {
        _parameters.add(0);
        _digits = true;
      }
      final value = (_parameters.last ?? 0) * 10 + code - 0x30;
      _parameters.last = math.min(value, 0xffffff);
    } else if (code == 0x3b || code == 0x3a) {
      if (!_digits) _parameters.add(null);
      _digits = false;
    } else if (code >= 0x3c && code <= 0x3f) {
      _mark = String.fromCharCode(code);
    } else if (code >= 0x20 && code <= 0x2f) {
      _between += String.fromCharCode(code);
    } else if (code >= 0x40 && code <= 0x7e) {
      _state = _State.ground;
      _run(String.fromCharCode(code));
    } else if (code < 0x20) {
      _control(code);
    }
  }

  /// The parameter at [index], at least 1 where that is what a missing one
  /// means.
  int _count([int index = 0]) {
    final value = index < _parameters.length ? _parameters[index] : null;
    return value == null || value == 0 ? 1 : value;
  }

  int _number(int index) =>
      index < _parameters.length ? _parameters[index] ?? 0 : 0;

  void _run(String last) {
    if (_mark == '?') {
      if (last == 'h' || last == 'l') _modes(on: last == 'h');
      return;
    }
    if (_mark == '>' && last == 'c') {
      onReply?.call('\x1b[>0;276;0c');
      return;
    }
    if (_mark.isNotEmpty) return;
    if (_between == '!' && last == 'p') return _softReset();
    if (_between.isNotEmpty) return;
    switch (last) {
      case 'A':
        _moveTo(math.max(_pen.row - _count(), _pen.row < _top ? 0 : _top));
      case 'B' || 'e':
        _moveTo(
          math.min(
            _pen.row + _count(),
            _pen.row > _bottom ? rows - 1 : _bottom,
          ),
        );
      case 'C' || 'a':
        _moveTo(_pen.row, cursorColumn + _count());
      case 'D':
        _moveTo(_pen.row, cursorColumn - _count());
      case 'E':
        _moveTo(math.min(_pen.row + _count(), _bottom), 0);
      case 'F':
        _moveTo(math.max(_pen.row - _count(), _top), 0);
      case 'G' || '`':
        _moveTo(_pen.row, _count() - 1);
      case 'H' || 'f':
        _moveTo(_count() - 1 + (_pen.originMode ? _top : 0), _count(1) - 1);
      case 'I':
        for (var i = _count(); i > 0; i--) {
          _tab();
        }
      case 'J':
        _eraseScreen(_number(0));
      case 'K':
        _eraseLine(_number(0));
      case 'L':
        _insertLines(_count());
      case 'M':
        _deleteLines(_count());
      case 'P':
        _line._shift(cursorColumn, -_count(), columns, _pen.paper);
        _wrapWaits = false;
      case 'S':
        for (var i = math.min(_count(), rows); i > 0; i--) {
          _scrollUp();
        }
      case 'T':
        for (var i = math.min(_count(), rows); i > 0; i--) {
          _scrollDown();
        }
      case 'X':
        _line._clear(cursorColumn, cursorColumn + _count(), _pen.paper);
        _wrapWaits = false;
      case 'Z':
        for (var i = _count(); i > 0; i--) {
          _tabBack();
        }
      case '@':
        _line._shift(cursorColumn, _count(), columns, _pen.paper);
        _wrapWaits = false;
      case 'b':
        if (_lastCode case final code?) {
          for (var i = math.min(_count(), columns * rows); i > 0; i--) {
            _put(code);
          }
        }
      case 'c':
        onReply?.call('\x1b[?62;22c');
      case 'd':
        _moveTo(_count() - 1 + (_pen.originMode ? _top : 0));
      case 'g':
        _number(0) == 3 ? _tabs.clear() : _tabs.remove(_pen.column);
      case 'h' || 'l':
        for (final mode in _parameters) {
          if (mode == 4) _inserts = last == 'h';
        }
      case 'm':
        _look();
      case 'n':
        if (_number(0) == 5) onReply?.call('\x1b[0n');
        if (_number(0) == 6) {
          final row = _pen.row - (_pen.originMode ? _top : 0);
          onReply?.call('\x1b[${row + 1};${cursorColumn + 1}R');
        }
      case 'r':
        final top = _count() - 1;
        final bottom = _parameters.length > 1 && _number(1) > 0
            ? math.min(_number(1), rows) - 1
            : rows - 1;
        if (top < bottom) {
          _top = top;
          _bottom = bottom;
          _moveTo(_pen.originMode ? top : 0, 0);
        }
      case 's':
        _saved = _pen.copy();
      case 'u':
        _restore();
    }
  }

  void _modes({required bool on}) {
    for (final mode in _parameters) {
      switch (mode) {
        case 1:
          applicationCursor = on;
        case 6:
          _pen.originMode = on;
          _moveTo(on ? _top : 0, 0);
        case 7:
          _wraps = on;
        case 25:
          cursorShown = on;
        case 47 || 1047:
          _switchScreen(on: on);
        case 1048:
          on ? _saved = _pen.copy() : _restore();
        case 1049:
          if (on) {
            _savedMain ??= _pen.copy();
            _switchScreen(on: true);
          } else {
            _switchScreen(on: false);
            if (_savedMain case final pen?) _pen = pen;
            _savedMain = null;
            _pen.row = math.min(_pen.row, rows - 1);
          }
        case 2004:
          bracketedPaste = on;
      }
    }
  }

  // ─── The look ────────────────────────────────────────────────────────────

  void _look() {
    if (_parameters.isEmpty) _parameters.add(0);
    for (var i = 0; i < _parameters.length; i++) {
      final code = _parameters[i] ?? 0;
      switch (code) {
        case 0:
          _pen
            ..style = 0
            ..ink = 0
            ..paper = 0;
        case 1:
          _pen.style |= TerminalStyle.bold;
        case 2:
          _pen.style |= TerminalStyle.dim;
        case 3:
          _pen.style |= TerminalStyle.italic;
        case 4 || 21:
          _pen.style |= TerminalStyle.underline;
        case 7:
          _pen.style |= TerminalStyle.inverse;
        case 8:
          _pen.style |= TerminalStyle.hidden;
        case 9:
          _pen.style |= TerminalStyle.strike;
        case 22:
          _pen.style &= ~(TerminalStyle.bold | TerminalStyle.dim);
        case 23:
          _pen.style &= ~TerminalStyle.italic;
        case 24:
          _pen.style &= ~TerminalStyle.underline;
        case 27:
          _pen.style &= ~TerminalStyle.inverse;
        case 28:
          _pen.style &= ~TerminalStyle.hidden;
        case 29:
          _pen.style &= ~TerminalStyle.strike;
        case >= 30 && <= 37:
          _pen.ink = TerminalColor.palette(code - 30);
        case 38 || 48:
          final (color, last) = _ownColor(i);
          i = last;
          if (color == null) continue;
          code == 38 ? _pen.ink = color : _pen.paper = color;
        case 39:
          _pen.ink = TerminalColor.own;
        case >= 40 && <= 47:
          _pen.paper = TerminalColor.palette(code - 40);
        case 49:
          _pen.paper = TerminalColor.own;
        case >= 90 && <= 97:
          _pen.ink = TerminalColor.palette(code - 90 + 8);
        case >= 100 && <= 107:
          _pen.paper = TerminalColor.palette(code - 100 + 8);
      }
    }
  }

  /// `38;5;n` or `38;2;r;g;b` from [at], and where it ends.
  (int?, int) _ownColor(int at) => switch (_number(at + 1)) {
    5 => (TerminalColor.palette(_number(at + 2) & 255), at + 2),
    2 => (
      TerminalColor.of(_number(at + 2), _number(at + 3), _number(at + 4)),
      at + 4,
    ),
    _ => (null, at + 1),
  };

  // ─── The screen ──────────────────────────────────────────────────────────

  TerminalLine get _line => lines[screenStart + _pen.row];

  void _put(int code) {
    if (code >= 0x80 && code < 0xa0) return;
    final width = terminalWidth(code);
    if (width == 0) return _addMark(code);
    var drawn = code;
    if (_pen.drawing[_pen.set] && code >= 0x5f && code <= 0x7e) {
      drawn = _lineDrawing.codeUnitAt(code - 0x5f);
    }
    if (_wrapWaits || _pen.column + width > columns) {
      if (_wraps) {
        _line.goesOn = true;
        _pen.column = 0;
        _down();
      } else {
        _pen.column = math.max(0, columns - width);
      }
      _wrapWaits = false;
    }
    final line = _line;
    final at = _pen.column;
    if (_inserts) line._shift(at, width, columns, _pen.paper);
    _splitWide(line, at);
    if (at + width < columns) _splitWide(line, at + width);
    final style = _pen.style | (width == 2 ? TerminalStyle.wide : 0);
    for (var cell = at; cell < math.min(at + width, columns); cell++) {
      line.codes[cell] = cell == at ? drawn : 0;
      line.styles[cell] = cell == at
          ? style
          : _pen.style | TerminalStyle.wideTail;
      line.inks[cell] = _pen.ink;
      line.papers[cell] = _pen.paper;
      line.marks?.remove(cell);
    }
    line.version++;
    _lastCode = code;
    if (at + width >= columns) {
      _pen.column = columns - 1;
      _wrapWaits = _wraps;
    } else {
      _pen.column = at + width;
    }
  }

  /// A wide character of which one half is written over goes whole.
  void _splitWide(TerminalLine line, int at) {
    if (line.styles[at] & TerminalStyle.wideTail == 0 || at == 0) return;
    line.codes[at - 1] = 0;
    line.styles[at - 1] = 0;
    line.styles[at] = 0;
  }

  void _addMark(int code) {
    final at = _wrapWaits ? columns - 1 : _pen.column - 1;
    if (at < 0) return;
    final line = _line;
    final cell = line.styles[at] & TerminalStyle.wideTail != 0 ? at - 1 : at;
    if (cell < 0 || line.codes[cell] == 0) return;
    final marks = line.marks ??= {};
    final held = marks[cell] ?? '';
    // Nobody writes more, and a stream of them would grow without end.
    if (held.length > 8) return;
    marks[cell] = held + String.fromCharCode(code);
    line.version++;
  }

  void _moveTo(int row, [int? column]) {
    final lowest = _pen.originMode ? _bottom : rows - 1;
    _pen
      ..row = row.clamp(_pen.originMode ? _top : 0, lowest)
      ..column = (column ?? cursorColumn).clamp(0, columns - 1);
    _wrapWaits = false;
  }

  void _down() {
    _wrapWaits = false;
    if (_pen.row == _bottom) {
      _scrollUp();
    } else if (_pen.row < rows - 1) {
      _pen.row++;
    }
  }

  void _up() {
    _wrapWaits = false;
    if (_pen.row == _top) {
      _scrollDown();
    } else if (_pen.row > 0) {
      _pen.row--;
    }
  }

  TerminalLine _blank() {
    final line = TerminalLine(columns);
    if (_pen.paper != 0) line._clear(0, columns, _pen.paper);
    return line;
  }

  void _scrollUp() {
    final screen = lines;
    final start = screenStart;
    if (_top == 0 && _second == null) {
      // What leaves the top of the main screen is kept.
      screen.insert(start + _bottom + 1, _blank());
      if (screen.length > history + rows) screen.removeAt(0);
    } else {
      screen
        ..removeAt(start + _top)
        ..insert(start + _bottom, _blank());
    }
  }

  void _scrollDown() {
    final start = screenStart;
    lines
      ..removeAt(start + _bottom)
      ..insert(start + _top, _blank());
  }

  void _insertLines(int count) {
    if (_pen.row < _top || _pen.row > _bottom) return;
    final start = screenStart;
    for (var i = math.min(count, _bottom - _pen.row + 1); i > 0; i--) {
      lines
        ..removeAt(start + _bottom)
        ..insert(start + _pen.row, _blank());
    }
    _pen.column = 0;
    _wrapWaits = false;
  }

  void _deleteLines(int count) {
    if (_pen.row < _top || _pen.row > _bottom) return;
    final start = screenStart;
    for (var i = math.min(count, _bottom - _pen.row + 1); i > 0; i--) {
      lines
        ..removeAt(start + _pen.row)
        ..insert(start + _bottom, _blank());
    }
    _pen.column = 0;
    _wrapWaits = false;
  }

  void _eraseLine(int what) {
    final line = _line;
    _wrapWaits = false;
    switch (what) {
      case 0:
        line._clear(cursorColumn, line.length, _pen.paper);
      case 1:
        line._clear(0, cursorColumn + 1, _pen.paper);
      case 2:
        line._clear(0, line.length, _pen.paper);
    }
    if (what != 1) line.goesOn = false;
  }

  void _eraseScreen(int what) {
    final start = screenStart;
    void whole(int from, int to) {
      for (var row = from; row < to; row++) {
        lines[start + row]
          .._clear(0, lines[start + row].length, _pen.paper)
          ..goesOn = false;
      }
    }

    switch (what) {
      case 0:
        _eraseLine(0);
        whole(_pen.row + 1, rows);
      case 1:
        whole(0, _pen.row);
        _eraseLine(1);
      case 2:
        whole(0, rows);
      case 3:
        // The lines that scrolled away, and not the screen.
        if (_second == null) _main.removeRange(0, start);
    }
  }

  void _tab() {
    _wrapWaits = false;
    var column = _pen.column + 1;
    while (column < columns - 1 && !_tabs.contains(column)) {
      column++;
    }
    _pen.column = math.min(column, columns - 1);
  }

  void _tabBack() {
    _wrapWaits = false;
    var column = _pen.column - 1;
    while (column > 0 && !_tabs.contains(column)) {
      column--;
    }
    _pen.column = math.max(column, 0);
  }

  Set<int> _everyEighth() => {
    for (var column = 8; column < columns; column += 8) column,
  };

  void _restore() {
    _pen = _saved.copy();
    _pen
      ..row = math.min(_pen.row, rows - 1)
      ..column = math.min(_pen.column, columns - 1);
    _wrapWaits = false;
  }

  void _switchScreen({required bool on}) {
    if (on == (_second != null)) return;
    _second = on
        ? [for (var i = 0; i < rows; i++) TerminalLine(columns)]
        : null;
    _top = 0;
    _bottom = rows - 1;
    _wrapWaits = false;
  }

  void _softReset() {
    _pen
      ..style = 0
      ..ink = 0
      ..paper = 0
      ..originMode = false
      ..drawing = [false, false]
      ..set = 0;
    _top = 0;
    _bottom = rows - 1;
    _wraps = true;
    _inserts = false;
    _wrapWaits = false;
    cursorShown = true;
    applicationCursor = false;
  }

  void _reset() {
    _switchScreen(on: false);
    _softReset();
    bracketedPaste = false;
    _tabs = _everyEighth();
    _savedMain = null;
    _saved = _Pen();
    _eraseScreen(2);
    _pen
      ..row = 0
      ..column = 0;
  }

  /// `_` to `~` of the line-drawing set, which `dialog` and `mc` draw boxes
  /// with.
  static const _lineDrawing = ' ◆▒␉␌␍␊°±␤␋┘┐┌└┼⎺⎻─⎼⎽├┤┴┬│≤≥π≠£·';
}

/// Hands on the characters of the decoded text one at a time.
class _RuneSink implements Sink<String> {
  _RuneSink(this.take);

  final void Function(int code) take;

  /// The first half of a character that came at the end of a piece.
  int? _half;

  @override
  void add(String text) {
    for (final unit in text.codeUnits) {
      if (_half case final half?) {
        _half = null;
        if (unit & 0xfc00 == 0xdc00) {
          take(0x10000 + ((half & 0x3ff) << 10) + (unit & 0x3ff));
          continue;
        }
      }
      unit & 0xfc00 == 0xd800 ? _half = unit : take(unit);
    }
  }

  @override
  void close() {}
}

/// How many cells a character takes: none for a mark that sits on the one
/// before it, two for East Asian ones and emoji.
int terminalWidth(int code) {
  if (code < 0x300) return 1;
  for (final (from, to) in _none) {
    if (code < from) break;
    if (code <= to) return 0;
  }
  for (final (from, to) in _double) {
    if (code < from) break;
    if (code <= to) return 2;
  }
  return 1;
}

const _none = [
  (0x0300, 0x036f),
  (0x0483, 0x0489),
  (0x0591, 0x05bd),
  (0x0610, 0x061a),
  (0x064b, 0x065f),
  (0x06d6, 0x06dc),
  (0x0e34, 0x0e3a),
  (0x0e47, 0x0e4e),
  (0x1ab0, 0x1aff),
  (0x1dc0, 0x1dff),
  (0x200b, 0x200f),
  (0x2028, 0x202e),
  (0x2060, 0x2064),
  (0x20d0, 0x20f0),
  (0xfe00, 0xfe0f),
  (0xfe20, 0xfe2f),
  (0xfeff, 0xfeff),
  (0xe0100, 0xe01ef),
];

const _double = [
  (0x1100, 0x115f),
  (0x231a, 0x231b),
  (0x23e9, 0x23ec),
  (0x25fd, 0x25fe),
  (0x2614, 0x2615),
  (0x2648, 0x2653),
  (0x26a1, 0x26a1),
  (0x2705, 0x2705),
  (0x270a, 0x270b),
  (0x2728, 0x2728),
  (0x274c, 0x274c),
  (0x2753, 0x2755),
  (0x2795, 0x2797),
  (0x2b1b, 0x2b1c),
  (0x2b50, 0x2b50),
  (0x2e80, 0x303e),
  (0x3041, 0x33ff),
  (0x3400, 0x4dbf),
  (0x4e00, 0x9fff),
  (0xa000, 0xa4cf),
  (0xac00, 0xd7a3),
  (0xf900, 0xfaff),
  (0xfe30, 0xfe6f),
  (0xff00, 0xff60),
  (0xffe0, 0xffe6),
  (0x1f004, 0x1f004),
  (0x1f0cf, 0x1f0cf),
  (0x1f18e, 0x1f19a),
  (0x1f200, 0x1f320),
  (0x1f32d, 0x1f64f),
  (0x1f680, 0x1f6fc),
  (0x1f7e0, 0x1f7eb),
  (0x1f90c, 0x1faff),
  (0x20000, 0x3fffd),
];

/// A key that is not a character, as the bytes a terminal sends for it.
enum TerminalKey {
  up('A'),
  down('B'),
  right('C'),
  left('D'),
  home('H'),
  end('F'),
  pageUp('5~'),
  pageDown('6~'),
  insert('2~'),
  delete('3~'),
  f1('P'),
  f2('Q'),
  f3('R'),
  f4('S'),
  f5('15~'),
  f6('17~'),
  f7('18~'),
  f8('19~'),
  f9('20~'),
  f10('21~'),
  f11('23~'),
  f12('24~');

  const TerminalKey(this._tail);

  final String _tail;

  /// [application] is the form a full-screen program asks for its arrows in.
  String sequence({
    bool application = false,
    bool shift = false,
    bool alt = false,
    bool control = false,
  }) {
    final modifier = 1 + (shift ? 1 : 0) + (alt ? 2 : 0) + (control ? 4 : 0);
    if (_tail.endsWith('~')) {
      final number = _tail.substring(0, _tail.length - 1);
      return modifier == 1 ? '\x1b[$number~' : '\x1b[$number;$modifier~';
    }
    if (modifier != 1) return '\x1b[1;$modifier$_tail';
    final function = index >= f1.index && index <= f4.index;
    return application || function ? '\x1bO$_tail' : '\x1b[$_tail';
  }
}

/// [text] as it is typed with Control held: `c` is 0x03. A character that has
/// no such form goes as it is.
String terminalControl(String text) {
  if (text.isEmpty) return text;
  final code = text.toUpperCase().codeUnitAt(0);
  final control = switch (code) {
    >= 0x40 && <= 0x5f => code - 0x40,
    0x20 => 0,
    0x3f => 0x7f,
    0x2f => 0x1f,
    _ => null,
  };
  return control == null
      ? text
      : String.fromCharCode(control) + text.substring(1);
}
