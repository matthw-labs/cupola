// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/presentation/stream_overview_screen.dart';

import '../../design_catalog/emby_world.dart';
import '../../test_helpers/profiles/profiles.dart';

/// A section's title as drawn, whatever case the widget set it in.
Finder _titled(String title) => find.byWidgetPredicate(
  (widget) =>
      widget is Text &&
      (widget.data ?? '').toLowerCase() == title.toLowerCase(),
);

void main() {
  testWidgets('a media server Overview at 1280 lays out two columns: Now '
      'playing left of Libraries', (tester) async {
    await tester.runAsync(
      () => startEmbyWorld(Profiles.p1.withConnection(WorldConnections.emby)),
    );
    await tester.binding.setSurfaceSize(const Size(1280, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        themeAnimationDuration: Duration.zero,
        home: const EmbyWorldScope(
          child: StreamOverviewScreen(service: ServiceKey.emby, topPadding: 0),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // The section headers, not the readout's word for the same room.
    Finder header(String title) => find.descendant(
      of: find.byType(SectionHeader),
      matching: _titled(title),
    );
    final nowPlaying = tester.getRect(header('Now playing'));
    final libraries = tester.getRect(header('Libraries'));
    expect(nowPlaying.left, lessThan(libraries.left));
    expect(libraries.left, greaterThan(640));
  });
}
