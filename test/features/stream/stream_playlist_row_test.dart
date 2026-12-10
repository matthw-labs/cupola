/// An empty playlist's zero run time is not a duration: the row leaves it
/// out rather than printing "0s" about nothing.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_playlist_row.dart';

void main() {
  testWidgets('a playlist reporting a zero duration says no duration', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StreamPlaylistRow(
            title: 'Empty shelf',
            itemCount: 0,
            durationMs: 0,
            mediaLabel: 'video',
          ),
        ),
      ),
    );

    expect(find.text('Empty shelf'), findsOneWidget);
    expect(find.textContaining('0s'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a playlist with a run time still says it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const Scaffold(
          body: StreamPlaylistRow(
            title: 'Evening',
            itemCount: 3,
            durationMs: 3661000,
            mediaLabel: 'video',
          ),
        ),
      ),
    );

    expect(find.textContaining('1\u00A0h'), findsOneWidget);
  });
}
