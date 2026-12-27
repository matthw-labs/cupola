import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/prowlarr/domain/models/prowlarr_models.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// A single indexer row shared by the dashboard preview and the library list.
///
/// Three variants, one layout:
/// - [ProwlarrIndexerTile.preview] is static (dashboard).
/// - [ProwlarrIndexerTile.navigable] opens the detail screen and offers a
///   long-press action menu.
/// - [ProwlarrIndexerTile.selectable] replaces the status dot with a checkbox
///   for the library's bulk-edit mode.
class ProwlarrIndexerTile extends StatelessWidget {
  const ProwlarrIndexerTile.preview({
    super.key,
    required this.indexer,
    required this.failing,
    this.tagLabels = const [],
  }) : onTap = null,
       onLongPress = null,
       selected = null;

  const ProwlarrIndexerTile.navigable({
    super.key,
    required this.indexer,
    required this.failing,
    required this.onTap,
    this.onLongPress,
    this.tagLabels = const [],
  }) : selected = null;

  const ProwlarrIndexerTile.selectable({
    super.key,
    required this.indexer,
    required this.failing,
    required bool this.selected,
    required VoidCallback this.onTap,
    this.tagLabels = const [],
  }) : onLongPress = null;

  final ProwlarrIndexer indexer;
  final bool failing;
  final List<String> tagLabels;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Non-null only in the selectable variant.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // A failing indexer is the canonical amber fault of this app: Prowlarr
    // answered and told us which of its indexers did not. Red would claim
    // Prowlarr itself is unreachable.
    final statusColor = failing
        ? statusToneColor(colorScheme, StatusTone.warning)
        : indexer.enable
        ? statusToneColor(colorScheme, StatusTone.success)
        : colorScheme.onSurfaceVariant;
    final subtitleParts = <String>[
      if (indexer.protocol != null) indexer.protocol!,
      if (indexer.privacy != null) indexer.privacy!,
      if (indexer.language != null) indexer.language!,
      if (indexer.priority != null) 'priority ${indexer.priority}',
    ];

    final content = Container(
      padding: const EdgeInsets.all(AppSpacing.l),
      decoration: ShapeDecoration(
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
          side: BorderSide(
            color: selected == true
                ? ServiceKey.prowlarr.accent.withValues(alpha: 0.6)
                : colorScheme.outlineVariant,
          ),
        ),
      ),
      child: Row(
        children: [
          if (selected == null)
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: statusColor,
                shape: BoxShape.circle,
              ),
            )
          else
            Icon(
              selected!
                  ? Symbols.check_box_rounded
                  : Symbols.check_box_outline_blank_rounded,
              size: DesignTokens.sizeIcon,
              color: selected!
                  ? colorScheme.onSurface
                  : colorScheme.onSurfaceVariant,
            ),
          const SizedBox(width: AppSpacing.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  indexer.name ?? 'Unknown indexer',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall!.weight(FontWeight.w600),
                  maxLines: TextScaleMetrics.linesFor(context),
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitleParts.isNotEmpty)
                  Text(
                    subtitleParts.join(dotSeparator),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: TextScaleMetrics.linesFor(context),
                    overflow: TextOverflow.ellipsis,
                  ),
                if (tagLabels.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      tagLabels.join(dotSeparator),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                      maxLines: TextScaleMetrics.linesFor(context),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.l),
          if (!indexer.enable && selected == null)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.m),
              child: Icon(
                Symbols.pause_circle_rounded,
                size: DesignTokens.sizeIconS,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.m,
              vertical: AppSpacing.xs,
            ),
            // Neutral: the badge says "Torrent" or "Usenet" in words, so a
            // hue per protocol (two services' accents, once) told nothing the
            // word did not.
            decoration: ShapeDecoration(
              color: CupolaRoom.of(context).fillControl,
              shape: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusChip,
              ),
            ),
            child: Text(
              // Sentence case: a dense per-row badge, and the eyebrow is the
              // only voice that uppercases.
              capitalizeFirst(indexer.protocol ?? '?'),
              style: Theme.of(context).textTheme.labelSmall!
                  .weight(FontWeight.w600)
                  .copyWith(color: colorScheme.onSurface),
            ),
          ),
          if (onTap != null && selected == null) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(
              Symbols.chevron_right_rounded,
              size: DesignTokens.sizeIcon,
              color: colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Material(
        color: selected == true
            ? ServiceKey.prowlarr.accent.withValues(alpha: 0.08)
            : colorScheme.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        child: onTap == null
            ? content
            : Semantics(
                container: true,
                button: true,
                selected: selected,
                label: joinSpokenParts([
                  indexer.name ?? 'Unknown indexer',
                  // The dot's word: its colour is all the eye gets.
                  failing
                      ? 'failing'
                      : indexer.enable
                      ? 'enabled'
                      : 'disabled',
                  ...subtitleParts,
                  ...tagLabels,
                ]),
                onTap: onTap,
                onLongPress: onLongPress,
                excludeSemantics: true,
                child: InkWell(
                  onTap: onTap,
                  onLongPress: onLongPress,
                  customBorder: RoundedSuperellipseBorder(
                    borderRadius: AppRadius.borderRadiusControl,
                  ),
                  child: content,
                ),
              ),
      ),
    );
  }
}
