import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/domain/console/terminal.dart';

void main() {
  List<String> screen(Terminal terminal) => [
    for (final line in terminal.lines.skip(terminal.screenStart))
      line.text(0, terminal.columns),
  ];

  test('writes, wraps and scrolls', () {
    final terminal = Terminal(columns: 5, rows: 3)
      ..writeText('abcdefg\r\nhi\r\njk\r\nl');
    expect(screen(terminal), ['hi', 'jk', 'l']);
    expect(terminal.text, 'abcdefg\nhi\njk\nl');
    expect(terminal.cursorRow, 2);
    expect(terminal.cursorColumn, 1);
  });

  test('a full line waits for the next character before it wraps', () {
    final terminal = Terminal(columns: 5, rows: 3)..writeText('abcde');
    expect(terminal.cursorRow, 0);
    terminal.writeText('\r\nx');
    expect(screen(terminal), ['abcde', 'x', '']);
  });

  test('a character that comes in two pieces is one', () {
    final bytes = utf8.encode('è🙂日');
    final terminal = Terminal(columns: 10, rows: 1);
    for (final byte in bytes) {
      terminal.write([byte]);
    }
    expect(screen(terminal), ['è🙂日']);
    expect(terminal.cursorColumn, 5);
  });

  test('a wide character that does not fit goes to the next line', () {
    final terminal = Terminal(columns: 3, rows: 2)..writeText('ab日');
    expect(screen(terminal), ['ab', '日']);
  });

  test('writing over half a wide character takes all of it', () {
    final terminal = Terminal(columns: 6, rows: 1)..writeText('日本\x1b[2Gx');
    expect(screen(terminal), [' x本']);
  });

  test('marks stay on their character', () {
    final terminal = Terminal(columns: 6, rows: 1)..writeText('e\u0301a');
    expect(screen(terminal), ['e\u0301a']);
    expect(terminal.cursorColumn, 2);
  });

  test('moves and erases', () {
    final terminal = Terminal(columns: 10, rows: 3)
      ..writeText('one\r\ntwo\r\nthree\x1b[2;2H\x1b[K');
    expect(screen(terminal), ['one', 't', 'three']);
    terminal.writeText('\x1b[1J');
    expect(screen(terminal), ['', '', 'three']);
    terminal.writeText('\x1b[2J');
    expect(screen(terminal), ['', '', '']);
  });

  test('inserts and deletes characters and lines', () {
    final terminal = Terminal(columns: 10, rows: 3)
      ..writeText('abcdef\x1b[1;3H\x1b[2@');
    expect(screen(terminal).first, 'ab  cdef');
    terminal.writeText('\x1b[3P');
    expect(screen(terminal).first, 'abdef');
    terminal.writeText('\x1b[L');
    expect(screen(terminal), ['', 'abdef', '']);
    terminal.writeText('\x1b[M');
    expect(screen(terminal), ['abdef', '', '']);
  });

  test('scrolls only inside the region a program sets', () {
    final terminal = Terminal(columns: 5, rows: 4)
      ..writeText('a\r\nb\r\nc\r\nd\x1b[2;3r\x1b[3;1H\n');
    expect(screen(terminal), ['a', 'c', '', 'd']);
    terminal.writeText('\x1b[2;1H\x1bM');
    expect(screen(terminal), ['a', '', 'c', 'd']);
    // A line that leaves a region is not history.
    expect(terminal.lines, hasLength(4));
  });

  test('keeps what scrolls away, up to its limit', () {
    final terminal = Terminal(columns: 5, rows: 2, history: 3)
      ..writeText([for (var i = 0; i < 9; i++) '$i'].join('\r\n'));
    expect(terminal.text, '4\n5\n6\n7\n8');
  });

  test('the second screen leaves the first as it was', () {
    final terminal = Terminal(columns: 10, rows: 2)
      ..writeText('shell\$ \x1b[?1049h\x1b[2J\x1b[Hvim');
    expect(terminal.isFullScreen, isTrue);
    expect(screen(terminal), ['vim', '']);
    terminal.writeText('\x1b[?1049l');
    expect(terminal.isFullScreen, isFalse);
    expect(screen(terminal), ['shell\$', '']);
    expect(terminal.cursorColumn, 7);
  });

  test('colours, of every kind', () {
    final terminal = Terminal(columns: 10, rows: 1)
      ..writeText(
        '\x1b[1;31ma\x1b[0;38;5;200mb\x1b[48;2;1;2;3mc\x1b[97;7md\x1b[me',
      );
    final line = terminal.lines.first;
    expect(line.styles[0], TerminalStyle.bold);
    expect(line.inks[0], TerminalColor.palette(1));
    expect(line.inks[1], TerminalColor.palette(200));
    expect(line.papers[2], TerminalColor.of(1, 2, 3));
    expect(line.inks[3], TerminalColor.palette(15));
    expect(line.styles[3], TerminalStyle.inverse);
    expect(line.inks[4], TerminalColor.own);
    expect(line.styles[4], 0);
  });

  test('draws boxes', () {
    final terminal = Terminal(columns: 10, rows: 1)
      ..writeText('\x1b(0lqk\x1b(Bq');
    expect(screen(terminal), ['┌─┐q']);
  });

  test('answers where it is and what it is', () {
    final replies = <String>[];
    Terminal(
      columns: 10,
      rows: 5,
      onReply: replies.add,
    ).writeText('\x1b[3;4H\x1b[6n\x1b[5n\x1b[c');
    expect(replies, ['\x1b[3;4R', '\x1b[0n', '\x1b[?62;22c']);
  });

  test('a window title is kept out of the screen', () {
    final terminal = Terminal(columns: 20, rows: 1)
      ..writeText('\x1b]0;root@pve: ~\x07ok\x1b]2;two\x1b\\!');
    expect(terminal.title, 'two');
    expect(screen(terminal), ['ok!']);
  });

  test('a sequence nobody knows draws nothing', () {
    final terminal = Terminal(columns: 20, rows: 1)
      ..writeText('\x1b[?2026h\x1b[>4;1m\x1bP+q544e\x1b\\\x1b[3 qa');
    expect(screen(terminal), ['a']);
  });

  test('grows and shrinks around the cursor', () {
    final terminal = Terminal(columns: 10, rows: 4)
      ..writeText('a\r\nb\r\nc\r\nd');
    terminal.resize(6, 2);
    expect(screen(terminal), ['c', 'd']);
    expect(terminal.cursorRow, 1);
    terminal.resize(12, 4);
    expect(terminal.lines, hasLength(6));
    expect(terminal.cursorRow, 1);
    terminal.writeText('e');
    expect(screen(terminal), ['c', 'de', '', '']);
  });

  test('shrinking takes the empty end first', () {
    final terminal = Terminal(columns: 10, rows: 4)..writeText('a');
    terminal.resize(10, 2);
    expect(terminal.lines, hasLength(2));
    expect(screen(terminal), ['a', '']);
  });

  test('keys', () {
    expect(TerminalKey.up.sequence(), '\x1b[A');
    expect(TerminalKey.up.sequence(application: true), '\x1bOA');
    expect(TerminalKey.right.sequence(control: true), '\x1b[1;5C');
    expect(TerminalKey.delete.sequence(), '\x1b[3~');
    expect(TerminalKey.f1.sequence(), '\x1bOP');
    expect(TerminalKey.f5.sequence(shift: true), '\x1b[15;2~');
    expect(terminalControl('c'), '\x03');
    expect(terminalControl('['), '\x1b');
    expect(terminalControl('1'), '1');
  });

  test('a screen made smaller under a full-screen program keeps the last lines '
      'of the shell', () {
    final terminal = Terminal(columns: 20, rows: 6);
    terminal.writeText('1\r\n2\r\n3\r\n4\r\n5\r\n\$ vim');
    terminal
      ..writeText('\x1b[?1049h\x1b[H')
      ..resize(20, 3)
      ..writeText('\x1b[?1049l');
    expect(terminal.text, endsWith('4\n5\n\$ vim'));
    expect(terminal.cursorRow, 2);
  });
}
