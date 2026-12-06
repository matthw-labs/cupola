// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_section.dart';

void main() {
  Future<void> pumpSegments(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: ListView(
            children: const [
              ActivitySlabSegment(
                first: true,
                last: false,
                child: Text('first row'),
              ),
              ActivitySlabSegment(
                first: false,
                last: false,
                child: Text('middle row'),
              ),
              ActivitySlabSegment(
                first: false,
                last: true,
                child: Text('last row'),
              ),
              ActivitySlabSegment(
                first: true,
                last: true,
                child: Text('only row'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('first, middle, last and only segments paint at 390pt', (
    tester,
  ) async {
    await pumpSegments(tester);

    expect(tester.takeException(), isNull);
    for (final label in ['first row', 'middle row', 'last row', 'only row']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('the section heading draws its title and its count', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const Scaffold(
          body: ActivitySectionHeading(title: 'Today', meta: '3'),
        ),
      ),
    );

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
  });
}
