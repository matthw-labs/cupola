import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/service_kpi_peek.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../../test_helpers/android_text_scaler.dart';
import '../../test_helpers/app_fonts.dart';
import '../../test_helpers/reel_finders.dart';

/// The cards of figures at Android's reading sizes, in the app's own faces: the
/// test's square one is lower, and at the second step it still fitted. Nothing
/// cuts them: past their room the label ends on the card's edge.
void main() {
  // What an Android phone does and `TextScaler.linear` never does: grow the
  // label more than the figure over it. The card was measured as one block and
  // stayed as it came, with its label out of it, on every service's page.
  setUpAll(loadAppFonts);

  for (final step in [1.15, 1.3, 1.5, 1.8, 2.0]) {
    testWidgets('the cards hold their labels on Android at $step', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: AndroidTextScaler(step)),
            // The app's own line height rule (`main.dart`).
            child: DefaultTextHeightBehavior(
              textHeightBehavior: const TextHeightBehavior(
                applyHeightToFirstAscent: false,
                applyHeightToLastDescent: false,
              ),
              child: child!,
            ),
          ),
          home: const Scaffold(
            body: ServiceKpiPeek(
              service: ServiceKey.radarr,
              kpis: AsyncData([
                ServiceKpi(
                  label: 'Monitored',
                  value: '31',
                  icon: Symbols.bookmark_rounded,
                ),
                ServiceKpi(
                  label: 'Missing',
                  value: '29',
                  icon: Symbols.search_rounded,
                ),
              ]),
            ),
          ),
        ),
      );
      await tester.pump();
      // An overflow is an exception the test would end on.
      expect(findLine('Monitored'), findsOneWidget);
    });
  }
}
