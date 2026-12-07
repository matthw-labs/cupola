// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/pressable_scale.dart';

void main() {
  testWidgets('a hint survives a control that cannot act', (tester) async {
    // The defect this guards: `hint: enabled ? semanticHint : null` dropped the
    // hint in the one state where a hint is load-bearing: a control the user
    // can see and cannot use. A screen reader landed on a named button with no
    // explanation of why it would not respond, while a sighted user read the
    // dimming for free. "requires qBittorrent" is exactly that sentence, and
    // the dimmed-but-tappable cell cannot exist without it.
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PressableScale(
            semanticLabel: 'Open in qBittorrent',
            semanticHint: 'requires qBittorrent',
            child: SizedBox(width: 48, height: 48),
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(PressableScale)),
      isSemantics(label: 'Open in qBittorrent', hint: 'requires qBittorrent'),
    );
    handle.dispose();
  });

  testWidgets('a hint alone is enough to publish a node', (tester) async {
    // The cell is named by its own child text and carries only a hint, so
    // bailing out on a missing label would drop it entirely.
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PressableScale(
            semanticHint: 'requires qBittorrent',
            child: SizedBox(width: 48, height: 48),
          ),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(PressableScale)),
      isSemantics(hint: 'requires qBittorrent'),
    );
    handle.dispose();
  });

  testWidgets("a child's words and the tap are one node", (tester) async {
    // The defect this guards: the GestureDetector published the tap a second
    // time, so Flutter made a nameless node under the button and the child's
    // words landed there, away from the node that acts.
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PressableScale(onTap: () {}, child: const Text('Open')),
        ),
      ),
    );

    expect(
      tester.getSemantics(find.bySemanticsLabel('Open')),
      isSemantics(isButton: true, hasTapAction: true),
    );
    expect(find.semantics.byAction(SemanticsAction.tap), findsOneWidget);
    handle.dispose();
  });
}
