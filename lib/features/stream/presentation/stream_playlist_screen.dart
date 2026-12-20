import 'package:dio/dio.dart' show CancelToken;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/network/connection_failure.dart'
    show HasFailureCause;
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';
import 'package:cupola/features/stream/domain/stream_server_client.dart';
import 'package:cupola/features/stream/presentation/stream_connection_provider.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_playlist_entry_row.dart';

/// One playlist on a media server, in the order it was made.
///
/// The page every playlist row opens, on Jellyfin, Emby and Plex alike: it
/// reads through [StreamServerClient.getPlaylistPage], so the only
/// per-service input is the [service] key, and the entries stand in the
/// server's own order with no sort of ours on top.
///
/// **The header count is the server's or a floor, never a guess.** A page
/// that came back with a total (`TotalRecordCount`, `totalSize`) names it; a
/// paged read whose server said no total names what has been fetched so far
/// with a `+`, a floor and not a total; a first page that failed names
/// nothing, with an em dash, because a count nobody could read is not zero.
///
/// Entries open through `openStreamItem` (see [StreamPlaylistEntryRow]), so
/// a title lands where every other stream row lands it, pane rules included.
/// This page itself is pushed inside the Libraries branch like a library's
/// browse: it is a list on that branch, not a title beside one.
class StreamPlaylistScreen extends ConsumerStatefulWidget {
  const StreamPlaylistScreen({
    super.key,
    required this.service,
    required this.playlistId,
    this.playlistTitle,
    this.instanceId,
  });

  final ServiceKey service;

  /// The connection the playlist is on (`?i=`): null, or one that is not a
  /// connection of [service], reads the one the visit has in view, and then
  /// the active one.
  final String? instanceId;
  final String playlistId;

  /// Carried as a query parameter so a caller that knows the name spares the
  /// destination a fetch before its first frame; a deep link resolves from
  /// the path alone and the page is named for what it is.
  final String? playlistTitle;

  @override
  ConsumerState<StreamPlaylistScreen> createState() =>
      _StreamPlaylistScreenState();
}

class _StreamPlaylistScreenState extends ConsumerState<StreamPlaylistScreen> {
  String get _title {
    final name = widget.playlistTitle?.trim() ?? '';
    return name.isEmpty ? 'Playlist' : name;
  }

  late PagingController<int, StreamItem> _paging;
  CancelToken? _fetchCancel;

  /// Where the next request starts, and whether a first fetch has been made:
  /// the server's number (`nextStartIndex`), never a page count, because a
  /// server may send fewer rows than asked for and a pager counting pages
  /// would re-read the overlap.
  int? _nextStartIndex;
  bool _started = false;

  /// What the header counts from: the server's total when it gave one, the
  /// rows fetched so far while more are coming, and whether the first page
  /// failed (an em dash then, never 0).
  int? _totalCount;
  int _fetched = 0;
  bool _hasMore = false;
  bool _firstPageFailed = false;

  static const int _pageSize = 50;

  @override
  void initState() {
    super.initState();
    _paging = PagingController<int, StreamItem>(
      getNextPageKey: (_) => _started ? _nextStartIndex : 0,
      fetchPage: _fetchPage,
    );
  }

  @override
  void dispose() {
    _fetchCancel?.cancel();
    _paging.dispose();
    super.dispose();
  }

  /// The connection this page reads, as a library browse reads its own.
  String get _connection =>
      streamInstanceNow(ref, widget.service, widget.instanceId);

  StreamServerClient get _client => ref.read(
    streamClientForProvider((service: widget.service, instanceId: _connection)),
  );

  Future<List<StreamItem>> _fetchPage(int startIndex) async {
    final cancelToken = CancelToken();
    _fetchCancel = cancelToken;
    final client = _client;

    // Walked past an all-dropped page while nothing has been collected, as
    // the library browse walks: a page whose rows all failed to parse must
    // not end the list at the empty-state indicator before the next page is
    // ever asked for. Bounded, because one pathological server could
    // otherwise walk itself end to end inside a single fetch.
    final collected = <StreamItem>[];
    var offset = startIndex;
    for (var attempt = 0; attempt < _maxPagesPerFetch; attempt++) {
      final page = await client.getPlaylistPage(
        playlistId: widget.playlistId,
        startIndex: offset,
        limit: _pageSize,
        cancelToken: cancelToken,
      );
      // Thrown rather than returned empty: the controller catches it into its
      // error state, which is what puts a retry on screen instead of the
      // affirmative "this playlist is empty". The cause rides along so the
      // classification keeps the words the read failed with.
      if (page.failed) {
        if (mounted && startIndex == 0) {
          setState(() => _firstPageFailed = true);
        }
        throw _PlaylistPageFailure(
          page.failure ?? const _UnattributedFailure(),
        );
      }
      collected.addAll(page.items);
      if (mounted) {
        setState(() {
          _firstPageFailed = false;
          _fetched = page.nextStartIndex;
          _hasMore = page.hasMore;
          _totalCount = page.totalCount;
        });
      }
      _started = true;
      // One more page only while the offset moved: a server that sent no rows
      // and still claims more would re-read the same page forever.
      final advanced = page.nextStartIndex > offset;
      offset = page.nextStartIndex;
      _nextStartIndex = page.hasMore && advanced ? offset : null;
      if (collected.isNotEmpty || _nextStartIndex == null) break;
    }
    return collected;
  }

