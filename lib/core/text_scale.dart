import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Helpers for laying out fixed-size boxes that contain scalable text.
///
/// A hard-coded height around a `Text` is the most common Dynamic Type bug in
/// this app's shape of UI: the poster rails, KPI cards and status cards all
/// pair a fixed-size image with one or two lines of label. At the default
/// reading size the constant fits; at an accessibility size the label overflows
/// and Flutter paints its overflow stripe over the content.
///
/// Rather than remove the constants: the image half genuinely is fixed, grow
/// the box by exactly the amount the text grew.
class TextScaleMetrics {
  TextScaleMetrics._();

  /// Ceiling applied when growing a compact box.
  ///
  /// Compact chrome (a 96pt-wide poster tile) cannot usefully track an
  /// accessibility scale of 3x; past this the label ellipsises instead, which is
  /// still legible and still not clipped.
  static const double defaultMaxScaleFactor = 1.6;

  /// Ceiling for compact chrome that must stay on one line.
  ///
  /// A strip of pills with connectors between them, or a bar of destinations,
  /// cannot reflow: past a point the only options are to clip or to elide, and
  /// eliding a two-word label destroys it. So this kind of chrome follows the
  /// reading size to 1.3× and stops: the value the floating navigation bar has
  /// always used, promoted to a token now that the import station bar needs the
  /// same guarantee.
  static const double singleLineChromeMaxScaleFactor = 1.3;

  /// Ceiling for display roles: the large titles (`AppType.screen`, `.room`,
  /// `.feature`, `.media`, `.figureHero`, and the display and headline levels of
  /// the text theme).
  ///
  /// Past this a long title takes most of the screen, and its wrap runs on
  /// through the room a headline needs. Body text keeps following the full
  /// reading scale; only the display roles stop here.
  static const double displayMaxScaleFactor = 1.35;

  /// The reading scale for a display role, clamped to [displayMaxScaleFactor].
  /// Pass it as the `textScaler:` of every `Text` drawn in one.
  static TextScaler displayScalerOf(BuildContext context) =>
      clampedScalerOf(context, maxScaleFactor: displayMaxScaleFactor);

  /// The reading scale used for compact boxes, clamped to
  /// [defaultMaxScaleFactor].
  static TextScaler clampedScalerOf(
    BuildContext context, {
    double maxScaleFactor = defaultMaxScaleFactor,
  }) => MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxScaleFactor);

  /// [scaler], stepped down only as far as keeps every word of [text] whole on
  /// a line [width] wide in [style] and, given [maxLines], the whole of it in
  /// that many lines; never under the default reading size.
  ///
  /// A word wider than its line is broken inside it ("Matchbo / x the M…"),
  /// and a line past the last is cut off, which read worse than the same words
  /// a little smaller: a compact label would rather shrink to fit, as a label
  /// does on Apple's platforms. Measured only above the default size, where
  /// nothing can need it.
  static TextScaler wholeWordScaler(
    TextScaler scaler, {
    required String text,
    required TextStyle? style,
    required double width,
    int? maxLines,
  }) {
    final size = style?.fontSize ?? 14;
    var factor = scaler.scale(size) / size;
    if (factor <= 1) return scaler;
    final widest = widestWord(text, style);
    if (widest * factor > width) {
      factor = width / widest;
      // The tracking does not grow with the letters, so a tight display style
      // comes out a little wider than its share: measured, not divided.
      while (factor > 1 &&
          widestWord(
                text,
                style,
                scaler: scaler.clamp(maxScaleFactor: factor),
              ) >
              width) {
        factor -= 0.01;
      }
    }
    if (maxLines != null) {
      // Down in small steps until the words take no more lines than given.
      while (factor > 1 && _lines(text, style, width, factor) > maxLines) {
        factor -= 0.05;
      }
    }
    return scaler.clamp(maxScaleFactor: factor < 1 ? 1 : factor);
  }

  /// How wide the longest word of [text] is in [style] at [scaler]: the least a
  /// line can be without a word broken inside it. A hyphen is no break unless
  /// [atHyphens] says that `pubsub- / player` will do.
  static double widestWord(
    String text,
    TextStyle? style, {
    TextScaler scaler = TextScaler.noScaling,
    bool atHyphens = false,
  }) {
    var widest = 0.0;
    for (final word in text.split(atHyphens ? _spaceOrHyphen : _space)) {
      if (word.isEmpty) continue;
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
      painter.dispose();
    }
    return widest;
  }

  static int _lines(String text, TextStyle? style, double width, double f) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.linear(f),
    )..layout(maxWidth: width);
    final lines = painter.computeLineMetrics().length;
    painter.dispose();
    return lines;
  }

  /// Where a line may break: not at a no-break space.
  static final _space = RegExp(r'[^\S\u00A0]+');
  static final _spaceOrHyphen = RegExp(r'[^\S\u00A0]+|(?<=-)');

  /// Height for a box whose [base] height includes [textHeight] worth of text at
  /// the default reading size.
  ///
  /// Returns [base] plus however much that text grew, so the fixed part (an
  /// image, a chart) keeps its size while the label gets the room it needs.
  ///
  /// ```dart
  /// // 138pt poster + 4pt gap + ~34pt of title/subtitle
  /// height: TextScaleMetrics.boxHeight(context, base: 176, textHeight: 34)
  /// ```
  static double boxHeight(
    BuildContext context, {
    required double base,
    required double textHeight,
    double maxScaleFactor = defaultMaxScaleFactor,
  }) {
    final delta =
        textHeight * (growthOf(context, maxScaleFactor: maxScaleFactor) - 1);
    return delta > 0 ? base + delta : base;
  }

  /// How many times taller a compact label is than at the default reading size.
  ///
  /// It is asked of the sizes labels are set in, never of a block's own height:
  /// from Android 14 on small text grows more than large, and a scaler asked
  /// about a 41pt letter, when what is there is a figure over a 13pt line,
  /// answers that nothing grows. The two sizes are the ones that grow most, one
  /// on the first steps of Android's slider and one on the last.
  static double growthOf(
    BuildContext context, {
    double maxScaleFactor = defaultMaxScaleFactor,
  }) {
    final scaler = clampedScalerOf(context, maxScaleFactor: maxScaleFactor);
    return math.max(scaler.scale(12) / 12, scaler.scale(14) / 14);
  }

  /// The lines a row's text may take: [atDefault] at the size it comes in, and
  /// as many as it needs, up to four, once text is larger. One line is a choice
  /// made at the default size, where it holds; past it the same line cuts what
  /// it was there to say.
  static int linesFor(BuildContext context, {int atDefault = 1}) =>
      growthOf(context) > 1 ? math.max(atDefault, 4) : atDefault;

  /// Share of a grid cell's height that is text, used by [aspectRatio].
  ///
  /// The tiles this is applied to are an icon, a label and a value line: most of
  /// the height moves with the reading size, but not all of it.
  static const double _textShareOfCell = 0.7;

  /// A `childAspectRatio` that grows the cell taller as text grows.
  ///
  /// `GridView`'s ratio is fixed while its labels are not, so a tile tuned at
  /// the default reading size clips its own text at an accessibility size.
  /// Lowering the ratio makes each cell taller by roughly the amount the text
  /// gained.
  static double aspectRatio(
    BuildContext context, {
    required double base,
    double maxScaleFactor = defaultMaxScaleFactor,
  }) {
    final growth = growthOf(context, maxScaleFactor: maxScaleFactor);
    if (growth <= 1) return base;
    return base / (1 + ((growth - 1) * _textShareOfCell));
  }
}
