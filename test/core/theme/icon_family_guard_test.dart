import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app draws one glyph family: **Material Symbols Rounded**.
///
/// Every interface glyph is `Symbols.<name>_rounded`, its axes set by the
/// theme (`fill` 0, `wght` 400, `GRAD` −25 in the dark room, `opsz` 20) and
/// by the few states that change them: the lit tab and play fill, the lit
/// tab steps to 500, the desktop rail draws at 300. Material Icons
/// (`Icons.*`) is another drawing with one weight and no axes, and the
/// Outlined and Sharp styles of Symbols are other families; one of them
/// beside the rounded set reads as a stray.
///
/// A source scan, comments and doc examples included: an example that shows
/// another family is the first thing a new call site copies.
void main() {
  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => !f.path.startsWith('lib/core/generated/'))
      .toList(growable: false);

  test('no glyph in lib/ is a Material Icons glyph', () {
    final offenders = [
      for (final file in libFiles)
        for (final (index, line) in file.readAsLinesSync().indexed)
          for (final hit in _materialIcons.allMatches(line))
            '${file.path}:${index + 1}  ${hit.group(0)}',
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'Use Symbols.<name>_rounded (package:material_symbols_icons/'
          'symbols.dart). Selection is a fill, not another glyph: '
          'Icon(Symbols.x_rounded, fill: selected ? 1 : 0).',
    );
  });

  test('every Symbols glyph in lib/ is the rounded style', () {
    final offenders = [
      for (final file in libFiles)
        for (final (index, line) in file.readAsLinesSync().indexed)
          for (final name in _symbolNames(line))
            if (!name.endsWith('_rounded'))
              '${file.path}:${index + 1}  Symbols.$name',
    ];
    expect(
      offenders,
      isEmpty,
      reason: 'Use the _rounded glyph: Symbols.settings_rounded.',
    );
  });

  test('the matchers tell the families apart', () {
    const planted = '''
const a = Icon(Icons.settings_rounded);
const b = Icon(Symbols.delete);
const c = Icon(Symbols.delete_rounded);
const d = Icon(Symbols.settings_sharp);
/// selectedIcon: Icons.home,
''';
    expect(
      [for (final hit in _materialIcons.allMatches(planted)) hit.group(0)],
      ['Icons.settings_rounded', 'Icons.home'],
    );
    expect(
      [
        for (final line in planted.split('\n'))
          for (final name in _symbolNames(line))
            if (!name.endsWith('_rounded')) name,
      ],
      ['delete', 'settings_sharp'],
    );
  });
}

final _materialIcons = RegExp(r'\bIcons\.[a-z][a-z0-9_]*');

final _symbolPattern = RegExp(r'\bSymbols\.([a-z][a-z0-9_]*)');

Iterable<String> _symbolNames(String line) =>
    _symbolPattern.allMatches(line).map((m) => m.group(1)!);
