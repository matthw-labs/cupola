import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers/code_scan.dart';

/// Motion comes from the tokens: **an animation's duration and curve are read
/// from `AppAnimation`, never written at the call.**
///
/// The motion tokens name every role the app animates. A call site that writes
/// its own `Curves.*`, `Cubic(…)`, or a `Duration(…)` literal as the length of
/// an animation has stepped off the table in `design/system/README.md`: the
/// brand book then describes a motion the app does not run. A number that is
/// neither a token nor a motion's own tempo lives as a named constant beside
/// the motion it belongs to, so the call reads a name, not a number.
///
/// A source scan through `code_scan.dart`, so a comment or a string that
/// names a curve is not a use. Allowed: `Duration.zero` (the Reduce Motion
/// jump), a named constant passed as the duration, and anything in
/// `lib/core/app_animation.dart`, where the tokens are read.
///
/// Two rules, both checked on the code and both naming `path:line`:
/// - `Curves.` and `Cubic(` are never written outside `AppAnimation`.
/// - a `Duration(` literal is never the value of `duration:`,
///   `reverseDuration:`, `transitionDuration:` or `reverseTransitionDuration:`,
///   nor passed inside an `animateTo(` or `animateBack(` call.
///
/// [_allowed] is the reviewed exception list. An entry names the file, the
/// text of the line it excuses, and why the rule does not apply there.
void main() {
  final files = [
    for (final file in libCode())
      if (file.path != 'lib/core/app_animation.dart') file,
  ];

  test('lib/ has code to scan', () {
    expect(files.length, greaterThan(300));
  });

  test('no call site writes its own curve or durations', () {
    final offenders = [
      for (final file in files)
        for (final hit in _offendersIn(file.path, file.code))
          if (!_isAllowed(file.path, hit)) hit,
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'An animation takes its duration and curve from AppAnimation '
          '(design/tokens/core.json, the motion group). A new number belongs '
          'as a named constant beside the motion it is for, and a curve the '
          'tokens do not name gets a token first. Offenders:\n'
          '${offenders.join('\n')}',
    );
  });

  test('every allow-list entry still excuses a live line', () {
    for (final entry in _allowed) {
      final file = files.where((f) => f.path == entry.path);
      expect(file, isNotEmpty, reason: 'No file ${entry.path} under lib/.');
      expect(
        file.single.code.split('\n').any((l) => l.contains(entry.line)),
        isTrue,
        reason: 'Allow-list line is gone from ${entry.path}: remove the entry.',
      );
    }
  });

  group('the matcher', () {
    test('catches each rule on planted offenders', () {
      const planted = '''
final a = AnimatedOpacity(curve: Curves.easeOut, duration: _d);
final b = Tween(begin: 0, end: 1).animate(CurvedAnimation(parent: c, curve: const Cubic(0.2, 0.8, 0.2, 1)));
final c = AnimatedContainer(
  duration: const Duration(milliseconds: 320),
);
final d = PageRouteBuilder(transitionDuration: Duration(milliseconds: 1));
final e = PageRouteBuilder(reverseTransitionDuration: Duration.zero);
await controller.animateTo(1, duration: Duration(milliseconds: 120));
await controller.animateBack(0, duration: const Duration(milliseconds: 80));
''';
      final hits = _offendersIn('lib/zz_planted.dart', codeOf(planted));
      expect(hits, [
        'lib/zz_planted.dart:1  final a = AnimatedOpacity(curve: Curves.easeOut, duration: _d);',
        'lib/zz_planted.dart:2  final b = Tween(begin: 0, end: 1).animate(CurvedAnimation(parent: c, curve: const Cubic(0.2, 0.8, 0.2, 1)));',
        'lib/zz_planted.dart:4  duration: const Duration(milliseconds: 320),',
        'lib/zz_planted.dart:6  final d = PageRouteBuilder(transitionDuration: Duration(milliseconds: 1));',
        'lib/zz_planted.dart:8  await controller.animateTo(1, duration: Duration(milliseconds: 120));',
        'lib/zz_planted.dart:9  await controller.animateBack(0, duration: const Duration(milliseconds: 80));',
      ]);
    });

    test('passes tokens, named durations, Duration.zero and comments', () {
      const clean = '''
// curve: Curves.easeOut and Cubic(0.2, 0.8, 0.2, 1) in a comment.
/// duration: Duration(milliseconds: 320) in a doc comment.
final a = AnimatedOpacity(
  curve: AppAnimation.standardCurve,
  duration: AppAnimation.standard,
);
final b = AnimatedRotation(duration: _manageStep, curve: AppAnimation.linearCurve);
final c = AnimatedSwitcher(duration: reduce ? Duration.zero : AppAnimation.standard);
await controller.animateTo(1, duration: Duration.zero);
final d = Timer(const Duration(milliseconds: 700), go);
final e = 'curve: Curves.easeOut';
''';
      expect(_offendersIn('lib/zz_clean.dart', codeOf(clean)), isEmpty);
    });
  });
}

/// The reviewed exceptions: each excuses one line of one file, and says why.
const _allowed = <({String path, String line, String reason})>[
  (
    path: 'lib/core/widgets/interactive_search_sheet.dart',
    line: 'duration: const Duration(seconds: 5),',
    reason:
        'A SnackBar\'s length (how long an error stays up), not a motion. '
        'Timers and SnackBar lengths are out of the motion table by design.',
  ),
];

bool _isAllowed(String path, String hit) =>
    _allowed.any((entry) => entry.path == path && hit.contains(entry.line));

final _curve = RegExp(r'\bCurves\.|\bCubic\(');

final _durationArgument = RegExp(
  r'\b(?:duration|reverseDuration|transitionDuration|reverseTransitionDuration)'
  r'\s*:\s*(?:const\s+)?Duration\(',
);

final _animateCall = RegExp(r'\b(?:animateTo|animateBack)\(');

/// The offenders in one file's [code] (already through [codeOf]), each as
/// `path:line  <the code of that line>`.
List<String> _offendersIn(String path, String code) {
  final lines = code.split('\n');
  String at(int offset) {
    final line = '\n'.allMatches(code.substring(0, offset)).length;
    return '$path:${line + 1}  ${lines[line].trim()}';
  }

  final hits = <String>[
    for (final match in _curve.allMatches(code)) at(match.start),
    for (final match in _durationArgument.allMatches(code)) at(match.start),
  ];

  for (final call in _animateCall.allMatches(code)) {
    var depth = 0;
    for (var i = call.end - 1; i < code.length; i++) {
      final c = code[i];
      if (c == '(') depth++;
      if (c == ')') {
        depth--;
        if (depth == 0) break;
      }
      if (depth > 0 && code.startsWith('Duration(', i)) hits.add(at(i));
    }
  }
  return hits.toSet().toList()..sort(); // one line, one report
}
