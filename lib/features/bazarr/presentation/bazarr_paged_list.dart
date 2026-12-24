import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One page of a Bazarr list, and how many rows the whole of it has.
typedef BazarrListPage<T> = ({List<T> items, int? total});

/// What Bazarr's lists share: rows read a page at a time as the list scrolls,
/// each failure said where it happened, and a fresh start with another
/// connection. The tab keeps its rows' look and its empty state.
mixin BazarrPagedList<W extends ConsumerStatefulWidget, T> on ConsumerState<W> {
  /// How many rows one page asks for.
  int get pageSize;

  /// The list's name in [errorKey].
  String get listName;

  /// Reads the page that starts at row [start].
  Future<BazarrListPage<T>> fetchPage(int start);

  final ScrollController scrollController = ScrollController();
  final List<T> items = [];
  int _start = 0;
  int? _total;
  bool initialLoading = true;
  bool loadingMore = false;
  Object? error;
  String? errorKey;

  /// Whether [error] came from a page after the first, so the line offers to
  /// read that page again rather than the whole list.
  bool errorOnMore = false;

  /// Set by a failed page, so the scroll events of the same gesture do not ask
  /// the failing server again: paging resumes once the list is scrolled away
  /// from the foot.
  bool _pausedAtFoot = false;

  /// Bumped by every fresh initial read and every connection reset: a read
  /// that started for an older generation drops its answer when it lands, so
  /// one server's rows cannot land under another server's name.
  int _generation = 0;

  bool get hasMorePages => _total != null && items.length < _total!;

  @override
  void initState() {
    super.initState();
    scrollController.addListener(_maybeLoadMore);
    WidgetsBinding.instance.addPostFrameCallback((_) => loadInitial());
  }

  @override
  void dispose() {
    scrollController.dispose();
    super.dispose();
  }

  Future<void> loadInitial() async {
    final generation = ++_generation;
    setState(() {
      initialLoading = true;
      error = null;
      errorOnMore = false;
      loadingMore = false;
      _pausedAtFoot = false;
    });
    try {
      final page = await fetchPage(0);
      if (!mounted || generation != _generation) return;
      setState(() {
        items
          ..clear()
          ..addAll(page.items);
        _start = page.items.length;
        _total = page.total;
        initialLoading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        error = e;
        errorKey = '${listName}_init_${identityHashCode(e)}';
        errorOnMore = false;
        initialLoading = false;
      });
    }
  }

  Future<void> loadMore() async {
    if (loadingMore) return;
    if (_total != null && !hasMorePages) return;
    _pausedAtFoot = false;
    final generation = _generation;
    setState(() {
      loadingMore = true;
      error = null;
    });
    try {
      final page = await fetchPage(_start);
      if (!mounted || generation != _generation) return;
      setState(() {
        items.addAll(page.items);
        _start += page.items.length;
        _total = page.total;
        loadingMore = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        error = e;
        errorKey = '${listName}_more_${identityHashCode(e)}';
        errorOnMore = true;
        loadingMore = false;
        _pausedAtFoot = true;
      });
    }
  }

  /// A failed page does not end paging: the next scroll away from the foot and
  /// back asks for it again, and the line at the foot offers Retry.
  void _maybeLoadMore() {
    if (initialLoading || loadingMore) return;
    final position = scrollController.position;
    if (position.pixels < position.maxScrollExtent - 240) {
      _pausedAtFoot = false;
      return;
    }
    if (_pausedAtFoot) return;
    loadMore();
  }

  /// The line for [error]: a failed pull retries the list, a failed page
  /// retries that page.
  Widget failureLine() => InlineErrorRetry(
    message: sectionFailureMessage(
      ServiceKey.bazarr,
      error,
      consequence: errorOnMore
          ? 'the next page did not arrive'
          : 'the list did not refresh',
    ),
    error: error,
    service: ServiceKey.bazarr,
    onRetry: errorOnMore ? loadMore : loadInitial,
  );

  /// Called from `build`. The rows belong to one connection: a lens move drops
  /// them before the read of the new one, so a failing server cannot leave the
  /// old rows up.
  void startOverWithConnection() {
    ref.listen(activeInstanceProvider(ServiceKey.bazarr), (previous, next) {
      if (previous?.id == next?.id) return;
      _generation++;
      setState(() {
        items.clear();
        _start = 0;
        _total = null;
        loadingMore = false;
        error = null;
        errorOnMore = false;
        _pausedAtFoot = false;
      });
      loadInitial();
    });
  }
}
