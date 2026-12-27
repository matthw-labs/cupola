import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/activity/domain/fault_fact.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

export 'package:cupola/features/activity/domain/fault_fact.dart';

/// A quieter way out on a fault's card: `Remove`, `Keep waiting`.
typedef FaultCardAction = ({
  String label,
  VoidCallback onPressed,
  String? semanticLabel,
});

/// What a card says once a way out was taken, in place of its controls:
/// `Dropped · Radarr is looking for another download`, with Undo where the
/// way out can be taken back.
typedef FaultCardNote = ({String text, VoidCallback? onUndo});

/// Work the remedy started and that is still running, in place of the fill:
/// `Scrubbing tank · 2% · about 9 h left`, and how far it got.
typedef FaultCardRunning = ({String text, double? progress});

/// One fault in Needs you, with its way out on the card.
///
/// Read top-down at the card's whole width: who raised it by an amber warning
/// glyph (`TrueNAS · pool tank`), a headline that is a sentence (`Big Buck
/// Bunny is stuck at 47%`), what it means, then the facts it stands on in
/// cells ([facts]). A poster sits at the end of the first two lines; a
/// service's glyph is not art, since the source line already names it. A
/// download shows its proof: the release in mono, which way its bytes travel,
/// and how far it got in amber. The explanation says how long nothing has
/// arrived (a row's proof says it instead, since a row has no explanation).
///
/// Then the remedy: [primary] is the one amber fill (a fault's remedy is),
/// with a single quieter way out beside it, or several under it two a row;
/// [primarySubtitle] says under them what the fill will do. Once one was
/// taken the card says what happened ([note]) in their place. Why?, the
/// service's own words, closes the card on a line of its own.
///
/// [FaultCard.whole] is the Needs you page's: a slab of its own, the headline
/// set larger and Why? already open.
class FaultCard extends StatefulWidget {
  const FaultCard({
    super.key,
    required this.headline,
    this.source,
    this.explanation,
    this.why,
    this.art,
    this.release,
    this.proof,
    this.progress,
    this.facts = const [],
    this.primary,
    this.primarySubtitle,
    this.running,
    this.secondary = const [],
    this.note,
    this.divided = false,
  }) : _form = FaultCardForm.card;

  const FaultCard.whole({
    super.key,
    required this.headline,
    this.source,
    this.explanation,
    this.why,
    this.art,
    this.release,
    this.proof,
    this.progress,
    this.facts = const [],
    this.primary,
    this.primarySubtitle,
    this.running,
    this.secondary = const [],
    this.note,
  }) : divided = false,
       _form = FaultCardForm.whole;

  /// One line of a list, where the whole card is a click away (All on a
  /// tablet or a desktop): the art, the headline by its glyph, the line under
  /// it ([proof], else [source]), and the remedy beside them, the quieter
  /// ways out behind a ⋯. What it means, Why? and the proof's release and bar
  /// are the card's.
  const FaultCard.row({
    super.key,
    required this.headline,
    this.source,
    this.explanation,
    this.why,
    this.art,
    this.release,
    this.proof,
    this.progress,
    this.facts = const [],
    this.primary,
    this.primarySubtitle,
    this.running,
    this.secondary = const [],
    this.note,
    this.divided = false,
  }) : _form = FaultCardForm.row;

  /// The card in [form], for a caller that draws all three.
  const FaultCard.inForm(
    FaultCardForm form, {
    super.key,
    required this.headline,
    this.source,
    this.explanation,
    this.why,
    this.art,
    this.release,
    this.proof,
    this.progress,
    this.facts = const [],
    this.primary,
    this.primarySubtitle,
    this.running,
    this.secondary = const [],
    this.note,
    this.divided = false,
  }) : _form = form;

  /// `Big Buck Bunny is stuck at 47%`.
  final String headline;

  /// The sentence under it: `Nothing has arrived for 3 hours, and nobody
  /// sharing it has the whole file any more.`
  final String? explanation;

  /// Who raised it: `Radarr · qBittorrent`, `Sonarr · Cosmos Laundromat`.
  /// Null where the proof already says it (a download's route).
  final String? source;

  /// The service's own words, behind Why?.
  final String? why;

  /// The poster, or the service's glyph on a plate.
  final Widget? art;

  /// The release, in mono: `Big.Buck.Bunny.2008.1080p.BluRay`.
  final String? release;

  /// `Nothing for 3 h · Radarr → qBittorrent`.
  final String? proof;

  /// How far it got, 0 to 1, drawn in amber.
  final double? progress;

  /// The facts the fault stands on, in cells: `Pool` · `Healthy`.
  final List<FaultFact> facts;

