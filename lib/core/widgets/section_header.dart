import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

/// A reusable section header with title and optional "See all" action.
///
/// Follows Material Design 3 styling with consistent typography
/// and tap feedback for the entire header area.
///
/// Publishes itself as one heading to assistive technology. Title, subtitle and
/// the chevron are three visual pieces of one label, so the header silences its
/// own subtree and speaks a composed string instead, otherwise a screen reader
/// stops on each fragment and the "see all" affordance, being a bare chevron,
/// has no name at all.
class SectionHeader extends StatelessWidget {
  /// The floor a finger can reach when the whole header is the button: iOS's
  /// 44pt.
  static const double _minTouchTarget = 44;

  /// The title text for the section
  final String title;

  /// Optional callback when the header is tapped (e.g., a "See all" action)
  final VoidCallback? onTap;

  /// Whether to show the chevron icon indicating more content
  final bool showChevron;

  /// Optional trailing widget (alternative to chevron)
  final Widget? trailing;

  /// Optional subtitle text
  final String? subtitle;

  /// Overrides the spoken name of the header.
  ///
  /// Defaults to [title], plus [subtitle] when there is one. Pass it when the
  /// visible title folds a count into brackets ("Alerts (3)"), or when a
  /// non-interactive [trailing] carries information the sentence needs; this
  /// header silences its own subtree, so a trailing count is not spoken unless
  /// it is in here.
  final String? semanticLabel;

  /// What tapping the header does, e.g. 'opens the Readarr library'.
  ///
  /// The chevron is the only visual affordance and a chevron has no name, so
  /// without this a screen reader offers "Authors, heading, button" and no clue
  /// where the button leads. Read out after the label, as a hint.
  final String? semanticHint;

  /// Back and forward for the row of posters under the heading
  /// (`RailArrows.of`), at the row's end, with the chevron moving beside the
  /// title. They are the pointer's: a mouse cannot swipe. A screen reader
  /// walks the row's tiles, and Tab reaches them and scrolls them into view,
  /// so the arrows are silent and never take the focus.
  final Widget? rail;

  /// Whether [trailing] is a control in its own right.
  ///
  /// Set by the constructors rather than by callers: [SectionHeader.action] is
  /// how you ask for it. It keeps [trailing] outside the region this header
  /// silences, so a nested button stays reachable.
  final bool trailingIsInteractive;

  /// Whether the header adds the page's horizontal inset itself.
  ///
  /// True for every constructor but [SectionHeader.flush] and
  /// [SectionHeader.flushAction], which sit in a body the page has already
  /// inset.
  final bool _carriesInset;

  const SectionHeader({
    super.key,
    required this.title,
    this.onTap,
    this.showChevron = true,
    this.trailing,
    this.subtitle,
    this.semanticLabel,
    this.semanticHint,
    this.rail,
  }) : trailingIsInteractive = false,
       _carriesInset = true;

  /// A header whose [trailing] is its own control, a "New" button, say.
  ///
  /// Not tappable itself: two tap targets in one row, one of them the whole row,
  /// is exactly the ambiguity a screen-reader user would have to resolve by
  /// guessing.
  const SectionHeader.action({
    super.key,
    required this.title,
    required this.trailing,
    this.subtitle,
    this.semanticLabel,
  }) : onTap = null,
       showChevron = false,
       semanticHint = null,
       rail = null,
       trailingIsInteractive = true,
       _carriesInset = true,
       assert(
         trailing != null,
         'SectionHeader.action needs a trailing control',
       );

  /// The default header for a body whose own padding already carries the page
  /// inset (a `ListView(padding: …horizontal: AppSpacing.gutter…)`): it adds none,
  /// so its title lines up with the rows under it instead of sitting at twice
  /// the inset. Never wrap a [SectionHeader] in horizontal padding instead;
  /// `test/core/widgets/section_header_inset_guard_test.dart` holds that.
  const SectionHeader.flush({
    super.key,
    required this.title,
    this.onTap,
    this.showChevron = true,
    this.trailing,
    this.subtitle,
    this.semanticLabel,
    this.semanticHint,
    this.rail,
  }) : trailingIsInteractive = false,
       _carriesInset = false;

