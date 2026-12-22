import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/bazarr/data/bazarr_service.dart';
import 'package:cupola/features/bazarr/domain/models/bazarr_models.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_overview_provider.dart';
import 'package:cupola/features/bazarr/presentation/bazarr_provider.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

enum _HistoryFilter {
  all('All'),
  episodes('Episodes'),
  movies('Movies');

  const _HistoryFilter(this.label);

  final String label;
}

typedef _PageAttempt = ({
  BazarrHistorySource source,
  BazarrPagedResult<BazarrHistoryItem>? page,
  Object? error,
});

/// Bazarr episode and movie history, loaded from the two API-backed lists.
///
/// The canvas pairs History with a Blacklist control, but the current client
/// has no verified blacklist list or mutation contract. This screen therefore
/// exposes only factual history and source filters; it does not draw a dead
/// Blacklist promise.
class BazarrHistoryScreen extends ConsumerStatefulWidget {
  const BazarrHistoryScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  ConsumerState<BazarrHistoryScreen> createState() =>
      _BazarrHistoryScreenState();
}

class _BazarrHistoryScreenState extends ConsumerState<BazarrHistoryScreen> {
  static const _pageSize = 50;

  _HistoryFilter _filter = _HistoryFilter.all;
  final Map<BazarrHistorySource, List<BazarrHistoryItem>> _items = {
    BazarrHistorySource.episodes: [],
    BazarrHistorySource.movies: [],
  };
  final Map<BazarrHistorySource, int?> _totals = {
    BazarrHistorySource.episodes: null,
    BazarrHistorySource.movies: null,
  };
  final Map<BazarrHistorySource, Object?> _errors = {
    BazarrHistorySource.episodes: null,
    BazarrHistorySource.movies: null,
  };
  bool _scheduled = false;
  bool _loading = false;
  bool _loadingMore = false;

  /// Bumped by every fresh reload and every connection reset: a read that
  /// started for an older generation drops its answer when it lands, so one
  /// server's rows cannot land under another server's name.
  int _generation = 0;

  List<BazarrHistorySource> get _sources => switch (_filter) {
    _HistoryFilter.all => BazarrHistorySource.values,
    _HistoryFilter.episodes => const [BazarrHistorySource.episodes],
    _HistoryFilter.movies => const [BazarrHistorySource.movies],
  };

  String get _emptyLabel => switch (_filter) {
    _HistoryFilter.all => 'subtitle history',
    _HistoryFilter.episodes => 'episodes',
    _HistoryFilter.movies => 'movies',
  };

  List<BazarrHistoryItem> get _visibleItems {
    final merged = [for (final source in _sources) ..._items[source]!];
    merged.sort((a, b) {
      final left = a.parsedTimestamp;
      final right = b.parsedTimestamp;
      if (left == null && right == null) return 0;
      if (left == null) return 1;
      if (right == null) return -1;
      return right.compareTo(left);
    });
    return merged;
  }

  bool _hasMore(BazarrHistorySource source) {
    final total = _totals[source];
    return total != null && _items[source]!.length < total;
  }

