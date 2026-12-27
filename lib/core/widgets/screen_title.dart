import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/demo/presentation/demo_mark.dart';

/// A tab's name at the top of its page (the Home's day, Discover, Activity,
/// Requests, Stack), in the screen role, followed by the demo's mark while
/// the demo runs ([DemoMark]).
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            header: true,
            child: LayoutBuilder(
              builder: (context, box) => Text(
                text,
                // Beside a control on a narrow phone it grows as far as its
                // words stay whole: `Discove / r` is what a grown one read.
                textScaler: TextScaleMetrics.wholeWordScaler(
                  TextScaleMetrics.displayScalerOf(context),
                  text: text,
                  style: AppType.screen,
                  width: box.maxWidth,
                ),
                style: AppType.screen.copyWith(color: room.ink),
              ),
            ),
          ),
        ),
        const DemoMark(),
      ],
    );
  }
}
