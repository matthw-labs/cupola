import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/features/home/domain/needs_you.dart';
import 'package:cupola/features/home/presentation/widgets/needs_you_banner.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../../../test_helpers/app_fonts.dart';
import '../../../../test_helpers/episode_pack.dart';

/// Needs you led by one blocked pack is a line on a phone, whatever the pack
/// holds. A complete series named run by run took ten, half an iPhone.
void main() {
  setUpAll(loadAppFonts);

  /// The lines the sentence takes at 390pt, with [others] faults behind the
  /// pack (the `+2` narrows the sentence).
  Future<int> linesOf(
    WidgetTester tester,
    String series,
    Map<int, Iterable<int>> seasons, {
    int others = 0,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DashboardDecision fault(DecisionKind kind, String title) =>
        DashboardDecision(
          kind: kind,
          id: title,
          service: ServiceKey.sonarr,
          title: title,
          detail: '',
          occurredAt: null,
        );
    final needs = needsYouOf(
      silent: const [],
      decisions: [
        fault(
          DecisionKind.importBlocked,
          arrEpisodePackSubject(episodePackRecords(series, seasons))!,
        ),
        for (var i = 0; i < others; i++)
          fault(DecisionKind.failingIndexer, 'indexer $i'),
      ],
      now: DateTime(2026, 9, 29, 20, 53),
    )!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: NeedsYouLine(needs: needs, onTap: () {}),
          ),
        ),
      ),
    );
    final sentence = find.text(needs.line);
    final style = tester.widget<Text>(sentence).style!;
    final painter = TextPainter(
      text: TextSpan(text: needs.line, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: tester.getSize(sentence).width);
    addTearDown(painter.dispose);
    return painter.computeLineMetrics().length;
  }

  testWidgets('a complete series', (tester) async {
    expect(
      await linesOf(tester, "Grey's Anatomy", nineteenSeasons),
      lessThanOrEqualTo(3),
    );
  });

  testWidgets('with two more things waiting beside it', (tester) async {
    expect(
      await linesOf(tester, "Grey's Anatomy", nineteenSeasons, others: 2),
      lessThanOrEqualTo(3),
    );
  });

  testWidgets('with a gap between the seasons, and two more things', (
    tester,
  ) async {
    expect(
      await linesOf(
        tester,
        "Grey's Anatomy",
        {...nineteenSeasons}..remove(4),
        others: 2,
      ),
      lessThanOrEqualTo(3),
    );
  });

  testWidgets('with a gap between the seasons, and the specials', (
    tester,
  ) async {
    expect(
      await linesOf(
        tester,
        "Grey's Anatomy",
        {0: firstEpisodes(6), ...nineteenSeasons}..remove(4),
      ),
      lessThanOrEqualTo(3),
    );
  });

  testWidgets('at the longest a pack is still named run by run', (
    tester,
  ) async {
    expect(
      await linesOf(tester, "Grey's Anatomy", {
        11: const [10, 11, 12, 14, 15, 16],
        12: const [10, 11, 12],
      }),
      lessThanOrEqualTo(3),
    );
  });
}
