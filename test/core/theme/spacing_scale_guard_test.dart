import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers/code_scan.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';

/// Space and corners come **from the scale, by name**.
///
/// Two ways off it. A token nudged by a point or three (`AppSpacing.l - 1`,
/// `AppSpacing.xs + 2`): a value the scale does not have, or has under
/// another name, written to make one screen look right on the day. And a
/// number written where a step belongs (`EdgeInsets.all(12)`,
/// `SizedBox(height: 7)`, `BorderRadius.circular(18)`): two hundred and
/// twenty-five of them had gathered, fifty-five off the scale, until every
/// one was read by its step's name or given a token of its own
/// (`DesignTokens.sizeDotInset`, `AppRadius.bubble`). A gap the scale does
/// not hold is a decision for the scale, not for a call site.
///
/// What is checked: a literal that is the whole value (or a branch of a
/// `?:`) of an `EdgeInsets` argument, of a gap (`SizedBox` with only a
/// `height` or a `width`), of a `spacing` argument, or of a
/// `Radius.circular`/`BorderRadius.circular`. Sums with a size
/// (`AppSpacing.gutter + 36`, an icon beside its gap), multiples
/// (`2 * AppSpacing.gutter`) and formulas (`(line - dot) / 2`) are geometry,
/// and pass. Zero passes. A few points of geometry that is not spacing (a
/// ring that eats its own inset, a hairline's inset) are in [_geometry], each
/// with its reason.
void main() {
  final files = libCode();

  test('lib/ has code to scan', () {
    expect(files.length, greaterThan(300));
  });

  test('no spacing token is nudged off the scale', () {
    final offenders = [
      for (final file in files) ..._nudgesIn(file.path, file.code),
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'Use the scale step itself (AppSpacing.x2s, xs, s, m, row, l, '
          'slabY, gutter, xl, x2l, section, x3l, x4l, top). If none fits, the '
          'scale is what changes.',
    );
  });

  test('no spacing or radius is a number written at the call site', () {
    final offenders = [
      for (final file in files)
        for (final hit in _literalsIn(file.path, file.code))
          if (!_isGeometry(hit)) hit,
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'Read the step by its name: AppSpacing.m for 8, AppSpacing.l for '
          '12, AppRadius.control for 14 … A value off the scale moves to the '
          'nearest step, or becomes a token in design/tokens/core.json.',
    );
  });

  test('every geometry exception is still in the code', () {
    final hits = [
      for (final file in files) ..._literalsIn(file.path, file.code),
    ];
    final unused = [
      for (final key in _geometry.keys)
        if (!hits.any((h) => _isGeometryOf(h, key))) '${key.path}  ${key.line}',
    ];
    expect(
      unused,
      isEmpty,
      reason: 'Drop the entry, or move it with its line.',
    );
  });

  group('the matchers', () {
    test('catch a nudge either way round, and pass geometry', () {
      const planted = '''
const a = AppSpacing.l - 1;
const b = EdgeInsets.all(AppSpacing.xs + 2);
const c = 3 + AppSpacing.m;
const d = AppSpacing.gutter + 36;
const e = 2 * AppSpacing.gutter;
const f = AppSpacing.m * 2;
const g = AppSpacing.l - 12.5;
const i = width * 3 / 2 + AppSpacing.m;
const j = AppSpacing.m + 2 * line(title);
// const h = AppSpacing.l - 1;
''';
      expect(_nudgesIn('lib/zz_planted.dart', codeOf(planted)), [
        'lib/zz_planted.dart:1  AppSpacing.l - 1',
        'lib/zz_planted.dart:2  AppSpacing.xs + 2',
        'lib/zz_planted.dart:3  3 + AppSpacing.m',
      ]);
    });

    test('catch a literal step, and pass sums, formulas and sizes', () {
      const planted = '''
final a = EdgeInsets.all(12);
final b = EdgeInsets.symmetric(
  horizontal: AppSpacing.gutter,
  vertical: 7,
);
final c = SizedBox(height: 8);
final d = Row(spacing: 6, children: []);
final e = BorderRadius.circular(18);
final f = EdgeInsets.only(top: selected ? 3 : 0);
final g = EdgeInsets.only(left: 38 + AppSpacing.m);
final h = EdgeInsets.only(top: (line - 7) / 2);
final i = SizedBox(width: 44, child: x);
final j = SizedBox(height: 0);
final k = BorderRadius.circular(AppRadius.chip);
final l = EdgeInsets.only(bottom: i == n - 1 ? 0 : AppSpacing.m);
// final m = EdgeInsets.all(12);
final n = Text('EdgeInsets.all(12)');
''';
      expect(
        [
          for (final hit in _literalsIn('lib/zz_planted.dart', codeOf(planted)))
            hit.split('  |  ').first,
        ],
        [
          'lib/zz_planted.dart:1  12',
          'lib/zz_planted.dart:4  7',
          'lib/zz_planted.dart:6  8',
          'lib/zz_planted.dart:7  6',
          'lib/zz_planted.dart:8  18',
          'lib/zz_planted.dart:9  3',
        ],
      );
    });
  });
}

