import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/bazarr/domain/models/bazarr_models.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_paged_list.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_provider.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

enum _BazarrWantedTabKind { episodes, movies }

class BazarrWantedScreen extends ConsumerStatefulWidget {
  /// Whether to draw this screen's own app bar.
  ///
  /// False inside the tab shell, where `ServiceHomeScreen` draws the service
  /// band and `ServiceTabScaffold` the tab bar above it: a third bar of its own
  /// would put two titles and two back chevrons in one corner.
  final bool showAppBar;

  /// Room those two glass bands take above this page, since they float over it
  /// rather than pushing it down.
  final double topPadding;

  const BazarrWantedScreen({
    super.key,
    this.showAppBar = true,
    this.topPadding = 0,
  });

  @override
  ConsumerState<BazarrWantedScreen> createState() => _BazarrWantedScreenState();
}

class _BazarrWantedScreenState extends ConsumerState<BazarrWantedScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(currentSettingsProvider);
    final isConfigured = settings.isServiceConfigured(ServiceKey.bazarr);

    // Built once and placed in one of two positions. Episodes and Movies are
    // two halves of ONE entry on Bazarr's bar (Wanted), so unlike the library
    // this inner bar survives the tab model; what changes is where it hangs.
    final tabBar = TabBar(
      controller: _tabController,
      unselectedLabelColor: Theme.of(context).colorScheme.onSurfaceVariant,
      labelStyle: Theme.of(
        context,
      ).textTheme.titleSmall!.weight(FontWeight.w600),
      tabs: const [
        Tab(text: 'Episodes'),
        Tab(text: 'Movies'),
      ],
    );

    return Scaffold(
      appBar: widget.showAppBar
          ? _BazarrDetailAppBar(
              title: 'Wanted subtitles',
              backRoute: ServiceRoutes.bazarr,
              bottom: tabBar,
            )
          : null,
      body: isConfigured
          ? Column(
              children: [
                // Hosted, the app bar is gone but the inner bar must not go
                // with it: it moves into the body and clears the host's two
                // floating bands itself. Left in the app bar it would simply
                // disappear; left at the top of the body it would sit frosted
                // under the service tab bar.
                if (!widget.showAppBar) ...[
                  SizedBox(
                    height:
                        widget.topPadding + MediaQuery.paddingOf(context).top,
                  ),
                  tabBar,
                ],
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: const [
                      _BazarrWantedTab(kind: _BazarrWantedTabKind.episodes),
                      _BazarrWantedTab(kind: _BazarrWantedTabKind.movies),
                    ],
                  ),
                ),
              ],
            )
          // The shared placeholder, not a private copy. A deep link into Wanted
          // with Bazarr unconfigured used to render a bare sentence with no
          // icon, no button and no route: the dead end the dashboard's own
          // copy of this state was replaced to stop being.
          : NotConfiguredPlaceholder.forService(ServiceKey.bazarr),
    );
  }
}

class _BazarrWantedTab extends ConsumerStatefulWidget {
  const _BazarrWantedTab({required this.kind});

  final _BazarrWantedTabKind kind;

  @override
  ConsumerState<_BazarrWantedTab> createState() => _BazarrWantedTabState();
}

class _BazarrWantedTabState extends ConsumerState<_BazarrWantedTab>
    with BazarrPagedList<_BazarrWantedTab, BazarrWantedItem> {
  @override
  int get pageSize => 20;

  @override
  String get listName =>
      widget.kind == _BazarrWantedTabKind.episodes ? 'episodes' : 'movies';

  @override
  Future<BazarrListPage<BazarrWantedItem>> fetchPage(int start) async {
    final service = ref.read(bazarrServiceProvider);
    final page = widget.kind == _BazarrWantedTabKind.episodes
        ? await service.getWantedEpisodes(start: start, length: pageSize)
        : await service.getWantedMovies(start: start, length: pageSize);
    return (items: page.data, total: page.total);
  }

  @override
  Widget build(BuildContext context) {
    startOverWithConnection();

    if (initialLoading) {
      return const _BazarrWantedShimmerList();
    }

    if (error != null && items.isEmpty) {
      return AppErrorState(
        key: ValueKey(errorKey),
        error: error!,
        serviceName: ServiceKey.bazarr.title,
        service: ServiceKey.bazarr,
        onRetry: loadInitial,
      );
    }

    if (items.isEmpty) {
      // Scrollable, so a pull can look again.
      return RefreshIndicator(
        onRefresh: loadInitial,
        child: const AppScrollablePage(
          child: _BazarrWantedEmpty(
            label: 'No wanted subtitles. Everything is covered.',
          ),
        ),
      );
    }

    // A failed pull reads at the top; a failed page reads at the foot, where
    // the user was when it failed.
    final hasMore = hasMorePages;
    final headerError = error != null && !errorOnMore;
    final footerError = error != null && errorOnMore;
    final header = headerError ? 1 : 0;
    return RefreshIndicator(
      onRefresh: loadInitial,
      child: ListView.separated(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter + ServiceTabWell.insetOf(context),
          vertical: AppSpacing.l,
        ),
        itemCount: header + items.length + (hasMore || footerError ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.m),
        itemBuilder: (context, index) {
          // The rows stay up under the line: a failed pull or page says so
          // rather than leaving the list to look current.
          if (headerError && index == 0) return failureLine();
          final rowIndex = index - header;
          if (rowIndex >= items.length) {
            if (footerError) return failureLine();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
              child: Center(
                child: loadingMore
                    ? const CircularProgressIndicator(strokeWidth: 2.4)
                    : Text(
                        'Pull up to load more',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
              ),
            );
          }
          return _BazarrWantedRow(item: items[rowIndex]);
        },
      ),
    );
  }
}

