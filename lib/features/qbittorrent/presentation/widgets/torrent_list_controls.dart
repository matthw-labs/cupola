import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';

const List<TorrentFilter> kTorrentStatusFilters = [
  TorrentFilter.all,
  TorrentFilter.downloading,
  TorrentFilter.seeding,
  TorrentFilter.completed,
  TorrentFilter.paused,
  TorrentFilter.queued,
];

String torrentFilterLabel(TorrentFilter filter) {
  switch (filter) {
    case TorrentFilter.all:
      return 'All';
    case TorrentFilter.downloading:
      return 'Downloading';
    case TorrentFilter.seeding:
      return 'Seeding';
    case TorrentFilter.completed:
      return 'Completed';
    case TorrentFilter.paused:
      return StateWord.stopped.label;
    case TorrentFilter.queued:
      return 'Queued';
  }
}

class TorrentFilterChipsRow extends ConsumerWidget {
  const TorrentFilterChipsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedFilter = ref.watch(torrentFilterProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // Monochrome: the selected filter is the primary ink on its own wash.
    final accent = colorScheme.onSurface;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          for (var i = 0; i < kTorrentStatusFilters.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.s),
            _FilterChip(
              label: torrentFilterLabel(kTorrentStatusFilters[i]),
              active: kTorrentStatusFilters[i] == selectedFilter,
              accent: accent,
              colorScheme: colorScheme,
              textTheme: textTheme,
              onTap: () {
                ref.read(torrentFilterProvider.notifier).state =
                    kTorrentStatusFilters[i];
              },
            ),
          ],
        ],
      ),
    );
  }
}

class TorrentFilterPillsRow extends ConsumerWidget {
  const TorrentFilterPillsRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(availableCategoriesProvider);
    final tags = ref.watch(availableTagsProvider);
    final trackers = ref.watch(availableTrackersProvider);
    final selectedCategory = ref.watch(torrentCategoryFilterProvider);
    final selectedTag = ref.watch(torrentTagFilterProvider);
    final selectedTracker = ref.watch(torrentTrackerFilterProvider);

    final hasAnyOptions =
        categories.isNotEmpty || tags.isNotEmpty || trackers.isNotEmpty;

    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // Monochrome: an active filter or sort is the primary ink, never the
    // service's colour.
    final accent = colorScheme.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Text(
            'Filter',
            style: textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: AppSpacing.m),
          Expanded(
            child: hasAnyOptions
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _FilterPill(
                          label: 'Categories',
                          selectedLabel: selectedCategory,
                          options: categories,
                          accent: accent,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          onSelected: (value) {
                            ref
                                    .read(
                                      torrentCategoryFilterProvider.notifier,
                                    )
                                    .state =
                                value;
                          },
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        _FilterPill(
                          label: 'Tags',
                          selectedLabel: selectedTag,
                          options: tags,
                          accent: accent,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          onSelected: (value) {
                            ref.read(torrentTagFilterProvider.notifier).state =
                                value;
                          },
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        _FilterPill(
                          label: 'Trackers',
                          selectedLabel: selectedTracker,
                          options: trackers,
                          accent: accent,
                          colorScheme: colorScheme,
                          textTheme: textTheme,
                          onSelected: (value) {
                            ref
                                    .read(torrentTrackerFilterProvider.notifier)
                                    .state =
                                value;
                          },
                        ),
                      ],
                    ),
                  )
                : Text(
                    '—',
                    style: textTheme.labelSmall?.copyWith(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final Color accent;
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.active,
    required this.accent,
    required this.colorScheme,
    required this.textTheme,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusPill,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.l,
              vertical: AppSpacing.xs,
            ),
            decoration: ShapeDecoration(
              color: active
                  ? accent.withValues(alpha: 0.15)
                  : colorScheme.surfaceContainer,
              shape: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusPill,
                side: BorderSide(
                  color: active ? accent : colorScheme.outlineVariant,
                ),
              ),
            ),
            child: Text(
              label,
              style: textTheme.labelSmall!
                  .weight(FontWeight.w600)
                  .copyWith(
                    color: active ? accent : colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final String? selectedLabel;
  final List<String> options;
  final Color accent;
  final ColorScheme colorScheme;
  final TextTheme textTheme;
  final ValueChanged<String?> onSelected;

  const _FilterPill({
    required this.label,
    required this.selectedLabel,
    required this.options,
    required this.accent,
    required this.colorScheme,
    required this.textTheme,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final active = selectedLabel != null;
    final displayLabel = selectedLabel ?? label;

    if (options.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.l,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          label,
          style: textTheme.labelSmall!
              .weight(FontWeight.w400)
              .copyWith(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
              ),
        ),
      );
    }

    return PopupMenuButton<String>(
      offset: const Offset(0, 36),
      padding: EdgeInsets.zero,
      onSelected: (value) => onSelected(value.isEmpty ? null : value),
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          value: '',
          child: Text(
            'All',
            style: textTheme.bodySmall!.weight(
              selectedLabel == null ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
        ...options.map(
          (o) => PopupMenuItem<String>(
            value: o,
            child: Text(
              o,
              style: textTheme.bodySmall!.weight(
                o == selectedLabel ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ],
      child: Material(
        type: MaterialType.transparency,
        clipBehavior: Clip.hardEdge,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        child: InkWell(
          onTap: null,
          customBorder: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.l,
              vertical: AppSpacing.xs,
            ),
            decoration: ShapeDecoration(
              color: active
                  ? accent.withValues(alpha: 0.12)
                  : colorScheme.surfaceContainer,
              shape: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusControl,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayLabel,
                  style: textTheme.labelSmall!
                      .weight(active ? FontWeight.w600 : FontWeight.w500)
                      .copyWith(
                        color: active ? accent : colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(width: AppSpacing.x2s),
                Icon(
                  Symbols.expand_more_rounded,
                  size: DesignTokens.sizeIconXxs,
                  color: active ? accent : colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
