import 'package:flutter/widgets.dart';

/// A mark (a status dot, a bullet) beside the first line of a block of text,
/// centred on that line's letters at any reading size.
///
/// A box one line tall, `fontSize × height`, gets this wrong twice: it ignores
/// the reading size, and the app sets `applyHeightToFirstAscent: false`, so the
/// first line's leading falls below its letters and the box's middle sits low.
/// This measures the first line the way the text beside it is laid out: the
/// same [style], the context's text scaler and text height behaviour.
class FirstLineMark extends StatelessWidget {
  const FirstLineMark({super.key, required this.style, required this.child});

  /// The style of the text the mark stands beside.
  final TextStyle style;

  /// The mark, centred on the first line's letters.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final centre = firstLineCentre(context, style);
    return SizedBox(
      height: centre * 2,
      child: Center(child: child),
    );
  }
}

/// The distance from the top of a block of text in [style] to the middle of
/// its first line's letters, laid out as the text beside the mark is.
double firstLineCentre(BuildContext context, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: '0',
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    textHeightBehavior: DefaultTextHeightBehavior.maybeOf(context),
  )..layout();
  final line = painter.computeLineMetrics().first;
  painter.dispose();
  return line.baseline + (line.descent - line.ascent) / 2;
}
