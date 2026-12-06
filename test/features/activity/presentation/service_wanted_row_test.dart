// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/media_search_popup_menu.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';
import 'package:cupola/features/activity/presentation/widgets/service_wanted_row.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/semantics_tree.dart';

void main() {
  final now = DateTime.now();

  ServiceWantedItem movie() => serviceWantedSections(
    [
      {
        'id': 7,
        'title': 'Waiting Movie',
        'year': 2024,
        'isAvailable': true,
        'digitalRelease': '2020-10-06T00:00:00Z',
        'monitored': true,
      },
    ],
    ServiceType.movies,
    cutoff: false,
    now: now,
  ).single.items.single;

  Future<void> pumpRow(
    WidgetTester tester, {
    VoidCallback? onAutoSearch,
    VoidCallback? onInteractiveSearch,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: ServiceWantedRow(
            item: movie(),
            posterUrl: '',
            service: ServiceKey.radarr,
            instanceId: '',
            onAutoSearch: onAutoSearch,
            onInteractiveSearch: onInteractiveSearch,
          ),
        ),
      ),
    );
  }

  testWidgets('draws the title and the date line', (tester) async {
    await pumpRow(tester);

    expect(find.text('Waiting Movie (2024)'), findsOneWidget);
    expect(find.textContaining('On digital'), findsOneWidget);
  });

  testWidgets('the search menu is there only when both searches are wired', (
    tester,
  ) async {
    await pumpRow(tester);
    expect(find.byType(MediaSearchPopupMenu), findsNothing);

    await pumpRow(tester, onAutoSearch: () {}, onInteractiveSearch: () {});
    expect(find.byType(MediaSearchPopupMenu), findsOneWidget);
  });

  testWidgets('the row is one named node with no unnamed controls', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpRow(tester, onAutoSearch: () {}, onInteractiveSearch: () {});

    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('Waiting Movie')),
    );
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(unnamedTappables(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('the two searches are among the row\'s custom actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpRow(tester, onAutoSearch: () {}, onInteractiveSearch: () {});

    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('Waiting Movie')),
    );
    final labels = [
      for (final id
          in node.getSemanticsData().customSemanticsActionIds ?? <int>[])
        CustomSemanticsAction.getAction(id)?.label,
    ];
    expect(
      labels,
      containsAll(['Search automatically', 'Search interactively']),
    );
    // The row's tap opens the title, so no action repeats it.
    expect(labels, hasLength(2));
    handle.dispose();
  });
}
