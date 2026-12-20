import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/media_search_popup_menu.dart';
import '../../test_helpers/tooltip_finders.dart';

void main() {
  Future<void> pumpMenu(WidgetTester tester, MediaSearchPopupMenu menu) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Center(child: menu)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('with neither mechanism it draws nothing to tap', (tester) async {
    await pumpMenu(tester, const MediaSearchPopupMenu());

    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(find.byType(IconButton), findsNothing);
    expect(find.byIcon(Symbols.search_rounded), findsNothing);
  });

  testWidgets('with one mechanism the tap runs it', (tester) async {
    var ran = 0;
    await pumpMenu(tester, MediaSearchPopupMenu(onAutoSearch: () => ran++));

    await tester.tap(find.byUiTooltip('Automatic search'));
    await tester.pumpAndSettle();
    expect(ran, 1);
  });

  testWidgets('with both mechanisms it opens the menu of two', (tester) async {
    await pumpMenu(
      tester,
      MediaSearchPopupMenu(onAutoSearch: () {}, onInteractiveSearch: () {}),
    );

    await tester.tap(find.byUiTooltip('Search options'));
    await tester.pumpAndSettle();
    expect(find.text('Automatic search'), findsOneWidget);
    expect(find.text('Choose a release'), findsOneWidget);
  });
}
