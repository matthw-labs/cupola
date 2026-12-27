import 'dart:ui' show ClipOp;

import 'package:material_ui/material_ui.dart';

/// The edge of a field, with a real gap where its label sits on it.
///
/// [ShapedInputBorder] takes the gap out of the shape and then strokes what is
/// left, the bottom of the gap with it: a hairline lower, right through the
/// label, so a focused field read `Password` struck out. This one draws the
/// whole edge and keeps the gap out of the drawing.
class FieldBorder extends ShapedInputBorder {
  const FieldBorder({super.borderSide, required super.shape, super.gapPadding});

  FieldBorder._of(ShapedInputBorder other)
    : this(
        borderSide: other.borderSide,
        shape: other.shape,
        gapPadding: other.gapPadding,
      );

  /// What the parent works out, as one of these: a border on its way from one
  /// state to the next is one too, and it is the last step that stays drawn.
  static ShapeBorder? _kept(ShapeBorder? border) =>
      border is ShapedInputBorder ? FieldBorder._of(border) : border;

  @override
  FieldBorder copyWith({
    BorderSide? borderSide,
    ShapeBorder? shape,
    double? gapPadding,
  }) => FieldBorder._of(
    super.copyWith(
      borderSide: borderSide,
      shape: shape,
      gapPadding: gapPadding,
    ),
  );

  @override
  FieldBorder scale(double t) => FieldBorder._of(super.scale(t));

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) =>
      _kept(super.lerpFrom(a, t));

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => _kept(super.lerpTo(b, t));

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0,
    double gapPercentage = 0,
    TextDirection? textDirection,
  }) {
    final open = gapStart != null && gapExtent > 0 && gapPercentage > 0;
    if (open) {
      // The label's room and the padding on both sides of it, grown as the
      // label comes up, exactly as the parent measures them.
      final width = (gapExtent + gapPadding * 2) * gapPercentage;
      final left = textDirection == TextDirection.rtl
          ? gapStart + gapPadding - width
          : gapStart - gapPadding;
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(
          left,
          rect.top - borderSide.width,
          width,
          borderSide.width * 3,
        ),
        clipOp: ClipOp.difference,
      );
    }
    super.paint(canvas, rect, textDirection: textDirection);
    if (open) canvas.restore();
  }
}
