// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/app_breakpoints.dart';
import 'package:cupola/core/widgets/balanced_columns.dart';
import 'package:cupola/core/widgets/service_overview.dart';

/// An Overview's body placed by its width: one column in the reading well
/// below the columns breakpoint, the Home's two columns from it.
void main() {
  Widget box(String name, double height) =>
      SizedBox(key: ValueKey(name), height: height);

  Rect rectOf(WidgetTester tester, String name) =>
      tester.getRect(find.byKey(ValueKey(name)));

  Future<void> pump(
    WidgetTester tester, {
    required double width,
    List<Widget> head = const [],
    required List<Widget> sections,
    List<Widget> tail = const [],
    bool columns = true,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: ServiceOverviewLayout(
              head: head,
              sections: sections,
              tail: tail,
              columns: columns,
            ),
          ),
        ),
      ),
    );
  }

  // Needs you (main, 100 tall) beside Coming up (side, 80), a warning across
  // the top, a shelf across below them, and the queue at the foot.
  List<Widget> sections() => [
    ServiceOverviewPlaced.across(child: box('warning', 30)),
    box('needs', 100),
    ServiceOverviewPlaced.side(child: box('coming', 80)),
    ServiceOverviewPlaced.across(child: box('shelf', 60)),
  ];

  testWidgets('at 1280 the main column sits left of the side one', (
    tester,
  ) async {
    await pump(
      tester,
      width: 1280,
      head: [box('identity', 40)],
      sections: sections(),
      tail: [box('queue', 20)],
    );

    final needs = rectOf(tester, 'needs');
    final coming = rectOf(tester, 'coming');
    expect(needs.left, lessThan(coming.left));
    expect(needs.left, 0);
    // The side column starts where the main one ends, at the 7 to 5 split:
    // 1280 * 7 / 12, floored.
    expect(coming.left, 746);
  });

  testWidgets('at 1280 an across section spans the page below the columns', (
    tester,
  ) async {
    await pump(tester, width: 1280, sections: sections());

    final warning = rectOf(tester, 'warning');
    final needs = rectOf(tester, 'needs');
    final coming = rectOf(tester, 'coming');
    final shelf = rectOf(tester, 'shelf');

    // A leading across section sits above the columns, across the page.
    expect(warning.width, 1280);
    expect(warning.bottom, lessThanOrEqualTo(needs.top));
    expect(warning.bottom, lessThanOrEqualTo(coming.top));

    // A trailing one spans both columns and sits below them.
    expect(shelf.width, 1280);
    expect(shelf.top, greaterThanOrEqualTo(needs.bottom));
    expect(shelf.top, greaterThanOrEqualTo(coming.bottom));
  });

  testWidgets('at 900 every section is one column in the list order', (
    tester,
  ) async {
    await pump(tester, width: 900, sections: sections());

    final inset = AppBreakpoints.wellInset(900);
    expect(inset, 90);

    final ordered = [
      'warning',
      'needs',
      'coming',
      'shelf',
    ].map((name) => rectOf(tester, name));
    var previousBottom = 0.0;
    for (final rect in ordered) {
      expect(rect.left, inset);
      expect(rect.top, greaterThanOrEqualTo(previousBottom));
      previousBottom = rect.bottom;
    }
    expect(find.byType(BalancedColumns), findsNothing);
  });

  testWidgets('at 390 the single column takes the whole width', (tester) async {
    await pump(tester, width: 390, sections: sections());

    expect(AppBreakpoints.wellInset(390), 0);
    expect(rectOf(tester, 'needs').left, 0);
    expect(rectOf(tester, 'needs').width, 390);
    expect(find.byType(BalancedColumns), findsNothing);
  });

  testWidgets('a page down to one line stays one column at 1280', (
    tester,
  ) async {
    await pump(
      tester,
      width: 1280,
      head: [box('identity', 40)],
      sections: const [],
      tail: [box('queue', 20)],
      columns: false,
    );

    final inset = AppBreakpoints.wellInset(1280);
    expect(inset, greaterThan(0));
    expect(rectOf(tester, 'queue').left, inset);
    expect(find.byType(BalancedColumns), findsNothing);
  });
}