/// The points of geometry that stay numbers, each with its reason: the file
/// and the code of the line, so an edit above it does not orphan the entry.
const _geometry = <({String path, String line}), String>{
  (
    path: 'lib/features/dockge/presentation/dockge_overview_screen.dart',
    line: 'margin: const EdgeInsets.only(top: 1),',
  ): 'The lens sits one point down, on the row text\'s optical centre.',
  (
    path: 'lib/features/dockge/presentation/dockge_overview_screen.dart',
    line: 'padding: EdgeInsets.all(selected ? 3 : 4),',
  ): 'The ring eats its one-point stroke out of the padding (3 lit, 4 at '
      'rest) so the 16pt box does not grow.',
  (
    path: 'lib/features/media/presentation/report_problem_sheet.dart',
    line: 'padding: const EdgeInsets.all(3),',
  ): 'A hand-drawn radio: the 16pt dot inside a 22pt ring.',
  (
    path: 'lib/features/media/presentation/media_report_row.dart',
    line: 'padding: const EdgeInsets.symmetric(vertical: 3),',
  ): 'A 16pt shimmer standing in for a 22pt line: (22 - 16) / 2.',
  (
    path: 'lib/features/shell/presentation/desktop/desktop_nav_rail.dart',
    line: 'padding: const EdgeInsets.symmetric(horizontal: 3),',
  ): 'The badge disc\'s floor: the numeral fills an 18pt disc.',
  (
    path: 'lib/features/home/presentation/widgets/your_requests_module.dart',
    line: 'padding: const EdgeInsets.only(top: 1),',
  ): 'A glyph set on the cap height of the line beside it.',
  (
    path: 'lib/features/home/presentation/widgets/stack_health_module.dart',
    line: 'padding: const EdgeInsets.only(top: 1),',
  ): 'A glyph set on the cap height of the line beside it.',
  (
    path: 'lib/core/widgets/page_tabs.dart',
    line: 'padding: const EdgeInsets.all(1),',
  ): 'The track\'s hairline: the segments sit inside its one-point edge.',
  (
    path: 'lib/core/widgets/app_empty_state.dart',
    line: 'padding: const EdgeInsets.only(top: 1),',
  ): 'A glyph set on the cap height of the line beside it.',
};

bool _isGeometryOf(String hit, ({String path, String line}) key) =>
    hit.startsWith('${key.path}:') && hit.endsWith('|  ${key.line}');

bool _isGeometry(String hit) =>
    _geometry.keys.any((key) => _isGeometryOf(hit, key));

final _nudge = RegExp(
  r'AppSpacing\.\w+\s*[-+]\s*[1-3](?![\d.]|\s*[*/])|(?<=[(,:=?]\s*)[1-3]\s*\+\s*AppSpacing\.\w+',
);

List<String> _nudgesIn(String path, String code) {
  // Both alternatives name `AppSpacing.`, so a file without it cannot hit.
  // Most of lib/ does not name it, and the regex is the slow part of the scan.
  if (!code.contains('AppSpacing.')) return const [];
  return [
    for (final hit in _nudge.allMatches(code))
      '$path:${_lineOf(code, hit.start)}  ${hit.group(0)}',
  ];
}

