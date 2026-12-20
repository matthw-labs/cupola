import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/release_utils.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/status_badge.dart';

/// Semantic tone of a release row.
///
/// Drives the verdict line and the grab button: green = the \*Arr will accept
/// it, blue = it has reservations, neutral = it refuses.
///
/// Neutral, not amber (17/11): amber is a fault, and a release the decision
/// engine refused is the engine working: the \*Arr read the release, applied
/// the profile and said no. A search where every release is refused used to
/// paint the whole sheet amber four times a row (rail, border, pill, grab),
/// an alarm over the profile doing its job. Never red either: nothing here is
/// unreachable.
enum ReleaseStatusTone {
  approved(StatusTone.success, 'Approved'),
  pending(StatusTone.info, 'Not approved'),
  rejected(StatusTone.neutral, 'Rejected');

  final StatusTone tone;
  final String label;
  const ReleaseStatusTone(this.tone, this.label);

  /// The painted colour, walked against [colorScheme]'s surface.
  Color color(ColorScheme colorScheme) => statusToneColor(colorScheme, tone);
}

/// The ground every label, chip and glyph inside a release row is measured
/// against: the row's own card, which [ReleaseListItem] fills with
/// `surfaceContainerHigh`. Measuring against the scaffold instead passes inks
/// that fail on the card in dark theme, where the card is the lighter of the
/// two.
Color _releaseRowGround(ColorScheme colorScheme) =>
    colorScheme.surfaceContainerHigh;

/// Resolves the [ReleaseStatusTone] for a raw release map.
///
/// Shares [releaseIsApproved] with the filter chip and the summary count so all
/// three agree on what "approved" means.
ReleaseStatusTone releaseStatusTone(dynamic release) {
  if (releaseIsRejected(release)) return ReleaseStatusTone.rejected;
  if (releaseIsApproved(release)) return ReleaseStatusTone.approved;
  return ReleaseStatusTone.pending;
}

/// A single release row in the Interactive Search sheet.
///
/// Collapsed, the row reads top-down: the quality and its custom-format score,
/// the release name in mono, the facts a choice is made on (size, seeders,
/// age, indexer) on one line, then the verdict: the first reason it was
/// refused, or that it is approved. No rail and no tinted border: the grab is
/// the one control that changes with the verdict, filled in ink only for an
/// approved release. Tapping anywhere expands it to reveal the full name (with
/// copy), the custom formats breakdown and every rejection reason.
class ReleaseListItem extends StatefulWidget {
  final dynamic release;

  /// Null while another row's grab is in flight, which disables this row's grab
  /// affordance so only one download can be started at a time.
  final VoidCallback? onGrab;

  /// Shows a spinner in place of the grab affordance while *this* row's grab is
  /// in flight, and blocks repeated taps.
  final bool isGrabbing;

  /// Whether the protocol is said on the row: only when the list mixes
  /// torrents and Usenet, since a fact every row shares tells nothing.
  final bool showProtocol;

  const ReleaseListItem({
    super.key,
    required this.release,
    required this.onGrab,
    this.isGrabbing = false,
    this.showProtocol = true,
  });

  @override
  State<ReleaseListItem> createState() => _ReleaseListItemState();
}

class _ReleaseListItemState extends State<ReleaseListItem> {
  bool _expanded = false;

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final release = widget.release;

    final tone = releaseStatusTone(release);
    final releaseTitle = release['title'] as String? ?? 'Unknown';
    final indexer = release['indexer'] as String? ?? 'Unknown';
    final sizeStr = formatReleaseSize((release['size'] as num? ?? 0).toInt());
    final seeders = (release['seeders'] as num?)?.toInt();
    final quality = release['quality']?['quality']?['name'] as String? ?? '';
    final ageStr = formatReleaseAge(
      (release['ageMinutes'] as num? ?? 0).toInt(),
    );
    final protocol = releaseProtocolOf(release);
    final score = (release['customFormatScore'] as num?)?.toInt() ?? 0;
    final reasons = releaseRejectionReasons(release);

    // One sentence for the row, its parts silenced: it was read pill by pill,
    // a quality, a protocol and a score with no title to hang them on. Grab
    // stays its own control.
    final facts = [
      if (quality.isNotEmpty) quality,
      ?protocol?.label,
      sizeStr,
      ageStr,
      indexer,
      if (protocol == ReleaseProtocol.torrent && seeders != null)
        '$seeders seeders',
      if (score != 0) 'score ${_signed(score)}',
    ].join(', ');
    final verdict = reasons.isEmpty
        ? tone.label
        : '${tone.label}: ${reasons.join('; ')}';
    final spoken = '$releaseTitle. $facts. $verdict.';