  /// The amber fill.
  final Widget? primary;

  /// What [primary] does: `Radarr drops this one (1.1 GB so far), won't pick
  /// it again, and looks for another.`
  final String? primarySubtitle;

  /// Work under way, drawn in place of [primary]: blue, informational.
  final FaultCardRunning? running;

  /// The quieter ways out, at most two, beside each other.
  final List<FaultCardAction> secondary;

  /// Said in place of the controls once a way out was taken.
  final FaultCardNote? note;

  /// Whether a hairline separates it from the card above, inside a slab.
  final bool divided;

  final FaultCardForm _form;

  bool get _whole => _form == FaultCardForm.whole;

  @override
  State<FaultCard> createState() => _FaultCardState();
}

/// The three forms of a fault's card: in a list ([FaultCard]), a page's
/// slab of its own ([FaultCard.whole]), a line of a wide list
/// ([FaultCard.row]).
enum FaultCardForm { card, whole, row }

class _FaultCardState extends State<FaultCard> {
  late bool _whyOpen = widget._whole;

  @override
  Widget build(BuildContext context) {
    if (widget._form == FaultCardForm.row) return _FaultRow(card: widget);
    final room = CupolaRoom.of(context);
    final scheme = Theme.of(context).colorScheme;
    final amber = statusToneColor(
      scheme,
      StatusTone.warning,
      surface: room.slab,
    );
    final card = widget;
    final why = card.why;
    final note = card.note;
    final headlineStyle = (card._whole ? AppType.section : AppType.row)
        .copyWith(color: room.ink);

    final source = card.source;
    final glyph = Icon(
      Symbols.warning_rounded,
      size: source != null
          ? DesignTokens.sizeIconXs
          : (card._whole ? DesignTokens.sizeIconL : DesignTokens.sizeIcon),
      color: amber,
    );
    final headline = Text(card.headline, style: headlineStyle);

    final words = Semantics(
      container: true,
      label: joinSpokenSentences([
        source == null ? null : spokenFromDotted(source),
        card.headline,
        card.explanation,
        card.release,
        card.proof == null ? null : spokenFromDotted(card.proof!),
        for (final fact in card.facts) '${fact.label}: ${fact.value}',
      ]),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (source != null) ...[
                      Row(
                        children: [
                          glyph,
                          const SizedBox(width: AppSpacing.s),
                          Expanded(
                            child: Text(
                              source,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.meta
                                  .weight(FontWeight.w600)
                                  .copyWith(color: room.inkSecondary),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.s),
                      headline,
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.x2s),
                            child: glyph,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(child: headline),
                        ],
                      ),
                    // Beside the art too: a poster is taller than a headline,
                    // and under it the explanation left a gap.
                    if (card.explanation case final explanation?) ...[
                      const SizedBox(height: AppSpacing.s),
                      Text(
                        explanation,
                        style: AppType.body.copyWith(color: room.inkSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              if (card.art case final art?) ...[
                const SizedBox(width: AppSpacing.l),
                art,
              ],
            ],
          ),
          if (card.release case final release?) ...[
            const SizedBox(height: AppSpacing.m),
            Text(
              release,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
              style: AppType.mono.copyWith(color: room.inkSecondary),
            ),
          ],
          if (card.proof case final proof?) ...[
            const SizedBox(height: AppSpacing.x2s),
            Text(proof, style: AppType.meta.copyWith(color: room.inkSecondary)),
          ],
          if (card.facts.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.l),
            FaultEvidence(facts: card.facts),
          ],
          if (card.progress case final progress?) ...[
            const SizedBox(height: AppSpacing.m),
            ClipRSuperellipse(
              borderRadius: BorderRadius.circular(AppRadius.pill),
              child: LinearProgressIndicator(
                value: progress.clamp(0, 1).toDouble(),
                minHeight: 4,
                color: amber,
                backgroundColor: room.fillTrack,
              ),
            ),
          ],
        ],
      ),
    );

