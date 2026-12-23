import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/proxmox/domain/console/terminal.dart';
import 'package:cupola/features/proxmox/presentation/console/console_input.dart';

/// The colours of the console. They are the program's own, not Cupola's: a
/// shell says what it means with sixteen of them, and it chose them for a dark
/// screen, so the screen is dark on both of the app's themes.
abstract final class ConsoleColors {
  static const paper = Color(0xff101113);
  static const ink = Color(0xffe4e5e7);

  /// The sixteen of ANSI: eight, then their brighter ones.
  static const named = [
    Color(0xff2b2d31),
    Color(0xffff7b72),
    Color(0xff7ee787),
    Color(0xffe3b341),
    Color(0xff79b8ff),
    Color(0xffd2a8ff),
    Color(0xff76e3ea),
    Color(0xffc9ccd1),
    Color(0xff8a8f98),
    Color(0xffffa198),
    Color(0xffa5f3ab),
    Color(0xfff2cc60),
    Color(0xffa5d1ff),
    Color(0xffe2c5ff),
    Color(0xffa8f0f5),
    Color(0xffffffff),
  ];

  /// The colour behind [code] of a cell. Null for the console's own.
  static Color? of(int code) {
    if (code == TerminalColor.own) return null;
    if (code >= TerminalColor.rgb) return Color(0xff000000 | code & 0xffffff);
    final index = code - 1;
    if (index < 16) return named[index];
    if (index >= 232) {
      final grey = 8 + (index - 232) * 10;
      return Color.fromARGB(255, grey, grey, grey);
    }
    int step(int part) => part == 0 ? 0 : 55 + part * 40;
    final cube = index - 16;
    return Color.fromARGB(
      255,
      step(cube ~/ 36),
      step(cube ~/ 6 % 6),
      step(cube % 6),
    );
  }
}

/// A terminal's screen, with what scrolled away above it, and the keyboard
/// under it.
class TerminalView extends StatefulWidget {
  const TerminalView({
    super.key,
    required this.terminal,
    required this.changes,
    required this.input,
    required this.onSize,
    this.scale = 1,
  });

  final Terminal terminal;

  /// Tells when the terminal has something new to draw.
  final Listenable changes;
  final ConsoleInput input;
  final void Function(int columns, int rows) onSize;

  /// How large the characters are: the console keeps a size of its own, since a
  /// screen of cells cannot follow the system's and still hold a line of 80.
  final double scale;

  @override
  State<TerminalView> createState() => _TerminalViewState();
}

class _TerminalViewState extends State<TerminalView> {
  final _scroll = ScrollController();

