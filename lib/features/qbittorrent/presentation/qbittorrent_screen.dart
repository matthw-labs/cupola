import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/features/services/domain/download_client_faults.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/presentation/client_queue_browser.dart';
import 'package:cupola/features/services/presentation/services_history.dart'
    show stallClockProvider;
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/status/read_age.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/async_value_widget.dart';
import 'package:cupola/core/widgets/not_configured_placeholder.dart';
import 'package:cupola/core/widgets/service_kpi_peek.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/queue_order.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_list_controls.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_selection_bar.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_row_menu.dart';
import 'package:cupola/features/qbittorrent/presentation/widgets/torrent_tile.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

class QbittorrentScreen extends ConsumerStatefulWidget {
  final double topPadding;

  const QbittorrentScreen({super.key, this.topPadding = 0});

  @override
  ConsumerState<QbittorrentScreen> createState() => _QbittorrentScreenState();
}

class _QbittorrentScreenState extends ConsumerState<QbittorrentScreen> {
  @override
  Widget build(BuildContext context) {
    // The not-configured gate comes FIRST, and before anything is watched.
    //
    // Its three sibling download clients have had it since they shipped; this
    // one reached the providers regardless and let `AsyncValueWidget` recognise
    // the `qBittorrent not configured` exception on the way out. The rendering
    // was right and the work was not: a `FutureProvider` that throws is a
    // provider that failed, so Riverpod's default retry scheduled a backoff for
    // a condition no amount of waiting changes: a connection is configured in
    // Settings or it is not. Reaching the placeholder without asking is the
    // same screen for none of the timers.
    final settings = ref.watch(currentSettingsProvider);
    if (!settings.isServiceConfigured(ServiceKey.qbittorrent)) {
      return AmbientScaffold(
        accent: ServiceKey.qbittorrent.accent,
        body: SafeArea(
          child: NotConfiguredPlaceholder.forService(ServiceKey.qbittorrent),
        ),
      );
    }

    // Poll only while this page is the page on screen. Replaces an observer of
    // its own that paused on app background: that covered one of the four ways
    // this list stops being read, and missed the three the shell now reports:
    // another tab showing, a torrent's detail pushed on top, the Portal open
    // over it.
    ref.watchWhileLive(context, torrentPollingProvider);
    final torrentsAsync = ref.watch(torrentsProvider);
    final selectedHashes = ref.watch(
      selectedTorrentHashesProvider(
        ref.watch(activeInstanceProvider(ServiceKey.qbittorrent))?.id ?? '',
      ),
    );
    final underFaultBand = showsLastReadUnderBand(torrentsAsync);
    // With no fault band, a list that stopped coming back says so
    // (`FaultBand.stale`); a fault band, which says why, wins.
    final staleAge = ref.watchQueueStaleAge(
      context,
      ServiceKey.qbittorrent,
      underBand: underFaultBand,
      hasQueue: torrentsAsync.hasValue,
    );
    // How old the rows are, only while they are the last list read under a
    // band: their ETAs are the one figure that is certainly false then.
    final sampleAge = ref.watchQueueReadAge(
      context,
      ServiceKey.qbittorrent,
      underBand: underFaultBand || staleAge != null,
    );

    return AmbientScaffold(
      accent: ServiceKey.qbittorrent.accent,
      body: Column(
        children: [
          // Stats + search + filter/sort rows scroll away with the torrent
          // list; the selection action bar stays pinned at the bottom.
          Expanded(
            child: NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                if (widget.topPadding > 0)
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height:
                          widget.topPadding + MediaQuery.paddingOf(context).top,
                    ),
                  ),
              ],
              body: _buildTorrentList(
                context,
                torrentsAsync,
                selectedHashes,
                sampleAge,
                staleAge,
              ),
            ),
          ),
          TorrentSelectionBar(
            onConfirmDelete: () =>
                confirmRemoveTorrents(context, ref, selectedHashes),
          ),
        ],
      ),
    );
  }

  Widget _buildTorrentList(
    BuildContext context,
    AsyncValue<List<Torrent>> torrentsAsync,
    Set<String> selectedHashes,
    Duration? sampleAge,
    Duration? staleAge,
  ) {
    return AsyncValueWidget<List<Torrent>>(
      value: torrentsAsync,
      serviceName: 'qBittorrent',
      silentService: ServiceKey.qbittorrent,
      onRetry: _readAgain,
      data: (torrents) => Consumer(
        builder: (context, listRef, _) => _torrentRows(
          context,
          listRef,
          torrents,
          selectedHashes,
          sampleAge,
          staleAge,
        ),
      ),
    );
  }

  /// Reads the list again: the pull to refresh, Retry and the stale band's
  /// Refresh all ask for it the same way.
  void _readAgain() {
    clearQbittorrentLoginRefusal(ref);
    ref.invalidate(allTorrentsProvider);
    ref.invalidate(torrentsProvider);
    ref.invalidate(transferInfoProvider);
  }

  Widget _torrentRows(
    BuildContext context,
    WidgetRef listRef,
    List<Torrent> torrents,
    Set<String> selectedHashes,
    Duration? sampleAge,
    Duration? staleAge,
  ) {
    const service = ServiceKey.qbittorrent;
    final now = listRef.watch(stallClockProvider)();
    final states = {
      for (final torrent in torrents)
        torrent:
            torrent.parsedState == TorrentState.stalled &&
                qbittorrentInFlight(torrent, now: now)?.fault == null
            ? TorrentState.downloading
            : torrent.parsedState,
    };
    String sectionOf(Torrent torrent) => switch (states[torrent]!) {
      TorrentState.error || TorrentState.stalled => 'Needs you',
      TorrentState.downloading || TorrentState.metaDownloading => 'Downloading',
      TorrentState.queuedDl ||
      TorrentState.queuedUp ||
      TorrentState.checking => 'Waiting',
      TorrentState.movingFiles => 'Processing',
      TorrentState.seeding => 'Seeding',
      TorrentState.paused => 'Stopped',
      TorrentState.unknown => 'Other',
    };
    final filtered =
        listRef.watch(torrentFilterProvider) != TorrentFilter.all ||
        (listRef.watch(torrentCategoryFilterProvider)?.isNotEmpty ?? false) ||
        (listRef.watch(torrentTagFilterProvider)?.isNotEmpty ?? false) ||
        (listRef.watch(torrentTrackerFilterProvider)?.isNotEmpty ?? false);
    final figures = listRef.watch(serviceKpiProvider(service));
    final delayed = staleAge != null || sampleAge != null;
    final allTorrents = listRef.watch(allTorrentsProvider).value;
    final all = allTorrents ?? const <Torrent>[];
    // Null, not 0, while the list has not answered: the header still states no
    // count rather than a total nobody read.
    final total = allTorrents?.length;
    // Queueing is read off the whole list, not the narrowed one: a torrent in
    // seed mode reports -1 even with queueing on, so any real position proves
    // the server is ordering its queue.
    final queueOrdering = qbittorrentQueueOrderingAvailable(all);
    final band = staleAge != null
        ? clientQueueBand(
            service: service,
            failed: null,
            silentFor: null,
            staleAge: staleAge,
            figures: figures,
            onRefresh: _readAgain,
          )
        : sampleAge == null
        ? null
        : ServiceKpiPeek(
            kpis: queueRailOf(figures, stale: true),
            service: service,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?band,
        Expanded(
          child: ClientQueueBrowser<Torrent>(
            key: ValueKey(listRef.watch(activeInstanceProvider(service))?.id),
            service: service,
            noun: 'torrents',
            searchHint: 'Search torrents',
            value: AsyncData(torrents),
            summary: clientQueueSummary(
              total == null ? null : _count(total),
              figures,
              delayed: delayed,
            ),
            countLabel: _count,
            sections: [
              'Needs you',
              'Downloading',
              'Waiting',
              if (states.containsValue(TorrentState.movingFiles)) 'Processing',
              'Seeding',
              'Stopped',
              if (states.containsValue(TorrentState.unknown)) 'Other',
            ],
            sectionOf: sectionOf,
            matches: (torrent, query) =>
                torrent.name.toLowerCase().contains(query) ||
                torrent.category.toLowerCase().contains(query) ||
                torrent.tags.any((tag) => tag.toLowerCase().contains(query)),
            // Queue order joins the list only when the server has a queue to
            // order: the API's four moves answer 409 without queueing, and a
            // sort over a column of -1s would be a field that reorders nothing.
            sorts: [
              DownloadQueueSort.name,
              DownloadQueueSort.progress,
              DownloadQueueSort.eta,
              DownloadQueueSort.download,
              DownloadQueueSort.upload,
              DownloadQueueSort.size,
              DownloadQueueSort.added,
              if (queueOrdering) DownloadQueueSort.queue,
            ],
            sortValue: (torrent, sort) => switch (sort) {
              DownloadQueueSort.name => torrent.name,
              DownloadQueueSort.progress => torrent.progress,
              DownloadQueueSort.eta =>
                delayed || torrent.eta <= 0 || torrent.eta >= 8640000
                    ? null
                    : torrent.eta,
              DownloadQueueSort.download => delayed ? null : torrent.dlSpeed,
              DownloadQueueSort.upload => delayed ? null : torrent.upSpeed,
              DownloadQueueSort.size => torrent.size <= 0 ? null : torrent.size,
              DownloadQueueSort.added =>
                torrent.addedOn <= 0 ? null : torrent.addedOn,
              // Ascending by `priority`, with -1 (no place: queueing off, or a
              // seeding torrent) last, which the shared list already does with
              // a null key in either direction.
              DownloadQueueSort.queue => qbittorrentQueueSortKey(torrent),
            },
            extraFilters: const Column(
              children: [TorrentFilterChipsRow(), TorrentFilterPillsRow()],
            ),
            hasExternalFilter: filtered,
            onRefresh: () async => _readAgain(),
            onRetry: _readAgain,
            emptyTitle: 'No torrents',
            rowBuilder: (context, torrent, section, sort) => TorrentTile.inGroup(
              key: ValueKey(torrent.hash),
              torrent: torrent,
              displayState: states[torrent]!,
              sortDetail: switch (sort) {
                DownloadQueueSort.added when torrent.addedOn > 0 =>
                  'Added ${formatShortDay(DateTime.fromMillisecondsSinceEpoch(torrent.addedOn * 1000))}',
                DownloadQueueSort.added => 'Date added unavailable',
                _ => null,
              },
              showStatusMarker: states[torrent]!.label != section,
              selected: selectedHashes.contains(torrent.hash),
              sampleAge: sampleAge,
              // Not while a selection is being made: the bar acts on the
              // selection then, and a menu on one row would act on another set.
              actions: selectedHashes.isEmpty
                  ? TorrentRowMenu(
                      torrent: torrent,
                      queueOrdering: queueOrdering,
                    )
                  : null,
              onTap: () {
                if (selectedHashes.isNotEmpty) {
                  _toggleSelection(ref, torrent.hash);
                } else {
                  context.push(ServiceRoutes.qbittorrentTorrent(torrent.hash));
                }
              },
              onLongPress: () => _toggleSelection(ref, torrent.hash),
            ),
          ),
        ),
      ],
    );
  }

  static String _count(int count) =>
      count == 1 ? '1 torrent' : '$count torrents';

  void _toggleSelection(WidgetRef ref, String hash) {
    final notifier = ref.read(
      selectedTorrentHashesProvider(
        ref.read(activeInstanceProvider(ServiceKey.qbittorrent))?.id ?? '',
      ).notifier,
    );
    final current = Set<String>.from(notifier.state);
    if (current.contains(hash)) {
      current.remove(hash);
    } else {
      current.add(hash);
    }
    notifier.state = current;
  }
}
