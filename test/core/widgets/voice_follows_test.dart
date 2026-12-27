import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/voice_follows.dart';

void main() {
  /// The nodes the reader was sent to while [body] ran.
  Future<List<int>> sentTo(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    final nodes = <int>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        if (message case {'type': 'focus', 'nodeId': final int node}) {
          nodes.add(node);
        }
        return null;
      },
    );
    await body();
    messenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      null,
    );
    return nodes;
  }

  Future<void> pump(
    WidgetTester tester, {
    required bool answered,
    bool reader = true,
  }) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(accessibleNavigation: reader),
          child: Semantics(
            container: true,
            label: 'Alien, ${answered ? 'approved' : 'waits'}',
            child: VoiceFollows(
              when: answered,
              child: const SizedBox.square(dimension: 48),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('an answer takes the reader to what it left', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, answered: false);
    final went = await sentTo(tester, () => pump(tester, answered: true));
    expect(went, [
      tester.getSemantics(find.bySemanticsLabel('Alien, approved')).id,
    ]);
    // Drawn again, it does not call it back.
    expect(await sentTo(tester, () => pump(tester, answered: true)), isEmpty);
    semantics.dispose();
  });

  testWidgets('a page that opens answered is read from its start', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    expect(await sentTo(tester, () => pump(tester, answered: true)), isEmpty);
    semantics.dispose();
  });

  testWidgets('nobody is moved without a reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, answered: false, reader: false);
    final went = await sentTo(
      tester,
      () => pump(tester, answered: true, reader: false),
    );
    expect(went, isEmpty);
    semantics.dispose();
  });
}