  Future<_PageAttempt> _read(
    BazarrHistorySource source, {
    required int start,
  }) async {
    try {
      final page = await ref.read(
        bazarrHistoryPageProvider((
          source: source,
          start: start,
          length: _pageSize,
        )).future,
      );
      return (source: source, page: page, error: null);
    } catch (error) {
      return (source: source, page: null, error: error);
    }
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    final sources = _sources;
    setState(() {
      _loading = true;
      _loadingMore = false;
      for (final source in sources) {
        _errors[source] = null;
      }
    });
    final attempts = await Future.wait([
      for (final source in sources) _read(source, start: 0),
    ]);
    if (!mounted || generation != _generation) return;
    setState(() {
      for (final attempt in attempts) {
        _errors[attempt.source] = attempt.error;
        final page = attempt.page;
        if (page != null) {
          _items[attempt.source]!
            ..clear()
            ..addAll(page.data);
          _totals[attempt.source] = page.total;
        }
      }
      _loading = false;
    });
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return;
    final sources = _sources.where(_hasMore).toList(growable: false);
    if (sources.isEmpty) return;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      for (final source in sources) {
        _errors[source] = null;
      }
    });
    final attempts = await Future.wait([
      for (final source in sources)
        _read(source, start: _items[source]!.length),
    ]);
    if (!mounted || generation != _generation) return;
    setState(() {
      for (final attempt in attempts) {
        _errors[attempt.source] = attempt.error;
        final page = attempt.page;
        if (page != null) {
          _items[attempt.source]!.addAll(page.data);
          _totals[attempt.source] = page.total;
        }
      }
      _loadingMore = false;
    });
  }

  void _select(_HistoryFilter filter) {
    if (_filter == filter) return;
    setState(() => _filter = filter);
    _reload();
  }

  /// The rows belong to one connection: a lens move drops them before the
  /// read of the new one, so a failing server cannot leave the old rows up.
  void _resetForConnection() {
    _generation++;
    setState(() {
      for (final source in BazarrHistorySource.values) {
        _items[source]!.clear();
        _totals[source] = null;
        _errors[source] = null;
      }
      _loadingMore = false;
    });
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeInstanceProvider(ServiceKey.bazarr), (previous, next) {
      if (previous?.id == next?.id) return;
      _resetForConnection();
    });

    final configured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.bazarr);
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.bazarr);
    }

    if (!_scheduled) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
    }

    return Scaffold(
      body: Column(
        children: [
          // The host's two bands, and the status bar the upper one consumes:
          // no `SafeArea` and no app bar on this page takes the inset first.
          SizedBox(
            height: widget.topPadding + MediaQuery.paddingOf(context).top,
          ),
          SelectionPills<_HistoryFilter>(
            values: _HistoryFilter.values,
            selected: _filter,
            labelBuilder: (value) => value.label,
            onSelected: _select,
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    final items = _visibleItems;
    final failedSources = _sources.where((source) => _errors[source] != null);
    if (_loading && items.isEmpty) return const ShimmerList.page(itemCount: 6);
    if (failedSources.length == _sources.length && items.isEmpty) {
      return AppScrollablePage(
        child: AppErrorState(
          error: _errors[failedSources.first]!,
          serviceName: 'Bazarr history',
          service: ServiceKey.bazarr,
          onRetry: _reload,
        ),
      );
    }
    if (items.isEmpty) {
      return AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Symbols.subtitles_off_rounded,
          title: 'No subtitle history',
          message: 'Bazarr has no $_emptyLabel to show.',
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter + ServiceTabWell.insetOf(context),
          AppSpacing.m,
          AppSpacing.gutter + ServiceTabWell.insetOf(context),
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        itemCount: items.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.m),
        itemBuilder: (context, index) {
          if (index == items.length) {
            return _footer(failedSources.toList(), items.length);
          }
          return _BazarrHistoryRow(item: items[index]);
        },
      ),
    );
  }

  Widget _footer(List<BazarrHistorySource> failedSources, int shownCount) {
    final canLoadMore = _sources.any(_hasMore);
    final total = _sources.fold<int?>(0, (sum, source) {
      final sourceTotal = _totals[source];
      return sum == null || sourceTotal == null ? null : sum + sourceTotal;
    });
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
      child: Column(
        children: [
          if (failedSources.isNotEmpty)
            // Partial, not a section that did not answer: Bazarr just
            // answered the other source, so red would be a claim about a host
            // that replied.
            FaultBand.partial(
              message:
                  'Bazarr is answering, but ${_sourceNames(failedSources)} '
                  'history did not load. The other records remain visible.',
              onRetry: _reload,
            ),
          Text(
            total == null
                ? '$shownCount shown'
                : 'Showing $shownCount of $total',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: CupolaThemeColors.of(context).dimText,
            ),
          ),
          if (canLoadMore) ...[
            const SizedBox(height: AppSpacing.m),
            OutlinedButton.icon(
              onPressed: _loadingMore ? null : _loadMore,
              icon: _loadingMore
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(
                      Symbols.expand_more_rounded,
                      size: DesignTokens.sizeIcon,
                    ),
              label: const Text('Load more'),
            ),
          ],
        ],
      ),
    );
  }
}

String _sourceNames(List<BazarrHistorySource> sources) {
  if (sources.length > 1) return 'episode and movie';
  return sources.single == BazarrHistorySource.episodes ? 'episode' : 'movie';
}

class _BazarrHistoryRow extends StatelessWidget {
  const _BazarrHistoryRow({required this.item});

  final BazarrHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = bazarrHistoryTone(item);
    final color = statusToneColor(theme.colorScheme, tone);
    final headline = bazarrHistoryHeadline(item);
    final detail = [
      item.provider,
      if (item.score case final score?) 'score $score',
      bazarrHistoryWhen(item),
      if (item.blacklisted) 'blacklisted',
    ].whereType<String>().where((value) => value.isNotEmpty).join(dotSeparator);
    final spoken = [headline, detail]
        .where((value) => value.isNotEmpty)
        .map((value) => value.replaceAll(dotSeparator, ', '))
        .join(', ');

    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: AppCard.outlined(
          padding: const EdgeInsets.all(AppSpacing.l),
          child: Row(
            children: [
              Icon(
                item.kind == BazarrHistoryKind.episode
                    ? Symbols.tv_rounded
                    : Symbols.movie_rounded,
                color: color,
                size: DesignTokens.sizeIcon,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: CupolaThemeColors.of(context).dimText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Text(
                item.action.label,
                style: theme.textTheme.labelSmall
                    ?.weight(FontWeight.w600)
                    .copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
