/// The keys of a VNC screen, by the numbers X11 gives them.
library;

abstract final class VncKey {
  static const backspace = 0xff08;
  static const tab = 0xff09;
  static const enter = 0xff0d;
  static const escape = 0xff1b;
  static const home = 0xff50;
  static const left = 0xff51;
  static const up = 0xff52;
  static const right = 0xff53;
  static const down = 0xff54;
  static const pageUp = 0xff55;
  static const pageDown = 0xff56;
  static const end = 0xff57;
  static const insert = 0xff63;
  static const f1 = 0xffbe;
  static const shift = 0xffe1;
  static const control = 0xffe3;
  static const alt = 0xffe9;
  static const superKey = 0xffeb;
  static const delete = 0xffff;

  static int function(int number) => f1 + number - 1;

  /// The key that writes [code]: Latin letters are their own number, and the
  /// rest have a place of their own.
  static int of(int code) => switch (code) {
    0x0a || 0x0d => enter,
    0x09 => tab,
    0x08 || 0x7f => backspace,
    0x1b => escape,
    < 0x100 => code,
    _ => 0x01000000 + code,
  };

  /// Whether a keyboard of the layout QEMU starts with needs Shift for it.
  /// QEMU turns the key into a place on that keyboard, and a capital is the
  /// same place as its small letter.
  static bool needsShift(int code) =>
      code >= 0x41 && code <= 0x5a || _shifted.contains(code);

  static final Set<int> _shifted = '~!@#\$%^&*()_+{}|:"<>?'.codeUnits.toSet();
}
