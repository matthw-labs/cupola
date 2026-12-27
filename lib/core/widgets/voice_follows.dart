import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Moves the screen reader here when [when] turns true: to what took the place
/// of the control that was just pressed.
///
/// A control that leaves once it is answered takes the reader's place with it,
/// and the reader starts again from the first thing on the screen: after each
/// approval the whole page, from its top, to reach the next request. Only on
/// the change, so a page that opens with its answers already given is read
/// from its start.
class VoiceFollows extends StatefulWidget {
  const VoiceFollows({super.key, required this.when, required this.child});

  final bool when;

  /// What it lands on: a widget with a name of its own, or one inside the
  /// `Semantics` that names it.
  final Widget child;

  @override
  State<VoiceFollows> createState() => _VoiceFollowsState();
}

class _VoiceFollowsState extends State<VoiceFollows> {
  @override
  void didUpdateWidget(VoiceFollows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.when || !widget.when) return;
    if (!MediaQuery.accessibleNavigationOf(context)) return;
    // Two frames on: the first draws what took the place, and the phone has it
    // only after that one is over.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        context.findRenderObject()?.sendSemanticsEvent(
          const FocusSemanticEvent(),
        );
      });
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
