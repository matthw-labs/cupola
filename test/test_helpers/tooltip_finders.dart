import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Finds `material_ui`'s [Tooltip] by its message: the counterpart of
/// `find.byTooltip`, which `flutter_test` writes against the SDK's own
/// `Tooltip` class.
///
/// The app draws `material_ui`'s `Tooltip`, a different class from the SDK's,
/// so `find.byTooltip` finds nothing on it. Both classes end in the same
/// `RawTooltip` from `package:flutter/widgets.dart`, but a `Tooltip` whose
/// semantics are excluded, or whose message is empty, creates no `RawTooltip`:
/// the message is then read from the `Tooltip` itself. This mirrors
/// `flutter_test`'s `byTooltip` step for step, so the two behave alike:
/// [message] is a `String` (exact) or a `RegExp`, and [skipOffstage] skips
/// offstage nodes and inactive routes, as the SDK's does.
///
/// Remove this file, and call `find.byTooltip` again, once `flutter_test`
/// finds `material_ui`'s `Tooltip` itself.
extension UiTooltipFinders on CommonFinders {
  /// Finds `material_ui` tooltips whose message is [message].
  ///
  /// ```dart
  /// expect(find.byUiTooltip('Approve Charge'), findsOneWidget);
  /// expect(find.byUiTooltip(RegExp('Back.*')), findsNWidgets(2));
  /// ```
  Finder byUiTooltip(Pattern message, {bool skipOffstage = true}) {
    return byWidgetPredicate((Widget widget) {
      if (widget is Tooltip) {
        final String tooltipMessage =
            widget.message ?? widget.richMessage!.toPlainText();
        if ((widget.excludeFromSemantics ?? false) || tooltipMessage.isEmpty) {
          return message is RegExp
              ? message.hasMatch(tooltipMessage)
              : tooltipMessage == message;
        }
      }
      return widget is RawTooltip &&
          (message is RegExp
              ? message.hasMatch(widget.semanticsTooltip ?? '')
              : widget.semanticsTooltip == message);
    }, skipOffstage: skipOffstage);
  }
}
