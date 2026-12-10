import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/value_field_dialog.dart';

/// The one-value dialog both torrent clients ask a speed limit with.
///
/// What is held here is what it answers, and that its field controller is owned
/// by the dialog's own `State`: a `showDialog` future completes as the route
/// pops, well before the exit transition ends, so a controller disposed by
/// whoever awaited it is gone while the field is still on screen, and one
/// nobody disposes is never released.
void main() {
  /// Opens [open] from a button and keeps the answer in [answer].
  Future<void> pumpHost(
    WidgetTester tester, {
    required Future<Object?> Function(BuildContext context) open,
    required void Function(Object? answer) onAnswer,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => onAnswer(await open(context)),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  TextEditingController fieldController(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!;

  bool isDisposed(TextEditingController controller) {
    try {
      controller.addListener(() {});
      return false;
    } on FlutterError {
      return true;
    }
  }

  group('speed limit', () {
    Future<Object?> answerFor(WidgetTester tester, String typed) async {
      Object? answer = 'unset';
      await pumpHost(
        tester,
        open: (context) => showSpeedLimitDialog(
          context,
          title: 'Download limit',
          currentLimitBytes: 2048,
        ),
        onAnswer: (value) => answer = value,
      );
      expect(fieldController(tester).text, '2');
      await tester.enterText(find.byType(TextField), typed);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      return answer;
    }

    testWidgets('starts from the limit in force, in KB/s', (tester) async {
      await pumpHost(
        tester,
        open: (context) => showSpeedLimitDialog(
          context,
          title: 'Upload limit',
          currentLimitBytes: 1500 * 1024,
        ),
        onAnswer: (_) {},
      );
      expect(fieldController(tester).text, '1500');
    });

    testWidgets('a byte-exact limit round-trips an unchanged Save', (
      tester,
    ) async {
      for (final (bytes, shown) in const [
        (512, '0.5'),
        (1536, '1.5'),
        (1, '0.0009765625'),
      ]) {
        Object? answer = 'unset';
        await pumpHost(
          tester,
          open: (context) => showSpeedLimitDialog(
            context,
            title: 'Download limit',
            currentLimitBytes: bytes,
          ),
          onAnswer: (value) => answer = value,
        );
        expect(fieldController(tester).text, shown, reason: '$bytes bytes');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(
          (answer as SpeedLimitResult).bytesPerSecond,
          bytes,
          reason: 'an unchanged Save of $bytes bytes',
        );
      }
    });

    testWidgets('a figure is KB/\u2060s, a comma is a decimal point', (
      tester,
    ) async {
      final answer = await answerFor(tester, '1,5') as SpeedLimitResult;
      expect(answer.bytesPerSecond, 1536);
    });

    testWidgets('empty and zero both clear the limit', (tester) async {
      final empty = await answerFor(tester, '') as SpeedLimitResult;
      expect(empty.bytesPerSecond, 0);
      final zero = await answerFor(tester, '0') as SpeedLimitResult;
      expect(zero.bytesPerSecond, 0);
    });

    testWidgets('something that is not a figure changes nothing', (
      tester,
    ) async {
      final answer = await answerFor(tester, 'fast') as SpeedLimitResult;
      expect(answer.bytesPerSecond, isNull);
    });
  });

  group('the controller', () {
    testWidgets('outlives the pop and is then released', (tester) async {
      await pumpHost(
        tester,
        open: (context) => showSpeedLimitDialog(
          context,
          title: 'Download limit',
          currentLimitBytes: 0,
        ),
        onAnswer: (_) {},
      );
      final controller = fieldController(tester);

      await tester.tap(find.text('Save'));
      // The route has popped and is fading out: the field is still drawn.
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(TextField), findsOneWidget);
      expect(isDisposed(controller), isFalse);
      expect(tester.takeException(), isNull);

      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(isDisposed(controller), isTrue);
    });
  });
}
