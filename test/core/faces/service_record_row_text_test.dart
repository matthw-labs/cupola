import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/service_record_row.dart';
import 'package:cupola/core/widgets/status_badge.dart';

import '../../test_helpers/app_fonts.dart';

/// The tests of this folder measure text in the app's own faces. They have a
/// folder to themselves because the suite runs one isolate a folder, and a face
/// once loaded stays: beside the others it changed what theirs measured.
void main() {
  setUpAll(loadAppFonts);

  Future<void> pump(
    WidgetTester tester, {
    required String trailing,
    double width = 360,
    double scale = 1,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: ServiceRecordRow(
                icon: Symbols.person_rounded,
                tone: StatusTone.neutral,
                title: 'Living room projector',
                detail: 'Last active Thursday',
                trailing: trailing,
                semanticLabel: 'Living room projector, $trailing',
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('a figure whose word would break goes under the detail', (
    tester,
  ) async {
    Rect detail() => tester.getRect(find.text('Last active Thursday'));
    Rect figure() => tester.getRect(find.text('Administrator'));

    await pump(tester, trailing: 'Administrator');
    expect(figure().left, greaterThan(detail().right));

    // `Administrat / or`, at the size a phone's settings end at.
    await pump(tester, trailing: 'Administrator', scale: 2);
    expect(figure().top, greaterThanOrEqualTo(detail().bottom));
    expect(figure().left, detail().left);
  });

  testWidgets('a long figure is capped and cannot crush the title', (
    tester,
  ) async {
    const provides =
        'client\u00A0· player\u00A0· pubsub-player\u00A0· controller\u00A0· cast';
    await pump(tester, trailing: provides, width: 390);

    final card = tester.getRect(find.byType(ServiceRecordRow));
    final figure = tester.getRect(find.text(provides));
    final content = card.width - 2 * 12 - 2;
    expect(
      figure.width,
      lessThanOrEqualTo(content * ServiceRecordRow.trailingMaxFraction + 1),
    );
    // Beside the title, not under it.
    expect(
      figure.left,
      greaterThan(tester.getRect(find.text('Living room projector')).right),
    );
    expect(tester.takeException(), isNull);
  });
}
