import 'package:flutter_test/flutter_test.dart';

import '../../test_helpers/code_scan.dart';

/// Display roles stop at `TextScaleMetrics.displayMaxScaleFactor` (1.35×).
///
/// A title is the one text that grows with the reading size and runs out of
/// room first: a long screen title at 3× takes the whole width and then the
/// screen. So every `Text` whose style is a display role (`AppType.screen`,
/// `.media`, `.room`, `.feature`, `.figureHero`, or a `textTheme` display or
/// headline level) passes `textScaler: TextScaleMetrics.displayScalerOf(...)`.
/// Body and every smaller role follow the full reading scale and are left
/// alone.
///
/// A source scan, the way `type_style_guard_test.dart` reads `lib/`: it finds
/// each `Text(`, `SelectableText(` and `Text.rich(` through `code_scan.dart`,
/// reads its named `style:` and `textScaler:`, and fails on a display role
/// without the display helper. It names `path:line` for each offender.
///
/// The limit is the scan's own: a style held in a local variable names no
/// role at the call, so it is not seen. The sites that do this today (a
/// heading handed in as a `TextStyle`, a ring's shared style) pass the helper
/// by hand, and a new one should name its role at the call or carry the helper
/// itself.
void main() {
  final files = libCode();
  final text = RegExp(r'(?<![\w.])(?:Text|SelectableText)(?:\.rich)?\(');
  final displayRole = RegExp(
    r'\bAppType\.(?:screen|media|room|feature|figureHero)\b'
    r'|\btextTheme\.(?:display|headline)(?:Large|Medium|Small)\b',
  );

  List<String> offendersIn(String path, String code) => [
    for (final call in callsOf(path, code, text))
      if (_isDisplay(call.named['style'], displayRole) &&
          !_scaledByDisplay(call.named['textScaler']))
        '${call.where}  Text(style: ${call.named['style']})',
  ];

  test('lib/ holds display-role text to scan, so the scan is not empty', () {
    // Each display title in lib/ is a call the guard reads. Fewer than this
    // would mean the scan lost them, and it would pass for the wrong reason.
    final displayCalls = [
      for (final file in files)
        for (final call in callsOf(file.path, file.code, text))
          if (_isDisplay(call.named['style'], displayRole)) call,
    ];
    expect(displayCalls.length, greaterThan(25));
  });

  test('no display-role Text in lib/ leaves out the display ceiling', () {
    final offenders = [
      for (final file in files) ...offendersIn(file.path, file.code),
    ];
    expect(
      offenders,
      isEmpty,
      reason:
          'A display role grows past 1.35× unless its Text passes '
          '`textScaler: TextScaleMetrics.displayScalerOf(context)`.',
    );
  });

  test('a planted display title without the helper is named', () {
    const source = '''
Widget build(BuildContext context) {
  return Text(
    'Movies',
    style: AppType.screen.copyWith(color: ink),
  );
}
''';
    final offenders = offendersIn('lib/planted.dart', codeOf(source));
    expect(offenders, hasLength(1));
    expect(offenders.single, startsWith('lib/planted.dart:2'));
  });

  test(
    'a planted title that passes the helper, or a body line, is left alone',
    () {
      const source = '''
Widget build(BuildContext context) {
  return Column(children: [
    Text(
      'Movies',
      style: AppType.screen,
      textScaler: TextScaleMetrics.displayScalerOf(context),
    ),
    Text('Body', style: theme.textTheme.bodyLarge),
    Text.rich(TextSpan(text: 'x'), style: AppType.room),
  ]);
}
''';
      final offenders = offendersIn('lib/planted.dart', codeOf(source));
      // Only the rich title without the helper is an offender.
      expect(offenders, hasLength(1));
      expect(offenders.single, startsWith('lib/planted.dart:9'));
    },
  );
}

bool _isDisplay(String? style, RegExp displayRole) =>
    style != null && displayRole.hasMatch(style);

bool _scaledByDisplay(String? textScaler) =>
    textScaler != null && textScaler.contains('displayScalerOf(');
