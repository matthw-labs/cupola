import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// The reading sizes of Android 14 and later, where small text grows more than
/// large: at the end of the slider a 12pt label doubles and a 30pt figure gains
/// a quarter. `TextScaler.linear`, which is iOS's, never shows what that does to
/// a box measured for both.
///
/// The steps are the system's own (`FontScaleConverterFactory`), and [step] is
/// one of them: 1.15, 1.3, 1.5, 1.8 or 2.
class AndroidTextScaler extends TextScaler {
  AndroidTextScaler(this.step) : _grown = _steps[step]!;

  static const _sizes = [0.0, 8.0, 10.0, 12.0, 14.0, 18.0, 20.0, 24.0, 30.0];
  static final _steps = {
    1.15: [0.0, 9.2, 11.5, 13.8, 16.4, 19.8, 21.8, 25.2, 30.0],
    1.3: [0.0, 10.4, 13.0, 15.6, 18.8, 21.6, 23.6, 26.4, 30.0],
    1.5: [0.0, 12.0, 15.0, 18.0, 22.0, 24.0, 26.0, 28.0, 30.0],
    1.8: [0.0, 14.4, 18.0, 21.6, 24.4, 27.6, 30.8, 32.8, 34.8],
    2.0: [0.0, 16.0, 20.0, 24.0, 26.0, 30.0, 34.0, 36.0, 38.0],
  };

  final double step;
  final List<double> _grown;

  @override
  double scale(double fontSize) {
    for (var i = 1; i < _sizes.length; i++) {
      if (fontSize <= _sizes[i]) {
        return _between(
          fontSize,
          from: (_sizes[i - 1], _grown[i - 1]),
          to: (_sizes[i], _grown[i]),
        );
      }
    }
    // Every step comes back to the size as it is at 100.
    if (fontSize >= 100) return fontSize;
    return _between(
      fontSize,
      from: (_sizes.last, _grown.last),
      to: (100.0, 100.0),
    );
  }

  static double _between(
    double size, {
    required (double, double) from,
    required (double, double) to,
  }) => ui.lerpDouble(from.$2, to.$2, (size - from.$1) / (to.$1 - from.$1))!;

  @override
  double get textScaleFactor => step;
}