  static const int _maxPagesPerFetch = 5;

  /// The line under the playlist's name, or null while the first page is on
  /// its way: the server's total, a floor while paged, an em dash when the
  /// read failed and no count was ever had.
  Widget? _countLine() {
    final total = _totalCount;
    if (total != null) return Text(countLabel(total, 'item'));
    if (_fetched > 0) {
      return Text(
        _hasMore
            ? '$_fetched+ ${_fetched == 1 ? 'item' : 'items'}'
            : countLabel(_fetched, 'item'),
      );
    }
    if (_firstPageFailed) return const Text('—');
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.service.accent;

    // Checked before the paging controller is ever asked for a page, for the
    // reason the library browse gives: a deep link can land here with the
    // server never set up, and a Retry that can never succeed is a promise
    // the page cannot keep.
    if (!ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(widget.service)) {
      return AmbientScaffold(
        accent: accent,
        appBar: GlassAppBar.inPage(pageTitle: _title),
        body: SafeArea(
          child: TitledBody(
            title: _title,
            child: NotConfiguredPlaceholder.forService(widget.service),
          ),
        ),
      );
    }

    final connection = streamInstanceOf(ref, widget.service, widget.instanceId);

    return AmbientScaffold(
      accent: accent,
      appBar: GlassAppBar.inPage(pageTitle: _title),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageTitle(_title, summary: _countLine()),
            Expanded(
              child: PagingListener<int, StreamItem>(
                controller: _paging,
                builder: (context, state, fetchNextPage) =>
                    PagedListView<int, StreamItem>(
                      state: state,
                      fetchNextPage: fetchNextPage,
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.gutter,
                        AppSpacing.xs,
                        AppSpacing.gutter,
                        FloatingNavBarMetrics.getScrollViewBottomPadding(
                          context,
                        ),
                      ),
                      builderDelegate: PagedChildBuilderDelegate<StreamItem>(
                        itemBuilder: (context, item, index) => Padding(
                          padding: EdgeInsets.only(
                            bottom: index == state.items.length - 1
                                ? 0
                                : AppSpacing.m,
                          ),
                          child: StreamPlaylistEntryRow(
                            service: widget.service,
                            instanceId: connection,
                            item: item,
                            position: index + 1,
                          ),
                        ),
                        noItemsFoundIndicatorBuilder: (context) =>
                            const _EmptyPlaylist(),
                        firstPageErrorIndicatorBuilder: (context, _) =>
                            AppErrorState(
                              error:
                                  state.error ??
                                  const _PlaylistPageFailure(
                                    _UnattributedFailure(),
                                  ),
                              serviceName: widget.service.title,
                              service: widget.service,
                              instanceId: connection,
                              onRetry: fetchNextPage,
                            ),
                        newPageErrorIndicatorBuilder: (context, _) {
                          final error =
                              state.error ??
                              const _PlaylistPageFailure(
                                _UnattributedFailure(),
                              );
                          return Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.gutter,
                            ),
                            child: InlineErrorRetry(
                              message: sectionFailureMessage(
                                widget.service,
                                error,
                                consequence:
                                    'the rest of this playlist did not load',
                              ),
                              error: error,
                              service: widget.service,
                              instanceId: connection,
                              onRetry: fetchNextPage,
                            ),
                          );
                        },
                      ),
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The page did not load, carrying what it failed with.
///
/// Deliberately an `Exception` rather than an `Error`: `PagingController`
/// rethrows anything that is not one. The cause rides through
/// [HasFailureCause], so the classification unwraps to the failure the read
/// actually had: a refused key reads as one, a gateway as one, a silence
/// naming the server.
class _PlaylistPageFailure implements Exception, HasFailureCause {
  const _PlaylistPageFailure(this.cause);

  final Object cause;

  @override
  Object? get failureCause => cause;

  @override
  String toString() => 'Could not read this playlist: $cause';
}

/// A failed page that named no error: there is nothing to classify, and the
/// words say only that the read did not complete.
class _UnattributedFailure implements Exception {
  const _UnattributedFailure();

  @override
  String toString() => 'The server did not answer.';
}

/// A playlist the server reports empty: an answer, not a failure, so it
/// reads as one.
class _EmptyPlaylist extends StatelessWidget {
  const _EmptyPlaylist();

  @override
  Widget build(BuildContext context) {
    return const AppEmptyState(
      icon: Symbols.playlist_play_rounded,
      title: 'This playlist is empty',
      message: 'The server reports no entries here.',
    );
  }
}