final _insets = RegExp(
  r'\bEdgeInsets(?:Directional)?\.(?:all|symmetric|only|fromLTRB|fromSTEB)\(',
);
final _gap = RegExp(r'\bSizedBox\(');
final _radius = RegExp(r'\b(?:BorderRadius|Radius)\.circular\(');
final _flex = RegExp(
  r'\b(?:Row|Column|Wrap|Flex|OverflowBar|GridView(?:\.\w+)?|'
  r'SliverGridDelegateWith\w+)\(',
);
const _spacingArguments = {
  'spacing',
  'runSpacing',
  'mainAxisSpacing',
  'crossAxisSpacing',
  'overflowSpacing',
};
final _literal = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*$');
final _named = RegExp(r'^\s*(\w+)\s*:');

/// Every literal [code] writes where a spacing step or a radius belongs, as
/// `path:line  value`.
List<String> _literalsIn(String path, String code) {
  if (!code.contains('EdgeInsets') &&
      !code.contains('SizedBox(') &&
      !code.contains('.circular(') &&
      !code.contains('pacing:')) {
    return const [];
  }
  final hits = <(int, String)>[];

  void scan(
    RegExp opener, {
    required bool Function(List<String>) takes,
    bool Function(String? name)? argument,
  }) {
    for (final open in opener.allMatches(code)) {
      final start = open.end;
      final end = _closing(code, open.end - 1);
      if (end < 0) continue;
      final args = _split(code, start, end);
      if (!takes([
        for (final a in args) _named.firstMatch(a.$2)?.group(1) ?? '',
      ])) {
        continue;
      }
      for (final (offset, text) in args) {
        final name = _named.firstMatch(text);
        if (argument != null && !argument(name?.group(1))) continue;
        final valueAt = offset + (name?.end ?? 0);
        final value = text.substring(name?.end ?? 0);
        for (final (at, literal) in _literalsOf(value, valueAt)) {
          if (double.parse(literal) == 0) continue;
          hits.add((at, literal));
        }
      }
    }
  }

  scan(_insets, takes: (_) => true);
  scan(
    _gap,
    takes: (names) =>
        names.length == 1 &&
        (names.single == 'height' || names.single == 'width'),
  );
  scan(_radius, takes: (_) => true, argument: (name) => name == null);
  scan(
    _flex,
    takes: (_) => true,
    argument: (name) => name != null && _spacingArguments.contains(name),
  );

  hits.sort((a, b) => a.$1.compareTo(b.$1));
  return [
    for (final (at, literal) in hits)
      '$path:${_lineOf(code, at)}  $literal  |  ${_lineText(code, at)}',
  ];
}

/// The literals that are the whole of [value], or a branch of its `?:`.
Iterable<(int, String)> _literalsOf(String value, int at) sync* {
  final whole = _literal.firstMatch(value);
  if (whole != null) {
    yield (at + value.indexOf(whole.group(1)!), whole.group(1)!);
    return;
  }
  final question = value.lastIndexOf('?');
  if (question < 0) return;
  final colon = value.indexOf(':', question);
  if (colon < 0) return;
  for (final (from, to) in [(question + 1, colon), (colon + 1, value.length)]) {
    final branch = value.substring(from, to);
    final literal = _literal.firstMatch(branch);
    if (literal != null) {
      yield (at + from + branch.indexOf(literal.group(1)!), literal.group(1)!);
    }
  }
}

/// The offset of the bracket that closes the one at [open], or -1.
int _closing(String code, int open) {
  var depth = 0;
  for (var i = open; i < code.length; i++) {
    switch (code[i]) {
      case '(' || '[' || '{':
        depth++;
      case ')' || ']' || '}':
        if (--depth == 0) return i;
    }
  }
  return -1;
}

/// The top-level arguments between [start] and [end], each with its offset.
List<(int, String)> _split(String code, int start, int end) {
  final args = <(int, String)>[];
  var depth = 0;
  var from = start;
  for (var i = start; i < end; i++) {
    switch (code[i]) {
      case '(' || '[' || '{':
        depth++;
      case ')' || ']' || '}':
        depth--;
      case ',' when depth == 0:
        args.add((from, code.substring(from, i)));
        from = i + 1;
    }
  }
  final last = code.substring(from, end);
  if (last.trim().isNotEmpty) args.add((from, last));
  return args;
}

String _lineText(String code, int offset) {
  final start = code.lastIndexOf('\n', offset) + 1;
  final end = code.indexOf('\n', offset);
  return code.substring(start, end < 0 ? code.length : end).trim();
}

int _lineOf(String code, int offset) =>
    '\n'.allMatches(code.substring(0, offset)).length + 1;
