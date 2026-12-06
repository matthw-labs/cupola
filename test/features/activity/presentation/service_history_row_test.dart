// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/activity/domain/service_history.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/presentation/widgets/service_history_row.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../test_helpers/semantics_tree.dart';

void main() {
  final now = DateTime.now();
  final nowIso = now.toUtc().toIso8601String();

  Map<String, dynamic> imported({
    String downloadId = 'dl-1',
    String sourceTitle = 'Movie.2026.1080p.WEB',
    String date = '',
  }) => {
    'movieId': 1,
    'eventType': 'downloadFolderImported',
    'downloadId': downloadId,
    'date': date.isEmpty ? nowIso : date,
    'sourceTitle': sourceTitle,
    'movie': {'title': 'Night Movie', 'year': 2026},
    'data': {'size': 1500000000},
  };

  Future<void> pumpRow(WidgetTester tester, ServiceHistoryItem item) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: ServiceHistoryRow(
            item: item,
            posterUrl: '',
            service: ServiceKey.radarr,
            instanceId: '',
          ),
        ),
      ),
    );
  }

  ServiceHistoryItem only(Map<String, dynamic> record) =>
      foldServiceHistory([record], ServiceType.movies).single;

  testWidgets(
    'one import draws its title, release, event in success and meta',
    (tester) async {
      await pumpRow(tester, only(imported()));

      expect(find.textContaining('Night Movie'), findsOneWidget);
      expect(find.text('Movie.2026.1080p.WEB'), findsOneWidget);
      expect(find.textContaining('Imported'), findsOneWidget);
      expect(find.textContaining('GB'), findsOneWidget);

      final scheme = AppTheme.darkTheme().colorScheme;
      final room = CupolaRoom.of(
        tester.element(find.byType(ServiceHistoryRow)),
      );
      expect(
        tester.widget<Text>(find.textContaining('Imported')).style!.color,
        statusToneColor(scheme, StatusTone.success, surface: room.slab),
      );
    },
  );

  testWidgets('a grabbed record says its event in the secondary ink', (
    tester,
  ) async {
    await pumpRow(
      tester,
      only({
        'movieId': 1,
        'eventType': 'grabbed',
        'date': nowIso,
        'sourceTitle': 'Grabbed.Release',
        'movie': {'title': 'Night Movie'},
      }),
    );

    final room = CupolaRoom.of(tester.element(find.byType(ServiceHistoryRow)));
    expect(
      tester.widget<Text>(find.textContaining('Grabbed ')).style!.color,
      room.inkSecondary,
    );
  });

  testWidgets('a failed download shows its reason', (tester) async {
    await pumpRow(
      tester,
      only({
        'movieId': 1,
        'eventType': 'downloadFailed',
        'date': nowIso,
        'sourceTitle': 'Failed.Release',
        'movie': {'title': 'Night Movie'},
        'data': {'message': 'Not enough disk space'},
      }),
    );

    expect(find.textContaining('Not enough disk space'), findsOneWidget);
  });

  testWidgets('the row is one spoken node with a tap and no unnamed controls', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpRow(tester, only(imported()));

    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('Night Movie')),
    );
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(unnamedTappables(tester), isEmpty);
    handle.dispose();
  });

  testWidgets('tapping a folded row opens a sheet listing every file', (
    tester,
  ) async {
    final records = [
      imported(sourceTitle: 'File.A.mkv'),
      imported(sourceTitle: 'File.B.mkv'),
    ];
    await pumpRow(
      tester,
      foldServiceHistory(records, ServiceType.movies).single,
    );

    await tester.tap(find.textContaining('Night Movie'));
    await tester.pumpAndSettle();

    expect(find.textContaining('File.A.mkv'), findsOneWidget);
    expect(find.textContaining('File.B.mkv'), findsOneWidget);
  });

  testWidgets('tapping a single record opens its own sheet', (tester) async {
    await pumpRow(tester, only(imported()));

    await tester.tap(find.textContaining('Night Movie'));
    await tester.pumpAndSettle();

    expect(find.text('Event type'), findsOneWidget);
  });

  testWidgets('a movie with two files says so in its meta line', (
    tester,
  ) async {
    final records = [
      imported(sourceTitle: 'File.A.mkv'),
      imported(sourceTitle: 'File.B.mkv'),
    ];
    await pumpRow(
      tester,
      foldServiceHistory(records, ServiceType.movies).single,
    );

    expect(find.textContaining('2 files'), findsOneWidget);
  });
}