    final room = CupolaRoom.of(context);
    final ground = _releaseRowGround(colorScheme);

    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              if (quality.isNotEmpty)
                TextSpan(
                  text: quality,
                  style: AppType.row.copyWith(color: room.ink),
                ),
              if (quality.isNotEmpty && score != 0) const TextSpan(text: '  '),
              if (score != 0)
                TextSpan(
                  text: _signed(score),
                  style: AppType.meta.tabular.copyWith(
                    color: room.inkSecondary,
                  ),
                ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: AppSpacing.xs),
        // Mono and broken anywhere: a scene name is one long token, and a
        // proportional face broke it inside a word (`UH D`) at the edge.
        Text(
          breakableReleaseName(releaseTitle),
          maxLines: _expanded ? null : 2,
          overflow: _expanded ? null : TextOverflow.ellipsis,
          style: AppType.mono.copyWith(color: room.inkSecondary),
        ),
        const SizedBox(height: AppSpacing.m),
        _ReleaseMetaRow(
          indexer: indexer,
          sizeStr: sizeStr,
          ageStr: ageStr,
          seeders: seeders,
          protocol: widget.showProtocol ? protocol : null,
          isTorrent: protocol != ReleaseProtocol.usenet,
        ),
        // Open, the details list every reason: the line would say the first
        // one twice.
        if (tone != ReleaseStatusTone.pending && !_expanded) ...[
          const SizedBox(height: AppSpacing.m),
          _Verdict(
            tone: tone,
            reason: reasons.isEmpty ? null : reasons.first,
            more: reasons.length - 1,
            ground: ground,
          ),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Material(
        color: ground,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
          side: BorderSide(
            color: tone == ReleaseStatusTone.approved ? room.edge : room.hair,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _toggle,
          excludeFromSemantics: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.slabY,
              AppSpacing.xs,
              AppSpacing.slabY,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Semantics(
                        container: true,
                        button: true,
                        label: spoken,
                        hint: _expanded ? 'Hide details' : 'Show details',
                        onTap: _toggle,
                        child: ExcludeSemantics(child: words),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.m),
                    Column(
                      children: [
                        _GrabButton(
                          tone: tone,
                          busy: widget.isGrabbing,
                          onPressed: widget.onGrab,
                        ),
                        SizedBox.square(
                          dimension: kMinInteractiveDimension,
                          child: Center(
                            child: AnimatedRotation(
                              turns: _expanded ? 0.5 : 0,
                              duration: AppAnimation.durationSm,
                              curve: AppAnimation.standardCurve,
                              child: Icon(
                                Symbols.expand_more_rounded,
                                size: DesignTokens.sizeIcon,
                                color: room.inkTertiary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                AnimatedSize(
                  duration: AppAnimation.durationSm,
                  curve: AppAnimation.standardCurve,
                  alignment: Alignment.topCenter,
                  child: _expanded
                      ? Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.l),
                          child: _ReleaseDetails(
                            release: release,
                            releaseTitle: releaseTitle,
                            tone: tone,
                            score: score,
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A zero-width space after every separator of a scene name, so a line ends
/// at a dot, a dash or an underscore rather than inside a word.
String breakableReleaseName(String name) =>
    name.replaceAllMapped(RegExp(r'[._\-]'), (m) => '${m[0]}​');

/// What the \*Arr decided, under the facts: `Approved` by a green dot, or the
/// first reason it was refused, in the neutral ink by a `block` glyph, with
/// how many more there are. A pending release (no verdict yet) says nothing.
class _Verdict extends StatelessWidget {
  const _Verdict({
    required this.tone,
    required this.reason,
    required this.more,
    required this.ground,
  });

  final ReleaseStatusTone tone;
  final String? reason;
  final int more;
  final Color ground;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ink = statusToneColor(colorScheme, tone.tone, surface: ground);
    if (tone == ReleaseStatusTone.approved) {
      return Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpacing.s),
          Text(
            tone.label,
            style: AppType.meta.weight(FontWeight.w600).copyWith(color: ink),
          ),
        ],
      );
    }
    final text = [reason ?? tone.label, if (more > 0) '+$more'].join('  ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.x2s),
          child: Icon(
            Symbols.block_rounded,
            size: DesignTokens.sizeIconXs,
            color: ink,
          ),
        ),
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.meta.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}

/// The facts a release is chosen on, one line under its name: size, seeders
/// (torrents), age, indexer, and the protocol when the list mixes them.
class _ReleaseMetaRow extends StatelessWidget {
  final String indexer;
  final String sizeStr;
  final String ageStr;
  final int? seeders;
  final ReleaseProtocol? protocol;
  final bool isTorrent;

  const _ReleaseMetaRow({
    required this.indexer,
    required this.sizeStr,
    required this.ageStr,
    required this.seeders,
    required this.protocol,
    required this.isTorrent,
  });

  @override
  Widget build(BuildContext context) {
    final peerColor = _peerColor(context);

    return Wrap(
      spacing: AppSpacing.l,
      runSpacing: AppSpacing.xs,
      children: [
        InfoChip(icon: Symbols.storage_rounded, text: sizeStr),
        if (isTorrent && seeders != null)
          InfoChip(
            icon: Symbols.arrow_upward_rounded,
            text: '$seeders',
            color: peerColor,
          ),
        InfoChip(icon: Symbols.schedule_rounded, text: ageStr),
        InfoChip(icon: Symbols.dns_rounded, text: indexer),
        if (protocol case final protocol?)
          InfoChip(icon: protocol.icon, text: protocol.label),
      ],
    );
  }

  /// Torrents with no seeders will never finish. Call that out in colour.
  ///
  /// Amber rather than red: a swarm with nobody in it is a property of the
  /// release, and the indexer answered perfectly well to tell us so.
  Color? _peerColor(BuildContext context) {
    if (!isTorrent || seeders == null) return null;
    final colorScheme = Theme.of(context).colorScheme;
    final ground = _releaseRowGround(colorScheme);
    final tone = switch (seeders!) {
      0 => StatusTone.warning,
      < 5 => StatusTone.info,
      _ => StatusTone.success,
    };
    return statusToneColor(colorScheme, tone, surface: ground);
  }
}

/// Expanded content: full title, custom formats and rejection reasons.
class _ReleaseDetails extends StatelessWidget {
  final dynamic release;
  final String releaseTitle;
  final ReleaseStatusTone tone;
  final int score;

  const _ReleaseDetails({
    required this.release,
    required this.releaseTitle,
    required this.tone,
    required this.score,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final customFormats =
        release['customFormats'] as List<dynamic>? ?? const [];
    final rejections = releaseRejectionReasons(release);
    // Neutral, as the refusal itself is: the *Arr read the release, applied
    // the profile and said why not. The reasons read as text, with a `block`
    // glyph so the list is not told apart by colour alone.
    final rejectionInk = statusToneColor(colorScheme, StatusTone.neutral);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.l),
        Divider(
          height: 1,
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
        const SizedBox(height: AppSpacing.l),

        // The name is already whole above, once the row is open: what is
        // left of it here is the copy.
        Tooltip(
          message: 'Copy release name',
          excludeFromSemantics: true,
          child: TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: releaseTitle));
              if (context.mounted) {
                SnackBarHelper.info(context, 'Copied');
              }
            },
            style: TextButton.styleFrom(
              foregroundColor: CupolaRoom.of(context).inkSecondary,
              minimumSize: const Size(44, 44),
              visualDensity: VisualDensity.standard,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
            ),
            icon: const Icon(
              Symbols.content_copy_rounded,
              size: DesignTokens.sizeIconS,
            ),
            label: const Text('Copy name', semanticsLabel: 'Copy release name'),
          ),
        ),

        if (customFormats.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.m),
          _SectionHeader(title: 'Custom formats', score: score),
          const SizedBox(height: AppSpacing.m),
          Wrap(
            spacing: AppSpacing.m,
            runSpacing: AppSpacing.m,
            children: customFormats.map<Widget>((cf) {
              return CustomFormatChip(
                name: cf['name'] as String? ?? 'Unknown',
                score: (cf['score'] as num?)?.toInt() ?? 0,
              );
            }).toList(),
          ),
        ],

        if (rejections.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.l),
          const _SectionHeader(title: 'Rejection reasons'),
          const SizedBox(height: AppSpacing.xs),
          ...rejections.map(
            (reason) => Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.x2s),
                    child: Icon(
                      Symbols.block_rounded,
                      size: DesignTokens.sizeIconXs,
                      color: rejectionInk,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.m),
                  Expanded(
                    child: Text(
                      reason,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: rejectionInk,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],

        if (customFormats.isEmpty && rejections.isEmpty) ...[
          const SizedBox(height: AppSpacing.m),
          Text(
            'No custom format data available',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// Circular grab affordance with an inline busy state.
///
/// Filled in ink for an approved release, the one bright control of the
/// list; a quiet disc with a hairline for every other, which still grabs
/// (behind the rejected release's confirmation).
class _GrabButton extends StatelessWidget {
  final ReleaseStatusTone tone;
  final bool busy;

  /// Null while any grab is in flight, which renders the button disabled.
  final VoidCallback? onPressed;

  const _GrabButton({
    required this.tone,
    required this.busy,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final room = CupolaRoom.of(context);
    final approved = tone == ReleaseStatusTone.approved;
    final enabled = onPressed != null;
    final fill = approved && enabled ? colorScheme.primary : room.fillQuiet;
    final ink = approved && enabled
        ? colorScheme.onPrimary
        : enabled
        ? room.ink
        : room.inkDisabled;
    // The slot is the 48dp tap target (Android's floor, above iOS's 44pt);
    // the disc inside it stays 40. A tight 40 box used to clamp the target to
    // the disc, and `Center` is what lets the button pad itself back out.
    return SizedBox.square(
      dimension: kMinInteractiveDimension,
      child: busy
          ? Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: room.ink,
                ),
              ),
            )
          : Center(
              child: IconButton(
                icon: const Icon(
                  Symbols.download_rounded,
                  size: DesignTokens.sizeIcon,
                ),
                color: ink,
                disabledColor: ink,
                onPressed: onPressed,
                tooltip: !enabled
                    ? 'Another download is starting'
                    : tone == ReleaseStatusTone.rejected
                    ? 'Grab rejected release'
                    : 'Grab release',
                style: IconButton.styleFrom(
                  backgroundColor: fill,
                  disabledBackgroundColor: fill,
                  shape: CircleBorder(
                    side: approved && enabled
                        ? BorderSide.none
                        : BorderSide(color: room.edge),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Section label inside the expanded details, with an optional score badge.
class _SectionHeader extends StatelessWidget {
  final String title;
  final int? score;

  const _SectionHeader({required this.title, this.score});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Row(
      children: [
        Text(
          title,
          // Not `AppTheme.eyebrow`: this repeats inside every expanded release
          // card (and twice in one when a release is both scored and
          // rejected), so it is a dense label, not a region kicker, and
          // therefore sentence case, since the eyebrow is the one uppercase
          // voice.
          style: theme.textTheme.labelSmall!
              .weight(FontWeight.w600)
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        if (score != null) ...[
          const Spacer(),
          _Pill(
            label: 'Score: ${_signed(score!)}',
            color: statusToneFill(colorScheme, scoreTone(score!)),
          ),
        ],
      ],
    );
  }
}

/// The tone of a custom-format score: green when the profile rewards it,
/// neutral when it penalises it.
///
/// Not red. A negative score is the quality profile doing its job: the *Arr
/// weighed the format and marked it down, and red is reserved for a service
/// that did not answer. The minus sign carries the direction in words, so the
/// colour is not the only signal. Zero counts as positive, which is how the
/// chips always read it.
StatusTone scoreTone(int score) =>
    score >= 0 ? StatusTone.success : StatusTone.neutral;

/// Chip showing a custom format name with its score.
class CustomFormatChip extends StatelessWidget {
  final String name;
  final int score;

  const CustomFormatChip({super.key, required this.name, required this.score});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tone = scoreTone(score);
    final color = statusToneFill(colorScheme, tone);
    // The wash keeps the tone's byte; the score is measured against it.
    final ink = statusToneColor(
      colorScheme,
      tone,
      surface: _releaseRowGround(colorScheme),
      tintAlpha: 0.12,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.xs,
      ),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: 0.12),
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusPill,
          side: BorderSide(color: color.withValues(alpha: 0.28)),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            _signed(score),
            style: theme.textTheme.labelSmall!
                .weight(FontWeight.w600)
                .tabular
                .copyWith(color: ink),
          ),
        ],
      ),
    );
  }
}

/// Small chip displaying an icon with text, used for metadata display.
class InfoChip extends StatelessWidget {
  final IconData icon;
  final String text;

  /// Optional semantic tint (e.g. peer health). Defaults to the variant tone.
  final Color? color;

  const InfoChip({
    super.key,
    required this.icon,
    required this.text,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final effective = color ?? theme.colorScheme.onSurfaceVariant;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: DesignTokens.sizeIconXxs, color: effective),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // Every caller feeds this a size, an age or a seed/peer pair, and
            // the chips line up in a column down the release list.
            style: theme.textTheme.labelSmall!.tabular.copyWith(
              color: effective,
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact tinted label: the score beside the custom formats' header.
///
/// [color] is the tone's byte and paints the wash; the label is that tone
/// walked against the wash over the row's card, so it reads at AA in both
/// themes.
class _Pill extends StatelessWidget {
  final String label;
  final Color color;

  const _Pill({required this.label, required this.color});

  static const double _tintAlpha = 0.10;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = ServiceTheme.onTint(
      color,
      surface: _releaseRowGround(theme.colorScheme),
      tintAlpha: _tintAlpha,
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.x2s,
      ),
      decoration: ShapeDecoration(
        color: color.withValues(alpha: _tintAlpha),
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusChip,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall!
            .weight(FontWeight.w600)
            .copyWith(color: ink),
      ),
    );
  }
}

String _signed(int score) => score >= 0 ? '+$score' : '$score';