class _BazarrWantedRow extends StatelessWidget {
  const _BazarrWantedRow({required this.item});

  final BazarrWantedItem item;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isMovie = item.radarrId != null;
    final title = isMovie ? item.title : item.seriesTitle;
    final subtitle = _rowSubtitle(item, isMovie);
    final langCodes = item.missingLanguages
        .map((l) => l.code2 ?? l.name)
        .join(', ')
        .toUpperCase();

    return Material(
      color: colorScheme.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: AppRadius.borderRadiusControl,
      ),
      child: InkWell(
        customBorder: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        onTap: () => _openDetail(context, item),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.l),
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusControl,
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: ShapeDecoration(
                  color: colorScheme.surfaceContainerHighest,
                  shape: RoundedSuperellipseBorder(
                    borderRadius: AppRadius.borderRadiusChip,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  isMovie ? '🎬' : '📺',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title ?? 'Unknown',
                      style: Theme.of(
                        context,
                      ).textTheme.titleSmall!.weight(FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.m,
                  vertical: AppSpacing.xs,
                ),
                decoration: ShapeDecoration(
                  color: ServiceKey.bazarr.accent.withValues(alpha: 0.12),
                  shape: RoundedSuperellipseBorder(
                    borderRadius: AppRadius.borderRadiusChip,
                  ),
                ),
                child: Text(
                  langCodes.isNotEmpty ? langCodes : 'Wanted',
                  style: Theme.of(context).textTheme.labelSmall!
                      .weight(FontWeight.w600)
                      .copyWith(color: Theme.of(context).colorScheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _rowSubtitle(BazarrWantedItem item, bool isMovie) {
    if (isMovie) return item.sceneName;
    final parts = <String>[];
    if (item.episodeCode != null) parts.add(item.episodeCode!);
    if (item.episodeTitle != null) parts.add(item.episodeTitle!);
    return parts.isNotEmpty ? parts.join(dotSeparator) : null;
  }

  void _openDetail(BuildContext context, BazarrWantedItem item) {
    if (item.radarrId != null) {
      context.push(ServiceRoutes.bazarrMovie(item.radarrId!), extra: item);
    } else if (item.sonarrSeriesId != null) {
      context.push(
        ServiceRoutes.bazarrSeries(item.sonarrSeriesId!),
        extra: item,
      );
    }
  }
}

class _BazarrWantedShimmerList extends StatelessWidget {
  const _BazarrWantedShimmerList();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter + ServiceTabWell.insetOf(context),
        vertical: AppSpacing.l,
      ),
      itemCount: 6,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.m),
      itemBuilder: (_, _) => ShimmerPlaceholder(
        height: 64,
        borderRadius: AppRadius.borderRadiusControl,
      ),
    );
  }
}

class _BazarrWantedEmpty extends StatelessWidget {
  const _BazarrWantedEmpty({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.x2l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Symbols.check_circle_rounded,
              opticalSize: DesignTokens.sizeIconXl,
              size: DesignTokens.sizeIconXl,
              color: statusToneColor(colorScheme, StatusTone.success),
            ),
            const SizedBox(height: AppSpacing.l),
            Text(
              label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BazarrDetailAppBar extends StatelessWidget
    implements PreferredSizeWidget {
  const _BazarrDetailAppBar({
    required this.title,
    required this.backRoute,
    this.bottom,
  });

  final String title;
  final String backRoute;
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize {
    final extra = bottom?.preferredSize.height ?? 0;
    return Size.fromHeight(kToolbarHeight + extra);
  }

  @override
  Widget build(BuildContext context) {
    return GlassAppBar(
      leading: CupolaBackButton(
        onPressed: () => RouteUtils.popOrGo(context, backRoute),
      ),
      title: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium!.weight(FontWeight.w600),
      ),
      bottom: bottom,
    );
  }
}