    final secondary = card.secondary;
    // Beside the fill only while both fit: at large text they stack.
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    final besidePrimary =
        !large &&
        card.running == null &&
        card.primary != null &&
        secondary.length == 1;
    final controls = note != null
        ? FaultNoteLine(note: note)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (card.running case final running?)
                _Running(running: running)
              else if (besidePrimary)
                // One quieter way out sits beside the fill, at the size of its
                // words: two full-width buttons stacked took 110pt for two
                // words each.
                Row(
                  children: [
                    Expanded(child: card.primary!),
                    const SizedBox(width: AppSpacing.m),
                    _QuietWayOut(action: secondary.single),
                  ],
                )
              else
                ?card.primary,
              if (card.primarySubtitle case final subtitle?
                  when card.running == null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  subtitle,
                  style: AppType.meta.copyWith(color: room.inkSecondary),
                ),
              ],
              // Two a row: a health check failing on four \*arrs has three
              // other ways out, and a third beside them kept a word a line.
              if (!besidePrimary)
                for (var start = 0; start < secondary.length; start += 2)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.m),
                    child: Row(
                      children: [
                        for (final (index, action)
                            in secondary.skip(start).take(2).indexed) ...[
                          if (index > 0) const SizedBox(width: AppSpacing.m),
                          Expanded(child: _QuietWayOut(action: action)),
                        ],
                      ],
                    ),
                  ),
            ],
          );

    final whyLine = why == null
        ? null
        : _WhyLine(
            why: why,
            open: _whyOpen,
            onToggle: () => setState(() => _whyOpen = !_whyOpen),
          );

    final content = Padding(
      padding: EdgeInsets.symmetric(
        vertical: card._whole ? AppSpacing.gutter : AppSpacing.l,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          words,
          const SizedBox(height: AppSpacing.slabY),
          controls,
          ?whyLine,
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        border: card.divided ? Border(top: BorderSide(color: room.hair)) : null,
      ),
      child: content,
    );
  }
}

/// [FaultCard.row]: one line of a wide list.
class _FaultRow extends StatelessWidget {
  const _FaultRow({required this.card});

  final FaultCard card;

  /// Narrower than this, the remedy goes under the words, as on a tablet's
  /// list beside an open title.
  static const double _besideFrom = 480;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final amber = statusToneColor(
      Theme.of(context).colorScheme,
      StatusTone.warning,
      surface: room.slab,
    );
    final note = card.note;
    final running = card.running;
    final line = card.proof ?? card.source;
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;

    final words = Semantics(
      container: true,
      label: joinSpokenSentences([
        card.headline,
        line == null ? null : spokenFromDotted(line),
      ]),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.x2s),
                child: Icon(
                  Symbols.warning_rounded,
                  size: DesignTokens.sizeIcon,
                  color: amber,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  card.headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.row.copyWith(color: room.ink),
                ),
              ),
            ],
          ),
          if (line != null)
            Padding(
              padding: const EdgeInsets.only(left: 16 + AppSpacing.xs),
              child: Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.meta.copyWith(color: room.inkSecondary),
              ),
            ),
        ],
      ),
    );

    // The remedy at the size of its words, never the card's full width.
    final primary = card.primary;
    final controls = <Widget>[
      if (primary != null) IntrinsicWidth(child: primary),
      if (card.secondary.isNotEmpty) ...[
        const SizedBox(width: AppSpacing.m),
        _MoreWaysOut(actions: card.secondary, about: card.headline),
      ],
    ];
    final settled = note != null || running != null;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: card.divided ? Border(top: BorderSide(color: room.hair)) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
        child: LayoutBuilder(
          builder: (context, box) {
            final beside = !large && box.maxWidth >= _besideFrom;
            final column = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                words,
                if (note != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  FaultNoteLine(note: note),
                ] else if (running != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  _Running(running: running),
                ] else if (!beside && controls.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.m),
                  Row(children: controls),
                ],
              ],
            );
            return Row(
              children: [
                if (card.art case final art?) ...[
                  SizedBox(
                    width: _artWidth,
                    height: _artHeight,
                    child: FittedBox(child: art),
                  ),
                  const SizedBox(width: AppSpacing.l),
                ],
                Expanded(child: column),
                if (beside && !settled && controls.isNotEmpty) ...[
                  const SizedBox(width: AppSpacing.l),
                  ...controls,
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  static const double _artWidth = 36;
  static const double _artHeight = 54;
}

/// A row's quieter ways out, behind ⋯: `Remove`, `Keep waiting`.
class _MoreWaysOut extends StatelessWidget {
  const _MoreWaysOut({required this.actions, required this.about});

  final List<FaultCardAction> actions;

  /// The headline, for a screen reader to say whose ways out these are.
  final String about;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) => OutlinedButton(
        onPressed: () async {
          final box = context.findRenderObject()! as RenderBox;
          final overlay =
              Overlay.of(context).context.findRenderObject()! as RenderBox;
          final at = box.localToGlobal(
            box.size.bottomLeft(Offset.zero),
            ancestor: overlay,
          );
          final chosen = await showMenu<int>(
            context: context,
            position: RelativeRect.fromRect(
              at & const Size(1, 1),
              Offset.zero & overlay.size,
            ),
            items: [
              for (final (index, action) in actions.indexed)
                PopupMenuItem(
                  value: index,
                  child: Text(
                    action.label,
                    semanticsLabel: action.semanticLabel,
                  ),
                ),
            ],
          );
          if (chosen != null) actions[chosen].onPressed();
        },
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.standard,
        ),
        child: Icon(
          Symbols.more_horiz_rounded,
          size: DesignTokens.sizeIcon,
          semanticLabel: 'More ways out, $about',
        ),
      ),
    );
  }
}

