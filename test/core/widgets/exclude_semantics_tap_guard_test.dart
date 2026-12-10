import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The rule this file enforces: **a `Semantics` that silences its child and has
/// a tappable child offers the tap itself.**
///
/// `excludeSemantics: true` drops everything the child said, its tap included,
/// so a row that speaks one sentence for a button must carry `onTap` on the
/// `Semantics` itself. Without it the node reads out and cannot be activated
/// through the accessibility tree. `_ReasonRow` lost its tap this way.
///
/// It is a source scan: a `Semantics(...)` whose own arguments (before `child:`)
/// hold `excludeSemantics: true` and no `onTap`, over a child that draws an
/// `InkWell`, a `PressableScale`, a button or an `onTap`/`onPressed`. The files
/// below already had the shape when the rule was written, and some may be
/// fine (the tap is a decoration the row does not offer), but none was checked
/// against a screen reader. They are a ratchet: the list only shrinks. Fix a
/// file by giving its `Semantics` an `onTap`, then take it off the list; a new
/// file that offends fails here.
void main() {
  /// Files with the shape from before the rule.
  const knownMissingTap = <String>{
    'lib/features/activity/presentation/widgets/activity_section.dart',
    'lib/features/home/presentation/edit_home_page.dart',
    'lib/features/home/presentation/widgets/continue_watching_module.dart',
    'lib/features/home/presentation/widgets/home_header.dart',
    'lib/features/home/presentation/widgets/home_module_frame.dart',
    'lib/features/home/presentation/widgets/home_module_parts.dart',
    'lib/features/import/presentation/blocked_import_parts.dart',
    'lib/features/media/presentation/media_manage_parts.dart',
    'lib/features/media/presentation/shelf_page.dart',
    'lib/features/stream/presentation/widgets/stream_poster_tile.dart',
    'lib/features/truenas/presentation/data_protection/truenas_data_protection_screen.dart',
    'lib/features/truenas/presentation/datasets/truenas_dataset_detail_screen.dart',
  };

  final libFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList(growable: false);

  /// The text between the parenthesis opened just before [from] and its match.
  String span(String source, int from) {
    var depth = 1;
    var i = from;
    for (; i < source.length && depth > 0; i++) {
      final c = source[i];
      if (c == '(') depth++;
      if (c == ')') depth--;
    }
    return source.substring(from, i - 1);
  }

  /// Whether [source] holds a `Semantics` that silences a tappable child and
  /// offers no tap of its own.
  bool silencesATap(String source) {
    final ownTap = RegExp(r'\bonTap\s*:');
    final childTap = RegExp(
      r'\b(?:onTap|onPressed|onLongPress)\s*:|InkWell\(|PressableScale\(|'
      r'(?:Filled|Elevated|Text|Outlined|Icon)Button\(',
    );
    for (final match in RegExp(r'\bSemantics\(').allMatches(source)) {
      final body = span(source, match.end);
      if (!body.contains('excludeSemantics: true')) continue;
      final at = body.indexOf('child:');
      final own = at < 0 ? body : body.substring(0, at);
      final child = at < 0 ? '' : body.substring(at);
      if (!ownTap.hasMatch(own) && childTap.hasMatch(child)) return true;
    }
    return false;
  }

  test('lib/ has files to scan', () {
    expect(libFiles, isNotEmpty);
  });

  test('a Semantics that silences a tappable child offers the tap', () {
    final offenders = <String>{
      for (final file in libFiles)
        if (silencesATap(file.readAsStringSync())) file.path,
    };

    expect(
      offenders.difference(knownMissingTap),
      isEmpty,
      reason:
          'A `Semantics(excludeSemantics: true, ...)` over a tappable child '
          'drops the child\'s tap action. Give the `Semantics` an `onTap` (and '
          '`button: true` or `link: true`), as `_ReasonRow` does.',
    );
    expect(
      knownMissingTap.difference(offenders),
      isEmpty,
      reason:
          'These files offer the tap now. Take them off `knownMissingTap` in '
          'this test, so the list only shrinks.',
    );
  });

  test('the scan tells a silenced tap from an offered one', () {
    // The control case: an empty result above proves nothing if the scan
    // cannot see the shape it is looking for.
    expect(
      silencesATap(
        'Semantics(button: true, excludeSemantics: true, '
        'child: InkWell(onTap: go))',
      ),
      isTrue,
    );
    expect(
      silencesATap(
        'Semantics(button: true, excludeSemantics: true, onTap: go, '
        'child: InkWell(onTap: go))',
      ),
      isFalse,
    );
    expect(
      silencesATap('Semantics(excludeSemantics: true, child: Text("a"))'),
      isFalse,
    );
  });
}
