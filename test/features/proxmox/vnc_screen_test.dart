import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/proxmox/domain/console/vnc_keys.dart';
import 'package:cupola/features/proxmox/domain/console/vnc_password.dart';
import 'package:cupola/features/proxmox/domain/console/vnc_screen.dart';

Uint8List _hex(String text) => Uint8List.fromList([
  for (var i = 0; i < text.length; i += 2)
    int.parse(text.substring(i, i + 2), radix: 16),
]);

List<int> _short(int value) => [value >> 8 & 255, value & 255];
List<int> _long(int value) => [
  ..._short(value >> 16 & 0xffff),
  ..._short(value & 0xffff),
];

/// A server's side of the conversation.
class _Server {
  _Server({int width = 4, int height = 3}) {
    screen = VncScreen(
      password: 'secret12',
      send: sent.add,
      onFrame: () {
        frames++;
        screen.ask(whole: false);
      },
      onClipboard: (text) => copied = text,
    );
    screen.receive('RFB 003.008\n'.codeUnits);
    screen.receive([1, 2]);
    screen.receive(List.generate(16, (i) => i));
    screen.receive([0, 0, 0, 0]);
    screen.receive([
      ..._short(width),
      ..._short(height),
      ...List.filled(16, 0),
      ..._long(2),
      ...'vm'.codeUnits,
    ]);
  }

  late final VncScreen screen;
  final sent = <Uint8List>[];
  var frames = 0;
  String? copied;

  /// An update of one rectangle.
  List<int> update(int x, int y, int w, int h, int encoding, List<int> body) =>
      [
        0,
        0,
        ..._short(1),
        ..._short(x),
        ..._short(y),
        ..._short(w),
        ..._short(h),
        ..._long(encoding),
        ...body,
      ];

  /// The red of every point: enough to tell a picture.
  List<int> get reds => [
    for (var at = 0; at < screen.pixels.length; at += 4) screen.pixels[at],
  ];
}

