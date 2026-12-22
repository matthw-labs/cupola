import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/room_art.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/ambient_background.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

/// One section of Activity: its name over a slab of rows.
///
/// The name sits on the page, above the slab, with what the section counts at
/// its end (`4 moving · 1 stuck`); when [onOpen] is given the count leads to
/// the section's own view, with a chevron. A section with nothing to say is
/// not drawn: the page decides that, never an empty slab.
class ActivitySection extends StatelessWidget {
  const ActivitySection({
    super.key,
    required this.title,
    required this.children,
    this.meta,
    this.onOpen,
    this.openHint,
    this.semanticLabel,
    this.slabPadding = const EdgeInsets.symmetric(
      horizontal: AppSpacing.gutter,
    ),
    this.light,
    this.controls,
  });

  /// What narrows the rows, between the name and the slab: filter pills.
  /// Null for none.
  final Widget? controls;

  /// The picture of the light of the section's first title: its slab glows
  /// with it. Null for an unlit slab.
  final RoomArt? light;

  /// The section's name: `Downloads`, `Finished today`.
  final String title;

  /// What it counts, at the end of the name's line: `4 moving · 1 stuck`.
  final String? meta;

  /// Where the count leads.
  final VoidCallback? onOpen;

  /// Where [onOpen] leads, to a screen reader: `Opens Downloads`.
  final String? openHint;

  /// The heading as a screen reader says it, when the name and the count are
  /// not the whole sentence.
  final String? semanticLabel;

  final EdgeInsets slabPadding;

  /// The rows, on the slab.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ActivitySectionHeading(
          title: title,
          meta: meta,
          semanticLabel: semanticLabel,
          onOpen: onOpen,
          openHint: openHint,
        ),
        if (controls case final controls?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              AppSpacing.gutter,
              AppSpacing.m,
            ),
            child: controls,
          ),
        Padding(
          padding: activitySlabGutter,
          child: ActivitySlab(
            padding: slabPadding,
            light: light,
            children: children,
          ),
        ),
      ],
    );
  }
}

/// The page gutter an Activity slab sits in, and the one a lazy list's slab
/// segments sit in ([ActivitySlabSegment]).
const EdgeInsets activitySlabGutter = EdgeInsets.symmetric(
  horizontal: AppSpacing.gutter,
);

/// The name of a section over its slab: the same heading [ActivitySection]
/// draws, public so a lazy list can draw it above its own slab segments.
class ActivitySectionHeading extends StatelessWidget {
  const ActivitySectionHeading({
    super.key,
    required this.title,
    this.meta,
    this.semanticLabel,
    this.onOpen,
    this.openHint,
  });

  /// The section's name: `Downloads`, `Finished today`.
  final String title;

  /// What it counts, at the end of the name's line: `4 moving · 1 stuck`.
  final String? meta;

  /// The heading as a screen reader says it, when the name and the count are
  /// not the whole sentence.
  final String? semanticLabel;

  /// Where the count leads. Null when the count is only a count.
  final VoidCallback? onOpen;

