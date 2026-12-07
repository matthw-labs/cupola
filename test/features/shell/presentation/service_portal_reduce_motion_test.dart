// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/shell/presentation/service_portal.dart';

/// Owns a controller the way the shell does: created in `initState`, and its
/// [ServicePortalController.reduceMotion] read from `MediaQuery` in
/// `didChangeDependencies`.
class _Host extends StatefulWidget {
  const _Host({required this.onReady});

  final ValueChanged<ServicePortalController> onReady;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with TickerProviderStateMixin {
  late final ServicePortalController controller;

  @override
  void initState() {
    super.initState();
    controller = ServicePortalController(vsync: this);
    widget.onReady(controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    controller.reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

Future<ServicePortalController> _pump(
  WidgetTester tester, {
  required bool disableAnimations,
}) async {
  late ServicePortalController controller;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: _Host(onReady: (value) => controller = value),
      ),
    ),
  );
  return controller;
}

void main() {
  group('ServicePortalController under Reduce Motion', () {
    testWidgets('the Portal opens in a single pump, with nothing scheduled', (
      tester,
    ) async {
      final controller = await _pump(tester, disableAnimations: true);

      controller.openFromUi();
      await tester.pump();

      expect(controller.portal.value, 1);
      expect(controller.covering.value, isTrue);
      expect(controller.isIdle, isFalse);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the bar springs back to rest in a single pump', (
      tester,
    ) async {
      final controller = await _pump(tester, disableAnimations: true);

      controller.onBarDragStart(0);
      controller.onBarDragDelta(-30);
      expect(controller.verticalLift.value, greaterThan(0));

      controller.onBarDragEnd(0);
      await tester.pump();
      expect(controller.verticalLift.value, 0);
      expect(controller.portal.value, 0);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the Portal closes in a single pump', (tester) async {
      final controller = await _pump(tester, disableAnimations: true);
      controller.openFromUi();
      await tester.pump();

      controller.closeFromUi();
      await tester.pump();

      expect(controller.portal.value, 0);
      expect(controller.covering.value, isFalse);
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('ServicePortalController without Reduce Motion', () {
    testWidgets('the Portal opens over its frames, not at once', (
      tester,
    ) async {
      final controller = await _pump(tester, disableAnimations: false);

      controller.openFromUi();
      // The first frame starts the ticker; the spring moves on the next.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(controller.portal.value, greaterThan(0));
      expect(controller.portal.value, lessThan(1));

      await tester.pumpAndSettle();
      expect(controller.portal.value, 1);
    });

    testWidgets('the bar springs back over its frames', (tester) async {
      final controller = await _pump(tester, disableAnimations: false);

      controller.onBarDragStart(0);
      controller.onBarDragDelta(-30);
      controller.onBarDragEnd(0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(controller.verticalLift.value, isNot(0));

      await tester.pumpAndSettle();
      expect(controller.verticalLift.value, 0);
    });
  });
}
