import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers/code_scan.dart';

/// Corners are **continuous**: a rounded superellipse, never a circular arc.
///
/// The brand book drew every corner continuous, and the code drew about four
/// hundred of them circular: every `BoxDecoration` with a `borderRadius`,
/// every `ClipRRect`, every ink splash and every field. Beside the few
/// superellipses the theme already drew (a button, a dialog), a circular
/// corner of the same radius reads as a different, rounder object.
///
/// So the circular forms are not written in `lib/`:
///
/// - `RoundedRectangleBorder`, `ClipRRect`, `OutlineInputBorder`: use
///   `RoundedSuperellipseBorder`, `ClipRSuperellipse`, `ShapedInputBorder`
///   with a `RoundedSuperellipseBorder` shape.
/// - A `borderRadius` on a `BoxDecoration`: use a `ShapeDecoration` whose
///   shape is a `RoundedSuperellipseBorder` (its `shadows` are the
///   `boxShadow`, its shape's `side` the `Border.all`).
/// - A `borderRadius` on `InkWell`, `InkResponse` or `Material`: pass the
///   superellipse as `customBorder` or `shape`.
/// - `RRect` in a painter (`drawRRect`, `clipRRect`, `addRRect`,
///   `RRect.from…`): use `RSuperellipse` and its canvas and path calls.
///
/// A circle (`BoxShape.circle`, `ClipOval`, `CircleBorder`) and a capsule
/// (`StadiumBorder`) have no corner to draw continuous, and pass. A
/// decoration whose border has one side only cannot be a shape's outline;
/// those are in [_oneSided], with the reason.
void main() {
  final files = libCode();

  test('no corner in lib/ is drawn circular', () {
    final offenders = [
      for (final file in files)
        for (final hit in _circularCornersIn(file.path, file.code))
          if (!_oneSided.containsKey(_fileOf(hit))) hit,
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'Draw the corner continuous: RoundedSuperellipseBorder, '
          'ClipRSuperellipse, ShapeDecoration, ShapedInputBorder, '
          'RSuperellipse.',
    );
  });

  test('every one-sided exception is still a BoxDecoration with a radius', () {
    final hits = {
      for (final file in files)
        for (final hit in _circularCornersIn(file.path, file.code))
          _fileOf(hit),
    };
    expect([
      for (final where in _oneSided.keys)
        if (!hits.contains(where)) where,
    ], isEmpty);
  });

  test('the matcher catches each circular form, and passes the rest', () {
    const planted = '''
final a = RoundedRectangleBorder(borderRadius: r);
final b = ClipRRect(borderRadius: r, child: c);
final c = BoxDecoration(color: x, borderRadius: r);
final d = BoxDecoration(shape: BoxShape.circle);
final e = InkWell(borderRadius: r, onTap: f);
final f = Material(shape: s, child: c);
final g = OutlineInputBorder(borderSide: s);
final h = canvas.drawRRect(rrect, paint);
final i = RRect.fromRectAndRadius(rect, radius);
final j = ShapeDecoration(shape: RoundedSuperellipseBorder(borderRadius: r));
final k = ClipRSuperellipse(borderRadius: r, child: c);
// final l = ClipRRect(borderRadius: r);
final m = Text('ClipRRect(');
''';
    expect(_circularCornersIn('lib/zz.dart', codeOf(planted)), [
      'lib/zz.dart:1  RoundedRectangleBorder(',
      'lib/zz.dart:2  ClipRRect(',
      'lib/zz.dart:7  OutlineInputBorder(',
      'lib/zz.dart:8  drawRRect(',
      'lib/zz.dart:9  RRect.fromRectAndRadius(',
      'lib/zz.dart:3  BoxDecoration(borderRadius:',
      'lib/zz.dart:5  InkWell(borderRadius:',
    ]);
  });
}

/// Decorations that keep a circular corner, each with the reason.
const _oneSided = <String, String>{
  'lib/features/shell/presentation/desktop/command_deck.dart':
      'The deck\'s foot: a top border only, which a shape cannot draw.',
};

/// The file of a hit (`path:line  form`).
String _fileOf(String hit) => hit.substring(0, hit.indexOf(':'));

final _circularForms = RegExp(
  r'\b(?:RoundedRectangleBorder\(|ClipRRect\(|OutlineInputBorder\(|'
  r'drawRRect\(|drawDRRect\(|clipRRect\(|addRRect\(|RRect\.from\w*\()',
);
final _decoration = RegExp(r'\bBoxDecoration\(');
final _inked = RegExp(r'\b(?:InkWell|InkResponse|Material)\(');

List<String> _circularCornersIn(String path, String code) {
  String at(int offset) =>
      '$path:${'\n'.allMatches(code.substring(0, offset)).length + 1}';
  return [
    for (final hit in _circularForms.allMatches(code))
      '${at(hit.start)}  ${hit.group(0)}',
    for (final call in callsOf(path, code, _decoration))
      if (call.names('borderRadius'))
        '${call.where}  BoxDecoration(borderRadius:',
    for (final (index, call) in callsOf(path, code, _inked).indexed)
      if (call.names('borderRadius'))
        '${call.where}  ${_inked.allMatches(code).elementAt(index).group(0)}'
            'borderRadius:',
  ];
}
