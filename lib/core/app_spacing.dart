import 'package:cupola/core/generated/design_tokens.g.dart';

/// Spacing: one scale, read by the name of its step.
///
/// The scale is `space.scale` in `design/tokens/core.json`: 2 · 4 · 6 · 8 ·
/// 10 · 12 · 14 · 16 · 20 · 24 · 28 · 32 · 40 · 56. A value off it is a
/// defect, and so is a number written at a call site
/// (`test/core/theme/spacing_scale_guard_test.dart`). The rhythm steps
/// ([row], [l], [slabY], [gutter], [section], [top]) are the ones the layouts
/// are drawn with; the 2, 6, 10 and 14 steps live inside components.
///
/// The numbered steps mirror the token names (`2xs` → [x2s], `2xl` → [x2l]):
/// the older ladder (`sm`, `md`, `lg`, `xl` …) was retired because its `xl`
/// was 24 where the scale's is 20.
class AppSpacing {
  AppSpacing._();

  /// 2dp - Inside components only: glyph-to-label gap, two lines of a row.
  static const double x2s = DesignTokens.spaceScale2xs;

  /// 4dp - Tight gaps; a chip's vertical padding.
  static const double xs = DesignTokens.spaceScaleXs;

  /// 6dp - Inside components only: a chip's inner padding.
  static const double s = DesignTokens.spaceScaleS;

  /// 8dp - Related elements; the gap between chips in a rail.
  static const double m = DesignTokens.spaceScaleM;

  /// 10dp - A row's vertical padding.
  static const double row = DesignTokens.spaceScaleRow;

  /// 12dp - Compact spacing: rail and grid gaps, row gaps.
  static const double l = DesignTokens.spaceScaleL;

  /// 14dp - A slab's vertical padding.
  static const double slabY = DesignTokens.spaceScaleSlabY;

  /// 16dp - The page gutter and a slab's padding.
  static const double gutter = DesignTokens.spaceScaleGutter;

  /// 20dp - A sheet title's leading inset.
  static const double scaleXl = DesignTokens.spaceScaleXl;

  /// 24dp - Section separation inside a page.
  static const double x2l = DesignTokens.spaceScale2xl;

  /// 28dp - The space above a section heading.
  static const double section = DesignTokens.spaceScaleSection;

  /// 32dp - Major blocks.
  static const double x3l = DesignTokens.spaceScale3xl;

  /// 40dp - The largest section break.
  static const double x4l = DesignTokens.spaceScale4xl;

  /// 56dp - A screen's top margin, under the status bar.
  static const double top = DesignTokens.spaceScaleTop;

  // --- Grid Spacing ---

  /// Gap between grid items: [l].
  static const double gridGap = DesignTokens.spaceGridGap;

  /// Gap between carousel items, the rail gap: [l].
  static const double carouselGap = DesignTokens.spaceCarouselGap;
}