  /// Where [onOpen] leads, to a screen reader: `Opens Downloads`.
  final String? openHint;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final metaStyle = AppType.meta.copyWith(color: room.inkSecondary);
    final open = onOpen;
    final count = meta == null
        ? null
        : Text(
            meta!,
            style: open == null
                ? metaStyle
                : metaStyle.weight(FontWeight.w600).tabular,
          );
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    final titleText = Text(
      title,
      style: AppType.section.copyWith(color: room.ink),
    );
    final heading = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.section,
        AppSpacing.gutter,
        AppSpacing.l,
      ),
      child: Semantics(
        header: true,
        label: semanticLabel ?? [title, ?meta].join(', '),
        button: open != null,
        hint: openHint,
        onTap: open,
        excludeSemantics: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // At a large reading size, or when the count is longer than what
            // the name leaves of the line (`3 faults · 2 violations · 3
            // requests` on a phone), the count goes under the name: beside
            // it, the name broke inside its words or the count ran past the
            // page.
            final stacked =
                large ||
                (meta != null &&
                    !_fitsBeside(
                      context,
                      title: title,
                      meta: meta!,
                      led: open != null,
                      width: constraints.maxWidth,
                    ));
            return Flex(
              direction: stacked ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: stacked
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (stacked) titleText else Expanded(child: titleText),
                if (count != null) ...[
                  if (!stacked) const SizedBox(width: AppSpacing.l),
                  if (open == null)
                    count
                  else
                    InkWell(
                      onTap: open,
                      customBorder: RoundedSuperellipseBorder(
                        borderRadius: AppRadius.borderRadiusChip,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Under the name, at a large size, the count wraps
                            // rather than run past the page.
                            if (stacked) Flexible(child: count) else count,
                            const SizedBox(width: AppSpacing.x2s),
                            Icon(
                              Symbols.chevron_right_rounded,
                              size: DesignTokens.sizeIconS,
                              color: room.inkSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
    return heading;
  }
}

/// The slab Activity's rows sit on.
class ActivitySlab extends StatelessWidget {
  const ActivitySlab({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
    this.light,
  });

  final List<Widget> children;
  final EdgeInsets padding;

  /// See [ActivitySection.light].
  final RoomArt? light;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: room.slab,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusSlab,
          side: BorderSide(color: room.hair),
        ),
      ),
      child: ClipRSuperellipse(
        borderRadius: AppRadius.borderRadiusSlab,
        child: Stack(
          children: [
            if (light != null) Positioned.fill(child: SlabLight(art: light)),
            Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A line of rows inside a slab that leads on: `All 48 requests` and what it
/// counts, with a chevron, over a hairline.
class ActivitySlabLink extends StatelessWidget {
  const ActivitySlabLink({
    super.key,
    required this.label,
    required this.onTap,
    this.meta,
    this.divided = true,
  });

  final String label;
  final String? meta;
  final VoidCallback onTap;

  /// Whether a hairline separates it from the rows above.
  final bool divided;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final labelText = Text(
      label,
      style: AppType.label.copyWith(color: room.inkSecondary),
    );
    final metaStyle = AppType.meta.copyWith(color: room.inkTertiary);
    // At a large reading size the count goes under the label, whole: beside
    // it, what was left of the line cut the count inside its words.
    final stacked = MediaQuery.textScalerOf(context).scale(10) >= 13;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: divided ? Border(top: BorderSide(color: room.hair)) : null,
      ),
      child: Semantics(
        button: true,
        // The dot between the counts is for the eye: said aloud it is a pause.
        label: [
          label,
          if (meta case final meta?) spokenFromDotted(meta),
        ].join(', '),
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                if (stacked)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.m,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          labelText,
                          if (meta case final meta?)
                            Text(meta, style: metaStyle),
                        ],
                      ),
                    ),
                  )
                else ...[
                  Expanded(child: labelText),
                  if (meta case final meta?) ...[
                    const SizedBox(width: AppSpacing.m),
                    Flexible(
                      child: Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: metaStyle,
                      ),
                    ),
                  ],
                ],
                const SizedBox(width: AppSpacing.x2s),
                Icon(
                  Symbols.chevron_right_rounded,
                  size: DesignTokens.sizeIconS,
                  color: room.inkSecondary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether [meta] fits on the line of [title], with the gap between them and,
/// for a count that leads on ([led]), its chevron: measured as it will be set,
/// at the reader's text size. A few points of slack keep a count that only
/// just fits beside the name from wrapping under it on rounding.
bool _fitsBeside(
  BuildContext context, {
  required String title,
  required String meta,
  required bool led,
  required double width,
}) {
  final room = CupolaRoom.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  double measure(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final result = painter.width;
    painter.dispose();
    return result;
  }

  final metaStyle = AppType.meta.copyWith(color: room.inkSecondary);
  final countWidth = measure(
    meta,
    led ? metaStyle.weight(FontWeight.w600).tabular : metaStyle,
  );
  final chevron = led ? 16 + AppSpacing.x2s : 0;
  return measure(title, AppType.section) +
          AppSpacing.l +
          countWidth +
          chevron +
          4 <=
      width;
}

/// One row's slice of an [ActivitySlab], for a lazy list: a `ListView.builder`
/// cannot put a slab's rows in one `Column`, so each row is a segment that
/// paints its part of the slab's fill and hairline. The first segment rounds
/// the top, the last rounds the bottom, and a middle one shows only its sides.
/// The segment keeps the page gutter ([activitySlabGutter]) and pads its child
/// as the slab does.
class ActivitySlabSegment extends StatelessWidget {
  const ActivitySlabSegment({
    super.key,
    required this.first,
    required this.last,
    required this.child,
  });

  /// Whether this is the slab's first segment (its top is rounded).
  final bool first;

  /// Whether this is the slab's last segment (its bottom is rounded).
  final bool last;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return Padding(
      padding: activitySlabGutter,
      child: CustomPaint(
        painter: _SlabSlicePainter(
          first: first,
          last: last,
          fill: room.slab,
          hair: room.hair,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: child,
        ),
      ),
    );
  }
}

/// Paints a slice of a slab: the rounded rectangle of the whole slab, extended
/// past the slice on every side that is not an end, clipped to the slice.
class _SlabSlicePainter extends CustomPainter {
  const _SlabSlicePainter({
    required this.first,
    required this.last,
    required this.fill,
    required this.hair,
  });

  final bool first;
  final bool last;
  final Color fill;
  final Color hair;

  static const double _radius = AppRadius.slab;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final rect = Rect.fromLTRB(
      0,
      first ? 0 : -2 * _radius,
      size.width,
      last ? size.height : size.height + 2 * _radius,
    );
    final shape = RSuperellipse.fromRectAndRadius(
      rect.deflate(0.5),
      const Radius.circular(_radius),
    );
    canvas.drawRSuperellipse(shape, Paint()..color = fill);
    canvas.drawRSuperellipse(
      shape,
      Paint()
        ..color = hair
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SlabSlicePainter oldDelegate) =>
      first != oldDelegate.first ||
      last != oldDelegate.last ||
      fill != oldDelegate.fill ||
      hair != oldDelegate.hair;
}
