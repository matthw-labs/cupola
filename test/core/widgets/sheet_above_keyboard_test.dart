import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';

/// An iPhone 17 Pro's screen, and its keyboard with the suggestions bar.
const _screen = Size(402, 874);
const _keyboard = 328.0;

Future<void> _openTyping(WidgetTester tester) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = _screen
    ..padding = const FakeViewPadding(top: 62)
    ..viewPadding = const FakeViewPadding(top: 62, bottom: 34);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme(),
      home: Builder(
        builder: (page) => Scaffold(
          body: TextButton(
            onPressed: () => AppBottomSheet.showScrollable<void>(
              context: page,
              title: 'New SMB share',
              initialSize: 0.7,
              builder: (_, controller) => ListView(
                controller: controller,
                children: const [
                  TextField(decoration: InputDecoration(labelText: 'Path')),
                ],
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(TextField));
  tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard);
  await tester.pumpAndSettle();
}

/// Drags the sheet down by [distance] in steps and holds it still before it
/// lets go, so it is a drag and not a fling.
Future<void> _dragDown(WidgetTester tester, double distance) async {
  final finger = await tester.startGesture(
    tester.getCenter(find.text('New SMB share')) + const Offset(0, 60),
  );
  for (var moved = 0.0; moved < distance; moved += 20) {
    await finger.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 500));
  await finger.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the keyboard opens the sheet all the way, and leaves it open', (
    tester,
  ) async {
    await _openTyping(tester);
    double height() => tester
        .getSize(
          find.descendant(
            of: find.byType(AppBottomSheet),
            matching: find.byType(DecoratedBox).first,
          ),
        )
        .height;
    // 95% of what the status bar and the keyboard leave.
    expect(height(), closeTo((_screen.height - 62 - _keyboard) * 0.95, 1));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(height(), closeTo((_screen.height - 62) * 0.95, 1));
  });

  testWidgets('pulled down while typing, it stays where it was let go', (
    tester,
  ) async {
    await _openTyping(tester);
    final open = tester.getTopLeft(find.byType(AppBottomSheet)).dy;
    await _dragDown(tester, 160);
    final pulled = tester.getTopLeft(find.byType(AppBottomSheet)).dy;
    expect(pulled, greaterThan(open + 100));

    // Another line over the keyboard is not the keyboard rising again.
    tester.view.viewInsets = const FakeViewPadding(bottom: _keyboard + 40);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byType(AppBottomSheet)).dy,
      greaterThan(open + 60),
    );
  });

  testWidgets('a sheet let go near its lowest keeps its field over the '
      'keyboard', (tester) async {
    await _openTyping(tester);
    await _dragDown(tester, 260);

    expect(tester.takeException(), isNull);
    expect(find.text('New SMB share'), findsOneWidget);
    expect(
      tester.getRect(find.byType(TextField)).bottom,
      lessThanOrEqualTo(_screen.height - _keyboard),
    );
  });

  testWidgets('a sheet dragged all the way down closes, and never gets '
      'shorter than its header', (tester) async {
    await _openTyping(tester);
    await _dragDown(tester, 320);

    expect(tester.takeException(), isNull);
    expect(find.text('New SMB share'), findsNothing);
  });
}
