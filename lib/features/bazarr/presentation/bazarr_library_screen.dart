import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/route_utils.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/cupola_back_button.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/not_configured_placeholder.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/features/bazarr/domain/models/bazarr_models.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_paged_list.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Which half of Bazarr's library a page lists.
///
/// Public since the tab model: Series and Movies are two entries on Bazarr's
/// own bar now, so the choice is made by the router rather than by a
/// `TabController` inside this file.
enum BazarrLibraryKind {
  series('Series'),
  movies('Movies');

  const BazarrLibraryKind(this.label);

  /// The word the app bar prints when this page draws one of its own.
  final String label;
}

/// One half of the Bazarr library: every series, or every film.
///
/// **It used to be both**, under a two-tab `TabBar` of its own at
/// `/dashboard/bazarr/library`. Bazarr's bar draws Series and Movies as
/// separate destinations (decision 22), so that inner bar became a second
/// row of tabs directly under the service's own: two bars answering the same
/// question. The split is what removes it; `library` still resolves, as a
/// redirect onto Series.
///
/// Named constructors rather than a `kind:` argument or a boolean, following
/// `lib/core/widgets/AGENTS.md`: a call site says which half it wants in the
/// constructor name, and there is no third value to handle.
class BazarrLibraryScreen extends ConsumerWidget {
  /// The series half: Bazarr's Series tab.
  const BazarrLibraryScreen.series({
    super.key,
    this.showAppBar = true,
    this.topPadding = 0,
  }) : kind = BazarrLibraryKind.series;

  /// The film half: Bazarr's Movies tab.
  const BazarrLibraryScreen.movies({
    super.key,
    this.showAppBar = true,
    this.topPadding = 0,
  }) : kind = BazarrLibraryKind.movies;

  final BazarrLibraryKind kind;

  /// Whether to draw this screen's own app bar.
  ///
  /// False inside the tab shell, where `ServiceHomeScreen` draws the service
  /// band and `ServiceTabScaffold` the tab bar above it: a third bar of its own
  /// would put two titles and two back chevrons in one corner.
  final bool showAppBar;

  /// Room those two glass bands take above this page, since they float over it
  /// rather than pushing it down.
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    final isConfigured = settings.isServiceConfigured(ServiceKey.bazarr);

    return Scaffold(
      appBar: showAppBar
          ? GlassAppBar(
              leading: CupolaBackButton(
                onPressed: () =>
                    RouteUtils.popOrGo(context, ServiceRoutes.bazarr),
              ),
              title: Text(kind.label),
            )
          : null,
      body: isConfigured
          // Keyed by kind so the two halves cannot share one list state: they
          // are separate branches of the service shell and each keeps its own
          // scroll offset and its own page cursor.
          ? _BazarrLibraryTab(
              key: ValueKey(kind),
              kind: kind,
              topPadding: topPadding,
            )
          : NotConfiguredPlaceholder.forService(ServiceKey.bazarr),
    );
  }
}

class _BazarrLibraryTab extends ConsumerStatefulWidget {
  const _BazarrLibraryTab({super.key, required this.kind, this.topPadding = 0});

  final BazarrLibraryKind kind;

  /// Folded into the list's own padding rather than wrapped around it: the
  /// host's bands float over this page, so the list has to scroll *under* them
  /// and only its first row needs the clearance.
  final double topPadding;

  @override
  ConsumerState<_BazarrLibraryTab> createState() => _BazarrLibraryTabState();
}

