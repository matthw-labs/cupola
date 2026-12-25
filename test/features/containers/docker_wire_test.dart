/// Docker's log as it comes over the wire, and the two traps in it: frames that
/// a terminal's log does not have, and a line cut across two of them.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/containers/data/docker_wire.dart';

List<int> _frame(List<int> text, {int stream = 1}) => [
  ...(ByteData(8)
        ..setUint8(0, stream)
        ..setUint32(4, text.length))
      .buffer
      .asUint8List(),
  ...text,
];

List<String> _texts(List<LogLine> lines) => [for (final l in lines) l.text];

void main() {
  test('puts a line back that was cut inside a letter', () {
    final bytes = utf8.encode('già fatto\n');
    // `à` is two bytes: the cut falls between them.
    final lines = logLinesOfFrames([
      ..._frame(bytes.sublist(0, 3)),
      ..._frame(bytes.sublist(3)),
    ]);

    expect(_texts(lines), ['già fatto']);
  });

  test('two streams sent one after the other go back in their order', () {
    final lines = inWrittenOrder(
      logLinesOf(
        'a line from before the times\n'
        '2026-12-24T23:48:01.365784000Z two\n'
        '2026-12-24T23:48:11.369019000Z four\n'
        '  and what follows it\n'
        '2026-12-24T23:47:56.360610000Z one\n'
        '2026-12-24T23:48:06.365968000Z three\n'
        '2026-12-24T23:48:11.369019000Z five, in the same instant\n',
      ),
    );

    expect(_texts(lines), [
      'a line from before the times',
      'one',
      'two',
      'three',
      'four',
      '  and what follows it',
      'five, in the same instant',
    ]);
  });

  test('reads both streams in the order they were written', () {
    final lines = logLinesOfFrames([
      ..._frame(utf8.encode('one\n')),
      ..._frame(utf8.encode('two\n'), stream: 2),
      ..._frame(utf8.encode('three\n')),
    ]);

    expect(_texts(lines), ['one', 'two', 'three']);
  });

  test('a container with a terminal has no frames', () {
    expect(_texts(logLinesOfFrames(utf8.encode('plain\r\ntext\n'))), [
      'plain',
      'text',
    ]);
  });

  test('an answer that broke off keeps what arrived', () {
    final whole = _frame(utf8.encode('first\n'));
    final broken = _frame(utf8.encode('second line\n')).sublist(0, 14);

    expect(_texts(logLinesOfFrames([...whole, ...broken])), [
      'first',
      'second',
    ]);
    expect(logLinesOfFrames(const []), isEmpty);
  });

  test('takes the time off the front of a line, and only a time', () {
    final stamped = LogLine.stamped('2026-12-21T21:15:33.676376240Z hello  ');
    expect(stamped.timestamp, DateTime.utc(2026, 12, 21, 21, 15, 33, 676, 376));
    expect(stamped.text, 'hello');

    // An empty line Docker stamped is a line, with its time.
    final empty = LogLine.stamped('2026-12-21T21:15:33.676376240Z');
    expect(empty.timestamp, isNotNull);
    expect(empty.text, isEmpty);

    final bare = LogLine.stamped('2026 was a good year');
    expect(bare.timestamp, isNull);
    expect(bare.text, '2026 was a good year');
  });
}