/// What a fault says once a way out was taken, with Undo where it can be
/// taken back: on its card, and on the Home's row of the same download.
class FaultNoteLine extends StatelessWidget {
  const FaultNoteLine({super.key, required this.note});

  final FaultCardNote note;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final undo = note.onUndo;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                note.text,
                style: AppType.label.copyWith(color: room.inkSecondary),
              ),
            ),
          ),
          if (undo != null) ...[
            const SizedBox(width: AppSpacing.m),
            TextButton(
              onPressed: undo,
              style: TextButton.styleFrom(
                foregroundColor: room.ink,
                minimumSize: const Size(56, 44),
                visualDensity: VisualDensity.standard,
              ),
              child: const Text('Undo'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Running extends StatelessWidget {
  const _Running({required this.running});

  final FaultCardRunning running;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final blue = statusToneColor(
      Theme.of(context).colorScheme,
      StatusTone.info,
      surface: room.slab,
    );
    final progress = running.progress;
    return Semantics(
      liveRegion: true,
      label: running.text,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(running.text, style: AppType.label.copyWith(color: blue)),
            if (progress != null) ...[
              const SizedBox(height: AppSpacing.xs),
              ClipRSuperellipse(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: LinearProgressIndicator(
                  value: progress.clamp(0, 1).toDouble(),
                  minHeight: 4,
                  color: blue,
                  backgroundColor: room.fillTrack,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A quieter way out: an outlined button at the size of its words.
class _QuietWayOut extends StatelessWidget {
  const _QuietWayOut({required this.action});

  final FaultCardAction action;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: action.onPressed,
      child: Text(
        action.label,
        semanticsLabel: action.semanticLabel,
        maxLines: 2,
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// Why?, the service's own words, on a line of its own at the foot of the
/// card: a hairline, the whole width to tap, and the words under it once open.
class _WhyLine extends StatelessWidget {
  const _WhyLine({
    required this.why,
    required this.open,
    required this.onToggle,
  });

  final String why;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.l),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: room.hair)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: open,
              label: open ? 'Hide why' : 'Why?',
              excludeSemantics: true,
              onTap: onToggle,
              child: InkWell(
                onTap: onToggle,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Why?',
                          style: AppType.label.copyWith(
                            color: room.inkSecondary,
                          ),
                        ),
                      ),
                      Icon(
                        open
                            ? Symbols.expand_less_rounded
                            : Symbols.expand_more_rounded,
                        size: DesignTokens.sizeIconS,
                        color: room.inkSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (open)
              Text(why, style: AppType.meta.copyWith(color: room.inkSecondary)),
          ],
        ),
      ),
    );
  }
}

/// The facts a fault stands on, side by side in cells on a quiet fill, a
/// label over its value: `Pool` · `Healthy`, `Last scrub` · `Tue 29 Sep`,
/// `ZFS errors` · `8`. Three a row; a fourth starts another.
class FaultEvidence extends StatelessWidget {
  const FaultEvidence({super.key, required this.facts});

  final List<FaultFact> facts;

  static const int _perRow = 3;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final rows = [
      for (var start = 0; start < facts.length; start += _perRow)
        facts.skip(start).take(_perRow).toList(),
    ];
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: room.fillQuiet,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          side: BorderSide(color: room.hair),
        ),
      ),
      child: Column(
        children: [
          for (final (index, row) in rows.indexed)
            DecoratedBox(
              decoration: BoxDecoration(
                border: index == 0
                    ? null
                    : Border(top: BorderSide(color: room.hair)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _perRow; i++)
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: i == 0
                                ? null
                                : Border(left: BorderSide(color: room.hair)),
                          ),
                          child: i < row.length
                              ? _FactCell(fact: row[i])
                              : const SizedBox.shrink(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FactCell extends StatelessWidget {
  const _FactCell({required this.fact});

  final FaultFact fact;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tone = fact.tone;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.row,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fact.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.caption.copyWith(color: room.inkTertiary),
          ),
          const SizedBox(height: AppSpacing.x2s),
          Row(
            children: [
              if (tone != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: statusToneColor(scheme, tone, surface: room.slab),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: AppSpacing.s),
              ],
              Flexible(
                child: Text(
                  fact.value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.label.tabular.copyWith(color: room.ink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
