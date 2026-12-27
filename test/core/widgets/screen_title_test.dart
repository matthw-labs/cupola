import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/screen_title.dart';

import '../../test_helpers/android_text_scaler.dart';

void main() {
  /// The title beside a control that leaves it [room].
  Future<void> pump(
    WidgetTester tester, {
    required double room,
    required TextScaler scaler,
  }) => tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: MediaQuery(
          data: MediaQueryData(textScaler: scaler),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: room, child: const ScreenTitle('Discover')),
          ),
        ),
      ),
    ),
  );

  double height(WidgetTester tester) =>
      tester.getSize(find.text('Discover')).height;

  testWidgets('grows with the reading size as far as its word stays whole', (
    tester,
  ) async {
    final word = TextScaleMetrics.widestWord('Discover', AppType.screen);
    await pump(tester, room: 400, scaler: TextScaler.noScaling);
    final line = height(tester);

    // On a 360pt Android phone the region chip leaves it a little more than
    // the word is wide as it comes, and a grown one read `Discove / r`.
    await pump(tester, room: word + 8, scaler: AndroidTextScaler(2.0));
    expect(height(tester), lessThan(line * 1.5));

    await pump(tester, room: 400, scaler: AndroidTextScaler(2.0));
    expect(height(tester), greaterThan(line * 1.1));
  });
}
