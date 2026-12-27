import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/status_badge.dart';

/// One record in a service tab's list: a tone-walked glyph, a title over a
/// dim detail line, and a figure on the trailing edge.
///
/// Extracted from the Plex and Jellyfin tab screens, where the same seventy
/// lines were written twice, character for character, in a single pass. Three
/// things in it are load-bearing and all three are the kind that drift apart
/// once there are two copies: the colour comes from [statusToneColor] rather
/// than a raw `AppColors` arm, so the tone is walked for contrast against the
/// surface it lands on; the title and the figure go through [AppTheme]'s named
/// roles rather than a bare `TextStyle(fontSize:)`, which never reaches the
/// `wght` axis of the bundled variable face and renders its default instance
/// whatever weight it asks for; and the row speaks **one** sentence, with
/// [ExcludeSemantics] silencing the parts, which is what keeps a screen reader
/// from reading a title, a detail and a number as three unrelated nodes.
///
/// A row that opens something takes [onTap] and [semanticHint] itself rather
/// than being wrapped in a tappable: the sentence, the hint and the tap then
/// live on the one node that acts.
///
/// Not every row in the app is this row. A variant whose detail wraps freely,
/// or whose figure sits on a different type role, is a different row and says
/// so by staying where it is: NZBGet's is exactly that and is deliberately
/// left alone.
class ServiceRecordRow extends StatelessWidget {
  const ServiceRecordRow({
    super.key,
    required IconData this.icon,
    required this.tone,
    required this.title,
    required this.detail,
    required this.trailing,
    required this.semanticLabel,
    this.footer,
    this.onTap,
    this.semanticHint,
  }) : art = null,
       assert(
         (onTap == null) == (semanticHint == null),
         'A row that opens something says where it leads: onTap and semanticHint come together',
       );

  /// A record about a title: its [art] (a poster, `ServiceOverviewArt`) stands
  /// where the glyph does, and the [tone] still colours the trailing figure.
  ///
  /// A named constructor and not an optional widget beside the glyph: a row
  /// has one leading mark, and which one is a decision of the call site.
  const ServiceRecordRow.poster({
    super.key,
    required Widget this.art,
    required this.tone,
    required this.title,
    required this.detail,
    required this.trailing,
    required this.semanticLabel,
    this.footer,
    this.onTap,
    this.semanticHint,
  }) : icon = null,
       assert(
         (onTap == null) == (semanticHint == null),
         'A row that opens something says where it leads: onTap and semanticHint come together',
       );

  final IconData? icon;

  /// What sits under the detail, inside the body: a row of chips (the kinds of
  /// server a person has an account on). Part of the one sentence the row
  /// speaks, so the caller words it into [semanticLabel] and the footer is
  /// silenced with the rest.
  final Widget? footer;

  /// The picture that leads a [ServiceRecordRow.poster].
  final Widget? art;
  final StatusTone tone;
  final String title;
  final String detail;
  final String trailing;

  /// The whole sentence the row speaks. The parts are silenced beneath it.
  final String semanticLabel;

  /// What a tap on the row does. Null makes the row a plain record that
  /// speaks its sentence and offers no action. Always set together with
  /// [semanticHint].
  final VoidCallback? onTap;

  /// Where the tap leads, said after the sentence, e.g. 'opens the details'.
  /// Always set together with [onTap]: a row that acts says what it does.
  final String? semanticHint;

  /// The widest the trailing figure may grow, as a share of the row's content
  /// width. Past it the figure wraps (two lines) and then ellipsises, so the
  /// title always keeps the larger part of the row. One whose words would break
  /// there (`Administrat / or`, at a large reading size) goes under the detail.
  static const double trailingMaxFraction = 0.4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = statusToneColor(theme.colorScheme, tone);
    final card = AppCard.outlined(
      padding: const EdgeInsets.all(AppSpacing.l),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final figureStyle = AppTheme.data(theme.brightness);
          final figureRoom = constraints.maxWidth * trailingMaxFraction;
          final under =
              TextScaleMetrics.widestWord(
                trailing,
                figureStyle,
                scaler: MediaQuery.textScalerOf(context),
                atHyphens: true,
              ) >
              figureRoom;
          final figure = Text(
            trailing,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: under ? TextAlign.start : TextAlign.end,
            style: figureStyle.copyWith(color: color),
          );
          return Row(
            children: [
              art ?? Icon(icon, size: DesignTokens.sizeIcon, color: color),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    // A record with nothing to add under its title says so by
                    // leaving the line out, not by holding an empty one.
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        detail,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: CupolaThemeColors.of(context).dimText,
                        ),
                      ),
                    ],
                    if (under) ...[
                      const SizedBox(height: AppSpacing.xs),
                      figure,
                    ],
                    if (footer case final footer?) ...[
                      const SizedBox(height: AppSpacing.m),
                      footer,
                    ],
                  ],
                ),
              ),
              if (!under) ...[
                const SizedBox(width: AppSpacing.m),
                // Not Flexible: beside an Expanded body a Flexible of the same
                // flex is handed half the free width whether it fills it or
                // not, which floated a short figure mid-row and wrapped the
                // title early. The figure takes its natural width, on the
                // trailing edge, up to a cap so a long one cannot crush the
                // title.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: figureRoom),
                  child: figure,
                ),
              ],
            ],
          );
        },
      ),
    );

    final tap = onTap;
    if (tap == null) {
      return Semantics(
        container: true,
        label: semanticLabel,
        child: ExcludeSemantics(child: card),
      );
    }
    // The name, the hint and the tap live on one node. A wrapper around the
    // row put the tap on a nameless button and left the sentence on a node
    // that did nothing, so a screen reader found two halves of one control.
    return PressableScale(
      onTap: tap,
      semanticLabel: semanticLabel,
      semanticHint: semanticHint,
      excludeChildSemantics: true,
      child: card,
    );
  }
}
