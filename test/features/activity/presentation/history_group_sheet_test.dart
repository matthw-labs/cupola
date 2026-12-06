// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/activity/domain/service_history.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/widgets/detail_sheets.dart';

void main() {
  final nowIso = DateTime.now().toUtc().toIso8601String();

  Map<String, dynamic> record(String sourceTitle, {int? sizeBytes}) => {
    'movieId': 1,
    'eventType': 'downloadFolderImported',
    'downloadId': 'dl-1',
    'date': nowIso,
    'sourceTitle': sourceTitle,
    'movie': {'title': 'Night Movie', 'year': 2026},
    if (sizeBytes != null) 'data': {'size': sizeBytes},
  };

  final item = foldServiceHistory([
    record('Night.Movie.A.1080p', sizeBytes: 1500000000),
    record('Night.Movie.B.1080p', sizeBytes: 1000000000),
    record('Night.Movie.C.1080p'),
  ], ServiceType.movies).single;

  Future<void> pumpGroup(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => DetailSheets.showHistoryGroup(context, item),
                child: const Text('open group'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open group'));
    await tester.pumpAndSettle();
  }

  testWidgets('a record row of the group is one button with a tap action', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpGroup(tester);

    final node = tester.getSemantics(
      find.bySemanticsLabel('Night.Movie.A.1080p'),
    );
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.value, '1.4\u00A0GB');
    handle.dispose();
  });

  testWidgets('tapping a record row opens that record\'s own sheet', (
    tester,
  ) async {
    await pumpGroup(tester);
    expect(find.text('Event'), findsNothing);

    await tester.tap(find.text('Night.Movie.B.1080p'));
    await tester.pumpAndSettle();

    expect(find.text('Event'), findsOneWidget);
  });
}
