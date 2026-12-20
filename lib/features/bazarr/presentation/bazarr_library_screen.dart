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
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/not_configured_placeholder.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/features/bazarr/domain/models/bazarr_models.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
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

class _BazarrLibraryTabState extends ConsumerState<_BazarrLibraryTab> {
  static const int _pageSize = 50;

  final ScrollController _scrollController = ScrollController();
  final List<_BazarrLibraryEntry> _items = [];
  int _start = 0;
  int? _total;
  bool _initialLoading = true;
  bool _loadingMore = false;
  Object? _error;
  String? _errorKey;

  /// Whether [_error] came from a page after the first, so the line offers to
  /// read that page again rather than the whole list.
  bool _errorOnMore = false;

  /// Set by a failed page, so the scroll events of the same gesture do not ask
  /// the failing server again: paging resumes once the list is scrolled away
  /// from the foot.
  bool _pausedAtFoot = false;

  /// Bumped by every fresh initial read and every connection reset: a read
  /// that started for an older generation drops its answer when it lands, so
  /// one server's rows cannot land under another server's name.
  int _generation = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_maybeLoadMore);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadInitial());
  }

  String get _providerKey =>
      widget.kind == BazarrLibraryKind.series ? 'series' : 'movies';

  Future<void> _loadInitial() async {
    final generation = ++_generation;
    setState(() {
      _initialLoading = true;
      _error = null;
      _errorOnMore = false;
      _loadingMore = false;
      _pausedAtFoot = false;
    });
    try {
      final service = ref.read(bazarrServiceProvider);
      final page = widget.kind == BazarrLibraryKind.series
          ? await service.getSeries(start: 0, length: _pageSize)
          : await service.getMovies(start: 0, length: _pageSize);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.data.map(_BazarrLibraryEntry.from));
        _start = page.data.length;
        _total = page.total;
        _initialLoading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _errorKey = '${_providerKey}_init_${identityHashCode(e)}';
        _errorOnMore = false;
        _initialLoading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    if (_total != null && _items.length >= _total!) return;
    _pausedAtFoot = false;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final service = ref.read(bazarrServiceProvider);
      final page = widget.kind == BazarrLibraryKind.series
          ? await service.getSeries(start: _start, length: _pageSize)
          : await service.getMovies(start: _start, length: _pageSize);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.data.map(_BazarrLibraryEntry.from));
        _start += page.data.length;
        _total = page.total;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e;
        _errorKey = '${_providerKey}_more_${identityHashCode(e)}';
        _errorOnMore = true;
        _loadingMore = false;
        _pausedAtFoot = true;
      });
    }
  }

  /// A failed page does not end paging: the next scroll away from the foot and
  /// back asks for it again, and the line at the foot offers Retry.
  void _maybeLoadMore() {
    if (_initialLoading || _loadingMore) return;
    final position = _scrollController.position;
    if (position.pixels < position.maxScrollExtent - 240) {
      _pausedAtFoot = false;
      return;
    }
    if (_pausedAtFoot) return;
    _loadMore();
  }

  /// The rows belong to one connection: a lens move drops them before the
  /// read of the new one, so a failing server cannot leave the old rows up.
  void _resetForConnection() {
    _generation++;
    setState(() {
      _items.clear();
      _start = 0;
      _total = null;
      _loadingMore = false;
      _error = null;
      _errorOnMore = false;
      _pausedAtFoot = false;
    });
    _loadInitial();
  }

  /// The line for [_error]: a failed pull retries the list, a failed page
  /// retries that page.
  Widget _failureLine() => InlineErrorRetry(
    message: sectionFailureMessage(
      ServiceKey.bazarr,
      _error,
      consequence: _errorOnMore
          ? 'the next page did not arrive'
          : 'the list did not refresh',
    ),
    error: _error,
    service: ServiceKey.bazarr,
    onRetry: _errorOnMore ? _loadMore : _loadInitial,
  );

  @override
  Widget build(BuildContext context) {
    ref.listen(activeInstanceProvider(ServiceKey.bazarr), (previous, next) {
      if (previous?.id == next?.id) return;
      _resetForConnection();
    });

    if (_initialLoading) {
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

    if (_error != null && _items.isEmpty) {
      // The classified leaf, never "Failed to load library" in red for a
      // refused key.
      return AppErrorState(
        key: ValueKey(_errorKey),
        error: _error!,
        serviceName: ServiceKey.bazarr.title,
        service: ServiceKey.bazarr,
        onRetry: _loadInitial,
      );
    }

    if (_items.isEmpty) {
      // Scrollable, so a pull can look again: the titles a fresh library
      // gets arrive server-side with no other way to show here.
      final series = widget.kind == BazarrLibraryKind.series;
      return RefreshIndicator(
        onRefresh: _loadInitial,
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

    final hasMore = _total == null ? false : _items.length < _total!;
    // A failed pull reads at the top; a failed page reads at the foot, where
    // the user was when it failed.
    final headerError = _error != null && !_errorOnMore;
    final footerError = _error != null && _errorOnMore;
    final header = headerError ? 1 : 0;
    return RefreshIndicator(
      onRefresh: _loadInitial,
      child: ListView.separated(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.l + widget.topPadding + MediaQuery.paddingOf(context).top,
          AppSpacing.gutter,
          AppSpacing.l,
        ),
        itemCount: header + _items.length + (hasMore || footerError ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.m),
        itemBuilder: (context, index) {
          // The rows stay up under the line: a failed pull or page says so
          // rather than leaving the list to look current.
          if (headerError && index == 0) return _failureLine();
          final rowIndex = index - header;
          if (rowIndex >= _items.length) {
            if (footerError) return _failureLine();
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
              child: Center(
                child: _loadingMore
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
          return _BazarrLibraryRow(entry: _items[rowIndex]);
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
