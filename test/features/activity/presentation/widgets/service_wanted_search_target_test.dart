import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';
import 'package:cupola/features/activity/presentation/widgets/service_wanted_row.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

void main() {
  ServiceWantedItem wanted() => serviceWantedSections(
    [
      {
        'id': 11,
        'title': 'Dune',
        'year': 2021,
        'isAvailable': false,
        'monitored': true,
      },
    ],
    ServiceType.movies,
    cutoff: false,
    now: DateTime(2026, 10, 9, 20, 53),
  ).single.items.single;

  Future<void> pumpRow(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 390,
              child: ServiceWantedRow(
                item: wanted(),
                posterUrl: '',
                service: ServiceKey.radarr,
                instanceId: '',
                onAutoSearch: () {},
                onInteractiveSearch: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The 44pt box the search menu sits in: the one sized box of 44 by 44 that
  /// holds it.
  Finder searchBox() => find.ancestor(
    of: find.byIcon(Symbols.search_rounded),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is SizedBox && widget.width == 44 && widget.height == 44,
    ),
  );

  testWidgets('the search control is a 44pt box inside the row', (
    tester,
  ) async {
    await pumpRow(tester);

    final control = tester.getRect(searchBox());
    final row = tester.getRect(find.byType(ServiceWantedRow));
    expect(control.height, greaterThanOrEqualTo(44));
    expect(control.left, greaterThanOrEqualTo(row.left));
    expect(control.right, lessThanOrEqualTo(row.right));
    expect(control.top, greaterThanOrEqualTo(row.top));
    expect(control.bottom, lessThanOrEqualTo(row.bottom));
  });

  testWidgets(
    'a tap 2pt below the top of the search box opens the search menu',
    (tester) async {
      await pumpRow(tester);

      final control = tester.getRect(searchBox());
      await tester.tapAt(Offset(control.center.dx, control.top + 2));
      await tester.pumpAndSettle();

      expect(find.text('Automatic search'), findsOneWidget);
    },
  );

  testWidgets(
    'a tap 2pt above the bottom of the search box opens the search menu',
    (tester) async {
      await pumpRow(tester);

      final control = tester.getRect(searchBox());
      await tester.tapAt(Offset(control.center.dx, control.bottom - 2));
      await tester.pumpAndSettle();

      expect(find.text('Automatic search'), findsOneWidget);
    },
  );
}
