/// The shared History list: an undated record never borrows a day, and a
/// capped first page reads as a floor at its foot.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_history_list.dart';

StreamHistoryItem _item(String title, DateTime? at) => StreamHistoryItem(
  title: title,
  detail: '',
  at: at,
  icon: Symbols.play_circle_rounded,
  tone: StatusTone.neutral,
);

Future<void> _pump(
  WidgetTester tester,
  List<StreamHistoryItem> items, {
  int? totalCount,
}) async {
  tester.view.physicalSize = const Size(500, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme(),
      themeAnimationDuration: Duration.zero,
      home: Scaffold(
        body: StreamHistoryList(items: items, totalCount: totalCount),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an undated record first takes its own heading, not today', (
    tester,
  ) async {
    await _pump(tester, [
      _item('Undated play', null),
      _item('Dated play', DateTime.now()),
    ]);

    expect(find.text('Undated play'), findsOneWidget);
    expect(find.text('Date unavailable'), findsOneWidget);
    // The heading above the undated row is its own: the undated row is the
    // first record, so today (for the dated one) cannot be claiming it.
    final undatedTop = tester.getTopLeft(find.text('Undated play')).dy;
    final headingTop = tester.getTopLeft(find.text('Date unavailable')).dy;
    final todayTop = tester.getTopLeft(find.text('Today')).dy;
    expect(headingTop, lessThan(undatedTop));
    expect(undatedTop, lessThan(todayTop));
  });

  testWidgets('every record undated still gets the one heading', (
    tester,
  ) async {
    await _pump(tester, [_item('One', null), _item('Two', null)]);

    expect(find.text('Date unavailable'), findsOneWidget);
    expect(find.text('Today'), findsNothing);
  });

  testWidgets('a capped page reads a floor at the foot', (tester) async {
    await _pump(tester, [_item('One', DateTime.now())], totalCount: 200);

    expect(find.text('1+ recorded'), findsOneWidget);
  });

  testWidgets('a history the server counted whole draws no floor', (
    tester,
  ) async {
    await _pump(tester, [_item('One', DateTime.now())], totalCount: 1);

    expect(find.textContaining('recorded'), findsNothing);
  });
}
