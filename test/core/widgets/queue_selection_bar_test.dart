import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/queue_selection_bar.dart';

/// Three actions: the count the two usenet clients' bars carry.
List<QueueSelectionAction> _actions({VoidCallback? onRemove}) => [
  QueueSelectionAction(
    buttonKey: const ValueKey('resume'),
    icon: Symbols.play_arrow_rounded,
    label: 'Resume',
    onPressed: () {},
  ),
  QueueSelectionAction(
    buttonKey: const ValueKey('stop'),
    icon: Symbols.pause_rounded,
    label: 'Stop',
    onPressed: () {},
  ),
  QueueSelectionAction(
    buttonKey: const ValueKey('remove'),
    icon: Symbols.delete_rounded,
    label: 'Remove jobs',
    semanticLabel: 'Remove selected jobs',
    filled: true,
    onPressed: onRemove ?? () {},
  ),
];

Widget _host({
  int count = 2,
  List<QueueSelectionAction>? actions,
  VoidCallback? onCancel,
  double textScale = 1,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(
      body: Align(
        alignment: Alignment.bottomCenter,
        child: QueueSelectionBar(
          count: count,
          cancelKey: const ValueKey('cancel'),
          onCancel: onCancel ?? () {},
          actions: actions ?? _actions(),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('nothing selected draws nothing', (tester) async {
    await tester.pumpWidget(_host(count: 0));

    expect(find.byType(Material), findsWidgets);
    expect(find.textContaining('selected'), findsNothing);
    expect(find.text('Cancel'), findsNothing);
  });

  testWidgets('the bar says the count, names every action and takes Cancel', (
    tester,
  ) async {
    var cancelled = false;
    await tester.pumpWidget(_host(onCancel: () => cancelled = true));

    expect(find.text('2 selected'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Remove jobs'), findsOneWidget);
    // The remove action speaks its whole sentence, not its short label.
    expect(
      tester.getSemantics(find.byKey(const ValueKey('remove'))),
      isSemantics(label: 'Remove selected jobs', isButton: true),
    );

    await tester.tap(find.text('Cancel'));
    expect(cancelled, isTrue);
  });

  testWidgets('three actions share a row while the words fit', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();

    final xs = {
      for (final key in ['resume', 'stop', 'remove'])
        tester.getTopLeft(find.byKey(ValueKey(key))).dx.round(),
    };
    expect(xs, hasLength(3));
  });

  testWidgets('the cells reflow to one column when the reading size grows', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_host(textScale: 2.5));
    await tester.pumpAndSettle();

    final ys = {
      for (final key in ['resume', 'stop', 'remove'])
        tester.getTopLeft(find.byKey(ValueKey(key))).dx.round(),
    };
    // One column: every cell starts at the same x and takes the bar's width.
    expect(ys, hasLength(1));
  });

  testWidgets('every action stays a 44pt target at 300% text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_host(textScale: 3));
    await tester.pumpAndSettle();

    for (final key in ['resume', 'stop', 'remove']) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))).height,
        greaterThanOrEqualTo(44),
      );
    }
    expect(find.text('Remove jobs'), findsOneWidget);
  });
}