void main() {
  test('DES, by the vectors of its standard', () {
    expect(
      desEncryptBlock(_hex('0123456789ABCDEF'), _hex('133457799BBCDFF1')),
      _hex('85E813540F0AB405'),
    );
    expect(
      desEncryptBlock(_hex('4E6F772069732074'), _hex('0123456789ABCDEF')),
      _hex('3FA40E8A984D4815'),
    );
  });

  test('signs in, asks for its format and the whole picture', () {
    final server = _Server();
    expect(String.fromCharCodes(server.sent[0]), 'RFB 003.008\n');
    expect(server.sent[1], [2]);
    expect(
      server.sent[2],
      vncChallengeAnswer(
        Uint8List.fromList(List.generate(16, (i) => i)),
        'secret12',
      ),
    );
    expect(server.sent[3], [1]);
    expect(server.sent[4].first, 0);
    expect(server.sent[5].first, 2);
    expect(server.sent[6], [3, 0, 0, 0, 0, 0, 0, 4, 0, 3]);
    expect(server.screen.name, 'vm');
    expect(server.screen.isReady, isTrue);
  });

  test('a refusal is said in the words of the server', () {
    final screen = VncScreen(password: 'x', send: (_) {})
      ..receive('RFB 003.008\n'.codeUnits)
      ..receive([1, 2])
      ..receive(List.filled(16, 0))
      ..receive([0, 0, 0, 1]);
    expect(
      () => screen.receive([..._long(3), ...'No!'.codeUnits]),
      throwsA(isA<VncRefused>().having((e) => e.reason, 'reason', 'No!')),
    );
  });

  test('raw points, in pieces of any length', () {
    final server = _Server();
    final update = server.update(1, 1, 2, 2, 0, [
      for (final red in [1, 2, 3, 4]) ...[red, 0, 0, 0],
    ]);
    for (final byte in update) {
      server.screen.receive([byte]);
    }
    expect(server.reds, [0, 0, 0, 0, 0, 1, 2, 0, 0, 3, 4, 0]);
    expect(server.screen.pixels[3], 255);
    expect(server.frames, 1);
    // What changed next is asked for.
    expect(server.sent.last, [3, 1, 0, 0, 0, 0, 0, 4, 0, 3]);
  });

  test('a copy of a part that overlaps itself', () {
    final server = _Server(width: 1, height: 4);
    server.screen.receive(
      server.update(0, 0, 1, 4, 0, [
        for (final red in [1, 2, 3, 4]) ...[red, 0, 0, 0],
      ]),
    );
    server.screen.receive(server.update(0, 1, 1, 3, 1, [0, 0, 0, 0]));
    expect(server.reds, [1, 1, 2, 3]);
  });

  test('hextile', () {
    final server = _Server(width: 18, height: 1);
    server.screen.receive(
      server.update(0, 0, 18, 1, 5, [
        // Paper, ink and one part in the ink, two points wide at 3.
        2 | 4 | 8, 9, 0, 0, 0, 7, 0, 0, 0, 1, 0x30, 0x10,
        // The next tile, as it comes.
        1, 5, 0, 0, 0, 6, 0, 0, 0,
      ]),
    );
    expect(server.reds, [9, 9, 9, 7, 7, ...List.filled(11, 9), 5, 6]);
  });

  group('zrle', () {
    List<int> packed(List<int> tiles) {
      final filter = RawZLibFilter.deflateFilter()
        ..process(tiles, 0, tiles.length);
      final out = <int>[];
      while (true) {
        final piece = filter.processed(end: false);
        if (piece == null || piece.isEmpty) break;
        out.addAll(piece);
      }
      return [..._long(out.length), ...out];
    }

    test('one colour', () {
      final server = _Server(width: 2, height: 2);
      server.screen.receive(
        server.update(0, 0, 2, 2, 16, packed([1, 8, 0, 0])),
      );
      expect(server.reds, [8, 8, 8, 8]);
    });

    test('a palette, packed to the byte at the end of each row', () {
      final server = _Server(width: 3, height: 2);
      server.screen.receive(
        server.update(
          0,
          0,
          3,
          2,
          16,
          packed([2, 1, 0, 0, 2, 0, 0, 0x40, 0xa0]),
        ),
      );
      expect(server.reds, [1, 2, 1, 2, 1, 2]);
    });

    test('runs, of points and of a palette', () {
      final server = _Server(width: 3, height: 2);
      server.screen.receive(
        server.update(0, 0, 3, 2, 16, packed([128, 5, 0, 0, 3, 6, 0, 0, 1])),
      );
      expect(server.reds, [5, 5, 5, 5, 6, 6]);
    });

    test('runs of a palette', () {
      final server = _Server(width: 3, height: 2);
      server.screen.receive(
        server.update(
          0,
          0,
          3,
          2,
          16,
          packed([130, 1, 0, 0, 2, 0, 0, 0, 0x81, 4]),
        ),
      );
      expect(server.reds, [1, 2, 2, 2, 2, 2]);
    });
  });

  test('a new size empties the picture and asks for all of it', () {
    final server = _Server();
    server.screen.receive(server.update(0, 0, 2, 2, -223, const []));
    expect((server.screen.width, server.screen.height), (2, 2));
    expect(server.sent.last, [3, 0, 0, 0, 0, 0, 0, 2, 0, 2]);
  });

  test('a part outside the screen is refused', () {
    final server = _Server();
    expect(
      () => server.screen.receive(server.update(3, 0, 2, 1, 0, const [])),
      throwsA(isA<VncRefused>()),
    );
  });

  test('what the guest copied', () {
    final server = _Server();
    server.screen.receive([3, 0, 0, 0, ..._long(2), ...'hi'.codeUnits]);
    expect(server.copied, 'hi');
  });

  test('keys and the pointer', () {
    final server = _Server();
    server.screen.key(VncKey.enter, down: true);
    expect(server.sent.last, [4, 1, 0, 0, 0, 0, 0xff, 0x0d]);
    server.screen.pointer(99, 1, VncButton.right);
    expect(server.sent.last, [5, 4, 0, 3, 0, 1]);
    expect(VncKey.of('è'.runes.first), 0xe8);
    expect(VncKey.of('€'.runes.first), 0x010020ac);
    expect(VncKey.needsShift('A'.runes.first), isTrue);
    expect(VncKey.needsShift('a'.runes.first), isFalse);
  });
}
