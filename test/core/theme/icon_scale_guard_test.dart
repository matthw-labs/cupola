import 'dart:io';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:flutter_test/flutter_test.dart';

/// An icon's size follows the text beside it, from seven tokens
/// (`DesignTokens.sizeIcon*`: 14, 16, 18, 20, 24, 32, 48). A hand-written number
/// on a glyph is how 13 sizes crept into the app, and the same role drew at
/// three of them in three files.
///
/// Scans the source, comments included: an example that shows `size: 18` is
/// the first thing a new call site copies. Two kinds of glyph are sized from
/// their box as an expression (`PairCodeSlot.size * 0.6`), and a multiplication
/// by a fraction passes for that reason.
void main() {
  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => !f.path.startsWith('lib/core/generated/'))
      .where((f) => !f.path.endsWith('/window_chrome.dart'))
      .toList(growable: false);

  test('the seven icon tokens hold the scale 14, 16, 18, 20, 24, 32, 48', () {
    expect(DesignTokens.sizeIconXxs, 14);
    expect(DesignTokens.sizeIconXs, 16);
    expect(DesignTokens.sizeIconS, 18);
    expect(DesignTokens.sizeIcon, 20);
    expect(DesignTokens.sizeIconL, 24);
    expect(DesignTokens.sizeIconXl, 32);
    expect(DesignTokens.sizeIconXxl, 48);
  });

  test('no icon in lib/ is sized by a hand-written number', () {
    final offenders = <String>[
      for (final file in libFiles)
        ...iconSizeOffenders(file.path, file.readAsStringSync()),
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'An icon takes its size from DesignTokens.sizeIconXxs (14, beside '
          'micro or caption text), sizeIconXs (16), sizeIconS '
          '(18), sizeIcon (20), sizeIconL (24), sizeIconXl (32) or sizeIconXxl '
          '(48), by the text beside it. A glyph sized from its box is an '
          'expression with a fraction (`PairCodeSlot.size * 0.6`). Never a '
          'bare number on Icon(size:), iconSize:, or an icon or glyph constant.',
    );
  });

  test('the guard catches a planted offender', () {
    const planted = '''
const a = Icon(Symbols.add_rounded, size: 18);
final b = Icon(Symbols.add_rounded, size: compact ? 17 : 19);
final c = ServiceIcon(service, size: 22);
final d = AnimatedIcon(icon: x, size: 16);
final e = ImageIcon(asset, size: DesignTokens.sizeIconS);
final f = Icon(Symbols.add_rounded, size: PairCodeSlot.size * 0.6);
final g = Icon(Symbols.add_rounded, size: DesignTokens.sizeIcon);
final h = Icon(Symbols.add_rounded, size: side);
final i = Icon(Symbols.add_rounded, size: 22 * 0.64);
final w = Widget(iconSize: 22);
const double _glyphSize = 14;
static const double kIconSize = 12.0;
static const double _dotSize = 8;
static const double _iconBox = DesignTokens.sizeIconL;
''';
    final caught = iconSizeOffenders(
      'planted.dart',
      planted,
    ).map((line) => int.parse(line.split(':')[1].split(' ').first)).toList();
    expect(caught, [1, 2, 3, 4, 9, 10, 11, 12]);
  });
}

/// The `size:` of an `Icon`-family call, `iconSize:` on any call, and an icon
/// or glyph constant, when the value is a bare number. Each offender reads
/// `path:line  reason`.
List<String> iconSizeOffenders(String path, String source) {
  final out = <String>[];

  int lineOf(int index) =>
      '\n'.allMatches(source.substring(0, index)).length + 1;

  for (final call in _iconCall.allMatches(source)) {
    final args = _topLevelArgs(source, call.end);
    for (final arg in args) {
      final match = _sizeArg.matchAsPrefix(arg.trimLeft());
      if (match == null) continue;
      final value = arg.trimLeft().substring(match.end);
      if (_hasBareNumber(value)) {
        out.add('$path:${lineOf(call.start)}  ${call.group(1)} size: $value');
      }
    }
  }

  for (final named in _iconSizeNamed.allMatches(source)) {
    final value = named.group(1)!;
    if (_hasBareNumber(value)) {
      out.add('$path:${lineOf(named.start)}  iconSize: $value');
    }
  }

  for (final constant in _iconConstant.allMatches(source)) {
    out.add(
      '$path:${lineOf(constant.start)}  ${constant.group(1)} = '
      '${constant.group(2)}',
    );
  }

  return out;
}

final _iconCall = RegExp(r'\b(Icon|ServiceIcon|AnimatedIcon|ImageIcon)\(');
final _sizeArg = RegExp(r'size\s*:\s*');
final _iconSizeNamed = RegExp(r'\biconSize\s*[:=]\s*([^,;)\n]+)');
final _iconConstant = RegExp(
  r'\b(?:const|final)\s+(?:double\s+|num\s+|int\s+)?'
  r'(\w*(?:icon|glyph)\w*)\s*=\s*(\d+(?:\.\d+)?)\s*;',
  caseSensitive: false,
);
final _numberLiteral = RegExp(r'(?<![\w.])\d+(?:\.\d+)?(?!\w)');

/// True when [expr] holds a numeric literal that is not the closing fraction
/// of a named measure (`size * 0.6` passes; `compact ? 17 : 19` and
/// `22 * 0.64` fail).
bool _hasBareNumber(String expr) {
  for (final m in _numberLiteral.allMatches(expr)) {
    final before = expr.substring(0, m.start).trimRight();
    final after = expr.substring(m.end).trimLeft();
    // Only the fraction of a measure with a name passes: `22 * 0.64` is a
    // hand-written size with arithmetic around it.
    final isFraction = before.isNotEmpty && before.endsWith('*');
    if (!isFraction || after.isNotEmpty) return true;
  }
  return false;
}

/// The top-level arguments of the call whose `(` ends just before [start].
List<String> _topLevelArgs(String source, int start) {
  final args = <String>[];
  var depth = 1;
  var argStart = start;
  for (var i = start; i < source.length && depth > 0; i++) {
    final c = source[i];
    if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) {
        args.add(source.substring(argStart, i));
      }
    } else if (c == ',' && depth == 1) {
      args.add(source.substring(argStart, i));
      argStart = i + 1;
    }
  }
  return args;
}