class _BazarrLibraryTabState extends ConsumerState<_BazarrLibraryTab>
    with BazarrPagedList<_BazarrLibraryTab, _BazarrLibraryEntry> {
  @override
  int get pageSize => 50;

  @override
  String get listName =>
      widget.kind == BazarrLibraryKind.series ? 'series' : 'movies';

  @override
  Future<BazarrListPage<_BazarrLibraryEntry>> fetchPage(int start) async {
    final service = ref.read(bazarrServiceProvider);
    final page = widget.kind == BazarrLibraryKind.series
        ? await service.getSeries(start: start, length: pageSize)
        : await service.getMovies(start: start, length: pageSize);
    return (
      items: page.data.map(_BazarrLibraryEntry.from).toList(),
      total: page.total,
    );
  }

  @override
  Widget build(BuildContext context) {
    startOverWithConnection();

    if (initialLoading) {
      return ListView.separated(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.l + widget.topPadding + MediaQuery.paddingOf(context).top,
          AppSpacing.gutter,
          AppSpacing.l,
        ),
        itemCount: 8,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.m),
        itemBuilder: (_, _) => ShimmerPlaceholder(
          height: 64,
          borderRadius: AppRadius.borderRadiusControl,
        ),
      );
    }

    if (error != null && items.isEmpty) {
      // The classified leaf, never "Failed to load library" in red for a
      // refused key.
      return AppErrorState(
        key: ValueKey(errorKey),
        error: error!,
        serviceName: ServiceKey.bazarr.title,
        service: ServiceKey.bazarr,
        onRetry: loadInitial,
      );
    }

    if (items.isEmpty) {
      // Scrollable, so a pull can look again: the titles a fresh library
      // gets arrive server-side with no other way to show here.
      final series = widget.kind == BazarrLibraryKind.series;
      return RefreshIndicator(
        onRefresh: loadInitial,
        child: AppEmptyStatePage(
          emptyState: AppEmptyState(
            icon: series ? Symbols.tv_rounded : Symbols.movie_rounded,
            title: 'No items found',
            message:
                'Bazarr has no ${series ? 'series' : 'movies'} in its library '
                'yet. Pull down to look again.',
          ),
        ),
      );
    }

    final hasMore = hasMorePages;
    // A failed pull reads at the top; a failed page reads at the foot, where
    // the user was when it failed.
    final headerError = error != null && !errorOnMore;
    final footerError = error != null && errorOnMore;
    final header = headerError ? 1 : 0;
    return RefreshIndicator(
      onRefresh: loadInitial,
      child: ListView.separated(
        controller: scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.l + widget.topPadding + MediaQuery.paddingOf(context).top,
          AppSpacing.gutter,
          AppSpacing.l,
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
          return _BazarrLibraryRow(entry: items[rowIndex]);
        },
      ),
    );
  }
}

class _BazarrLibraryEntry {
  _BazarrLibraryEntry({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
  });

  factory _BazarrLibraryEntry.from(dynamic item) {
    if (item is BazarrSeries) {
      return _BazarrLibraryEntry(
        kind: BazarrLibraryKind.series,
        id: item.sonarrSeriesId,
        title: item.title ?? 'Untitled series',
        subtitle: item.path ?? item.sortTitle ?? '',
      );
    }
    if (item is BazarrMovie) {
      final year = item.year != null ? ' (${item.year})' : '';
      return _BazarrLibraryEntry(
        kind: BazarrLibraryKind.movies,
        id: item.radarrId,
        title: '${item.title ?? 'Untitled movie'}$year',
        subtitle: item.path ?? item.sortTitle ?? '',
      );
    }
    return _BazarrLibraryEntry(
      kind: BazarrLibraryKind.series,
      id: 0,
      title: 'Unknown',
      subtitle: '',
    );
  }

  final BazarrLibraryKind kind;
  final int id;
  final String title;
  final String subtitle;
}

class _BazarrLibraryRow extends StatelessWidget {
  const _BazarrLibraryRow({required this.entry});

  final _BazarrLibraryEntry entry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: AppRadius.borderRadiusControl,
      ),
      child: InkWell(
        customBorder: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        onTap: () => _openEntry(context),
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
                  entry.kind == BazarrLibraryKind.series ? '📺' : '🎬',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: Theme.of(
                        context,
                      ).textTheme.titleSmall!.weight(FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (entry.subtitle.isNotEmpty)
                      Text(
                        entry.subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              Icon(
                Symbols.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
                size: DesignTokens.sizeIcon,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openEntry(BuildContext context) {
    if (entry.kind == BazarrLibraryKind.series) {
      context.push(ServiceRoutes.bazarrSeries(entry.id));
    } else {
      context.push(ServiceRoutes.bazarrMovie(entry.id));
    }
  }
}
