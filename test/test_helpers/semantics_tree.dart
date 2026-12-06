import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// One line per tappable node of the current semantics tree that a screen
/// reader would land on with no name to read out.
///
/// The rule: a node that offers a tap has a name (its label, its value or its
/// tooltip, merged children included). A screen reader that lands on a button
/// it cannot name announces "button" and nothing else, so the person has to
/// guess what the tap does. Nodes merged into a parent, hidden nodes, invisible
/// nodes and text fields are left out: their words are read through the node
/// that owns them, or they are not on the path at all.
///
/// The caller enables semantics first (`tester.ensureSemantics()`); without
/// them the tree is empty and the list is empty too.
///
/// Each line gives the node's size as `WxH` (rounded), then its hint when it
/// has one, so a person can find the control on the screen.
List<String> unnamedTappables(WidgetTester tester) {
  final lines = <String>[];
  for (final node in find.semantics.byAction(SemanticsAction.tap).evaluate()) {
    if (node.isMergedIntoParent || node.isInvisible) continue;
    final data = node.getSemanticsData();
    final flags = data.flagsCollection;
    if (flags.isHidden || flags.isTextField) continue;
    if (data.label.isNotEmpty ||
        data.value.isNotEmpty ||
        data.tooltip.isNotEmpty) {
      continue;
    }
    final size = node.rect;
    final buffer = StringBuffer('${size.width.round()}x${size.height.round()}');
    if (data.hint.isNotEmpty) buffer.write(' · hint "${data.hint}"');
    lines.add(buffer.toString());
  }
  return lines;
}