  /// Whether the end is in view, which a new line then follows.
  var _atEnd = true;

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_changed);
    _scroll.addListener(() {
      final position = _scroll.position;
      _atEnd = position.pixels >= position.maxScrollExtent - 4;
    });
  }

  @override
  void didUpdateWidget(TerminalView old) {
    super.didUpdateWidget(old);
    if (old.changes != widget.changes) {
      old.changes.removeListener(_changed);
      widget.changes.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.changes.removeListener(_changed);
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_atEnd) _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!.mono
        .weight(FontWeight.w400)
        .copyWith(height: 1.25, letterSpacing: 0, color: ConsoleColors.ink);
    final scaler = TextScaler.linear(widget.scale);
    final cell = _cellOf(style, scaler);
    return LayoutBuilder(
      builder: (context, box) {
        final columns = math.max(
          20,
          ((box.maxWidth - 2 * AppSpacing.m) / cell.width).floor(),
        );
        final rows = math.max(4, (box.maxHeight / cell.height).floor());
        final terminal = widget.terminal;
        if (columns != terminal.columns || rows != terminal.rows) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onSize(columns, rows);
          });
          if (_atEnd) _toEnd();
        }
        final cursorLine = terminal.screenStart + terminal.cursorRow;
        return ConsoleKeyboard(
          input: widget.input,
          child: Semantics(
            label: 'Console',
            // The screen as it is now: what a reader can read back.
            value: terminal.textBetween(
              terminal.screenStart,
              terminal.lines.length,
            ),
            textField: true,
            excludeSemantics: true,
            child: ColoredBox(
              color: ConsoleColors.paper,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
                child: ListView.builder(
                  controller: _scroll,
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.zero,
                  itemExtent: cell.height,
                  itemCount: terminal.lines.length,
                  itemBuilder: (context, index) => CustomPaint(
                    painter: _LinePainter(
                      line: terminal.lines[index],
                      columns: terminal.columns,
                      cell: cell,
                      style: style,
                      scaler: scaler,
                      cursor: terminal.cursorShown && index == cursorLine
                          ? terminal.cursorColumn
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  static final _cells = <(TextStyle, TextScaler), Size>{};

  static Size _cellOf(TextStyle style, TextScaler scaler) =>
      _cells.putIfAbsent((style, scaler), () {
        final painter = TextPainter(
          text: TextSpan(text: 'M' * 20, style: style),
          textScaler: scaler,
          textDirection: TextDirection.ltr,
        )..layout();
        final size = Size(painter.width / 20, painter.height.ceilToDouble());
        painter.dispose();
        return size;
      });
}

/// One line of cells: the papers, then the characters in runs of one look, then
/// the cursor.
class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.line,
    required this.columns,
    required this.cell,
    required this.style,
    required this.scaler,
    required this.cursor,
  }) : version = line.version;

  final TerminalLine line;
  final int version;
  final int columns;
  final Size cell;
  final TextStyle style;
  final TextScaler scaler;
  final int? cursor;

  @override
  void paint(Canvas canvas, Size size) {
    final end = math.min(columns, line.length);
    var at = 0;
    while (at < end) {
      final look = line.styles[at] & ~TerminalStyle.wideTail;
      final ink = line.inks[at];
      final paper = line.papers[at];
      final wide = look & TerminalStyle.wide != 0;
      var to = at + 1;
      final text = StringBuffer()..write(_character(at));
      // A character that is not plain Latin may come from another face, of
      // another width: it is drawn on its own, in its own cell.
      if (!wide && _isPlain(line.codes[at])) {
        while (to < end &&
            line.styles[to] == line.styles[at] &&
            line.inks[to] == ink &&
            line.papers[to] == paper &&
            _isPlain(line.codes[to])) {
          text.write(_character(to));
          to++;
        }
      } else if (wide) {
        to = math.min(at + 2, end);
      }
      _run(canvas, at, to, text.toString(), look, ink, paper);
      at = to;
    }
    if (cursor case final column?) {
      final rect = Rect.fromLTWH(
        column * cell.width,
        0,
        cell.width,
        cell.height,
      );
      canvas.drawRect(rect, Paint()..color = ConsoleColors.ink);
      if (column < end && line.codes[column] != 0) {
        _text(canvas, column, _character(column), ConsoleColors.paper, 0);
      }
    }
  }

  static bool _isPlain(int code) =>
      code < 0x250 || code >= 0x2500 && code < 0x2580;

  String _character(int at) {
    final code = line.codes[at];
    if (code == 0) return ' ';
    return String.fromCharCode(code) + (line.marks?[at] ?? '');
  }

  void _run(
    Canvas canvas,
    int from,
    int to,
    String text,
    int look,
    int inkCode,
    int paperCode,
  ) {
    var ink = ConsoleColors.of(inkCode);
    var paper = ConsoleColors.of(paperCode);
    // Bold has always meant bright for the first eight.
    if (look & TerminalStyle.bold != 0 && inkCode >= 1 && inkCode <= 8) {
      ink = ConsoleColors.named[inkCode - 1 + 8];
    }
    if (look & TerminalStyle.inverse != 0) {
      (ink, paper) = (paper ?? ConsoleColors.paper, ink ?? ConsoleColors.ink);
    }
    if (paper != null) {
      canvas.drawRect(
        Rect.fromLTWH(
          from * cell.width,
          0,
          (to - from) * cell.width + 0.5,
          cell.height,
        ),
        Paint()..color = paper,
      );
    }
    if (look & TerminalStyle.hidden != 0 || text.trim().isEmpty) return;
    var colour = ink ?? ConsoleColors.ink;
    if (look & TerminalStyle.dim != 0) colour = colour.withValues(alpha: 0.65);
    _text(canvas, from, text, colour, look);
  }

  void _text(Canvas canvas, int from, String text, Color colour, int look) {
    var drawn = style.copyWith(
      color: colour,
      fontStyle: look & TerminalStyle.italic != 0 ? FontStyle.italic : null,
      decoration: TextDecoration.combine([
        if (look & TerminalStyle.underline != 0) TextDecoration.underline,
        if (look & TerminalStyle.strike != 0) TextDecoration.lineThrough,
      ]),
      decorationColor: colour,
    );
    if (look & TerminalStyle.bold != 0) drawn = drawn.weight(FontWeight.w600);
    final painter = TextPainter(
      text: TextSpan(text: text, style: drawn),
      textScaler: scaler,
      textDirection: TextDirection.ltr,
    )..layout();
    painter
      ..paint(canvas, Offset(from * cell.width, 0))
      ..dispose();
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.line != line ||
      old.version != version ||
      old.columns != columns ||
      old.cursor != cursor ||
      old.style != style ||
      old.scaler != scaler;
}