  /// [SectionHeader.action] for a body that is already inset: see
  /// [SectionHeader.flush].
  const SectionHeader.flushAction({
    super.key,
    required this.title,
    required this.trailing,
    this.subtitle,
    this.semanticLabel,
  }) : onTap = null,
       showChevron = false,
       semanticHint = null,
       rail = null,
       trailingIsInteractive = true,
       _carriesInset = false,
       assert(
         trailing != null,
         'SectionHeader.flushAction needs a trailing control',
       );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final spokenLabel =
        semanticLabel ??
        joinSpokenParts([title, spokenFromDotted(subtitle ?? '')]);

    // Title and optional subtitle, as one label rather than two stops: a
    // subtitle read on its own has no context.
    //
    // Clamped because this is chrome, and follows the reading size only so far:
    // the same contract `TextScaleMetrics` states for a compact box and the
    // floating nav bar applies at 1.3x. Unclamped, `titleLarge` at 2x is 44pt
    // bold, wider than the room a header row leaves beside its action, and
    // Flutter's answer to a single word that cannot fit a line is to break it
    // mid-word: "Downloadi/ng", "Req/uest". A clamped title wraps between words
    // instead, which is a failure mode a heading survives.
    final titleBlock = ExcludeSemantics(
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: TextScaleMetrics.defaultMaxScaleFactor,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleLarge!.weight(FontWeight.w600),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: AppSpacing.x2s),
              Text(
                subtitle!,
                // Tabular: callers use the subtitle for live progress counts
                // ("3 of 12 selected", "2 of 9 being re-imported") that change
                // under the user's finger, and proportional digits make the
                // whole line shuffle sideways on every tap.
                style: theme.textTheme.bodySmall!.tabular.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );

    final Widget? end = trailing != null
        ? (trailingIsInteractive
              ? trailing!
              : ExcludeSemantics(child: trailing))
        : (showChevron && onTap != null
              ? ExcludeSemantics(
                  child: Icon(
                    Symbols.chevron_right_rounded,
                    color: colorScheme.primary,
                  ),
                )
              : null);

    // Past this reading size a title and its action stop fitting one line on a
    // phone, and no amount of eliding fixes that. A truncated "See a…" is worse
    // than a second line. So the row becomes a stack, which is the same answer
    // iOS gives its own controls at accessibility sizes. Keyed off the scaler
    // rather than a `LayoutBuilder` on purpose: a `LayoutBuilder` cannot report
    // intrinsic dimensions, and this widget sits inside callers that ask for
    // them.
    //
    // Only a real [trailing] stacks. The implicit chevron is a glyph, not a
    // label: it never competes with the title for the line, and stacked it was
    // left alone on a line of its own under a plain tappable header.
    final stacked =
        trailing != null &&
        MediaQuery.textScalerOf(context).scale(14) > 14 * 1.4;

    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                titleBlock,
                const SizedBox(height: AppSpacing.xs),
                // Full width now, so a trailing that wraps internally has room
                // to do it.
                SizedBox(width: double.infinity, child: end),
              ],
            )
          : rail != null
          // The row's arrows take its end. A link keeps its place before
          // them; the bare chevron that says the heading opens the rest steps
          // in beside the title.
          ? Row(
              children: [
                if (trailing == null)
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(child: titleBlock),
                        ?end,
                      ],
                    ),
                  )
                else ...[
                  Expanded(child: titleBlock),
                  ?end,
                ],
                ExcludeSemantics(child: rail),
              ],
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: titleBlock),
                ?end,
              ],
            ),
    );

    return Padding(
      padding: _carriesInset
          ? const EdgeInsets.symmetric(horizontal: AppSpacing.gutter)
          : EdgeInsets.zero,
      child: Semantics(
        container: true,
        // Guarantees this node's label stays exactly `spokenLabel`, and that an
        // interactive `trailing` keeps a node of its own.
        explicitChildNodes: true,
        header: true,
        button: onTap != null,
        label: spokenLabel,
        hint: onTap == null ? null : semanticHint,
        onTap: onTap,
        child: onTap == null
            ? content
            : InkWell(
                onTap: onTap,
                customBorder: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.m),
                ),
                // The name and the tap action are published above; without this
                // the ink response adds a second, unnamed actionable node.
                excludeFromSemantics: true,
                // The row is the target, and a one-line title makes it 36pt
                // tall. A `ConstrainedBox` floor, not a `minimumSize`, so no
                // density can take it back.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _minTouchTarget),
                  child: content,
                ),
              ),
      ),
    );
  }
}
