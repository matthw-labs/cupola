import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/activity/presentation/widgets/fault_card.dart';

/// Why? is a button a screen reader can activate: its semantics node carries
/// the tap, since `excludeSemantics` drops the InkWell's own. A pointer tap
/// alone would pass with the tap missing from the semantics.
void main() {
  testWidgets('activating Why? by semantics opens the words', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: const Scaffold(
          body: FaultCard(
            headline: 'A fault',
            why: 'because the service said so',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('because the service said so'), findsNothing);

    final handle = tester.ensureSemantics();
    tester.semantics.tap(find.semantics.byLabel('Why?'));
    await tester.pump();

    expect(find.text('because the service said so'), findsOneWidget);
    handle.dispose();
  });
}
