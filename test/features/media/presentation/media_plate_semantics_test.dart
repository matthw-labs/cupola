import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/media/presentation/media_parts.dart';

void main() {
  testWidgets('MediaPlate speaks its label on the node that acts', (
    tester,
  ) async {
    // The defect this guards: the label sat on a node with no tap, and the
    // tap sat on a node with no label, so a screen reader found a named
    // button that did nothing or a tappable node with no name.
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Scaffold(
          body: MediaPlate(
            label: 'Back',
            icon: Symbols.chevron_left_rounded,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.bySemanticsLabel('Back')),
      isSemantics(label: 'Back', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });
}
