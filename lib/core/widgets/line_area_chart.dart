import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/app_radius.dart';

/// One named series for [LineAreaChart].
class ChartSeries {
  final String label;
  final Color color;

  /// Points as (x, y). x is typically a timestamp; only relative order matters.
  /// A y that is not a number is a moment nothing was recorded: the line breaks
  /// there rather than run across it.
  final List<Offset> points;

  const ChartSeries({
    required this.label,
    required this.color,
    required this.points,
  });
}

/// A multi-series line chart with a light grid and a legend. Values are
/// normalized across all series to a shared y-range.
class LineAreaChart extends StatelessWidget {
  final List<ChartSeries> series;
  final String Function(double value)? valueFormatter;
  final double height;

  /// Where the axis starts and ends, when the figures alone would say less: a
  /// share or a size read against zero and its whole does not turn a ripple
  /// into a cliff. A figure past either still draws, on a longer axis.
  final double? floor;
  final double? ceiling;

  const LineAreaChart({
    super.key,
    required this.series,
    this.valueFormatter,
    this.height = 180,
    this.floor,
    this.ceiling,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasData = series.any(
      (s) => s.points.where((p) => !p.dy.isNaN).length > 1,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: hasData
              ? CustomPaint(
                  painter: _LineChartPainter(
                    series: series,
                    gridColor: colorScheme.outlineVariant.withValues(
                      alpha: 0.4,
                    ),
                    // Axis labels are re-laid-out on every poll, so they are
                    // tabular: proportional digits make the whole axis wobble
                    // as the readings change width.
                    labelStyle: theme.textTheme.labelSmall!.tabular.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    valueFormatter: valueFormatter,
                    floor: floor,
                    ceiling: ceiling,
                    textScaler: MediaQuery.textScalerOf(context),
                    textDirection: Directionality.of(context),
                  ),
                )
              : Center(
                  child: Text(
                    'No data',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
        const SizedBox(height: AppSpacing.m),
        Wrap(
          spacing: AppSpacing.l,
          runSpacing: AppSpacing.xs,
          children: [
            for (final s in series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: ShapeDecoration(
                      color: s.color,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(AppRadius.hair),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(s.label, style: theme.textTheme.labelSmall),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _LineChartPainter extends CustomPainter {
  final List<ChartSeries> series;
  final Color gridColor;
  final TextStyle labelStyle;
  final String Function(double value)? valueFormatter;
  final double? floor;
  final double? ceiling;
  final TextScaler textScaler;
  final TextDirection textDirection;

  _LineChartPainter({
    required this.series,
    required this.gridColor,
    required this.labelStyle,
    required this.valueFormatter,
    required this.floor,
    required this.ceiling,
    required this.textScaler,
    required this.textDirection,
  });

  @override
  void paint(Canvas canvas, Size size) {
    double minX = double.infinity, maxX = -double.infinity;
    double minY = double.infinity, maxY = -double.infinity;
    for (final s in series) {
      for (final p in s.points) {
        if (p.dx < minX) minX = p.dx;
        if (p.dx > maxX) maxX = p.dx;
        if (p.dy.isNaN) continue;
        if (p.dy < minY) minY = p.dy;
        if (p.dy > maxY) maxY = p.dy;
      }
    }
    if (!minX.isFinite || !maxX.isFinite || !minY.isFinite) return;
    if (floor case final floor? when floor < minY) minY = floor;
    if (ceiling case final ceiling? when ceiling > maxY) maxY = ceiling;
    if (minY == maxY) {
      maxY += 1;
      if (floor != minY) minY -= 1;
    }
    final rangeX = (maxX - minX).abs() < 1e-9 ? 1.0 : (maxX - minX);
    final rangeY = (maxY - minY).abs() < 1e-9 ? 1.0 : (maxY - minY);

    // The labels first: the plot starts after the widest of them, so a size
    // with its unit takes one line like a bare number does.
    final labels = [
      for (var i = 0; i <= 4; i++)
        TextPainter(
          text: TextSpan(
            text: _label(maxY - rangeY * i / 4),
            style: labelStyle,
          ),
          textDirection: textDirection,
          textScaler: textScaler,
          maxLines: 1,
        )..layout(maxWidth: size.width / 3),
    ];
    final leftPad =
        labels.fold(
          40.0,
          (widest, label) => label.width > widest ? label.width : widest,
        ) +
        4;
    const bottomPad = 4.0;
    final plotW = size.width - leftPad;
    final plotH = size.height - bottomPad;

    // Horizontal grid + y-axis labels (4 divisions).
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final (i, label) in labels.indexed) {
      final y = plotH * i / 4;
      canvas.drawLine(Offset(leftPad, y), Offset(size.width, y), gridPaint);
      label
        ..paint(canvas, Offset(leftPad - label.width - 4, y - label.height / 2))
        ..dispose();
    }

    double px(double x) => leftPad + ((x - minX) / rangeX) * plotW;
    double py(double y) => ((maxY - y) / rangeY) * plotH;

    for (final s in series) {
      if (s.points.length < 2) continue;
      final path = Path();
      var broken = true;
      for (final point in s.points) {
        if (point.dy.isNaN) {
          broken = true;
          continue;
        }
        final (x, y) = (px(point.dx), py(point.dy));
        broken ? path.moveTo(x, y) : path.lineTo(x, y);
        broken = false;
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = s.color,
      );
    }
  }

  String _label(double value) =>
      valueFormatter?.call(value) ?? value.toStringAsFixed(0);

  @override
  bool shouldRepaint(_LineChartPainter old) =>
      old.gridColor != gridColor ||
      old.floor != floor ||
      old.ceiling != ceiling ||
      old.textScaler != textScaler ||
      old.labelStyle != labelStyle ||
      !_seriesEquals(old.series, series);

  /// Content comparison of two series lists: reference equality would repaint
  /// on every rebuild since a fresh list is built each time.
  static bool _seriesEquals(List<ChartSeries> a, List<ChartSeries> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].label != b[i].label ||
          a[i].color != b[i].color ||
          !listEquals(a[i].points, b[i].points)) {
        return false;
      }
    }
    return true;
  }
}
