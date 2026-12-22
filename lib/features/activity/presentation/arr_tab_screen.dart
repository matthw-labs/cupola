import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/not_configured_placeholder.dart';
import 'package:cupola/core/widgets/selection_pills.dart';
import 'package:cupola/features/activity/domain/arr_tab_words.dart';
import 'package:cupola/features/activity/domain/service_history.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';
import 'package:cupola/features/activity/domain/wanted_segment.dart';
import 'package:cupola/features/activity/presentation/activity_provider.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_item_tiles.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_section.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_tab_helpers.dart';
import 'package:cupola/features/activity/presentation/widgets/service_history_row.dart';
import 'package:cupola/features/activity/presentation/widgets/service_wanted_row.dart';
import 'package:cupola/features/activity/presentation/widgets/sonarr_wanted_hierarchy.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/services/domain/wanted_view.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/services/presentation/services_history.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

export 'package:cupola/features/activity/domain/wanted_segment.dart';

enum ArrTabMode { queue, wanted, history }

/// How often a service's Queue is read again while the tab is on screen: as
/// Activity's downloads are, since an import in flight is what the person
/// came to watch.
const arrQueueInterval = Duration(seconds: 15);

/// Where a tab's artwork is read from and with what key, and the connection
/// its titles open on.
typedef _Reach = ({String baseUrl, String apiKey, String instanceId});

/// The rows a lazy list draws, kept for the list they were built from: a
/// history's fold and day grouping, and a wanted list's sections, are not
/// per-build work. Keyed also on the last record's identity, because a
/// history walk hands over a fresh copy of the records in hand on every
/// page: the same contents under a new list object are the same rows.
class _RowsCache {
  const _RowsCache({
    required this.source,
    required this.length,
    required this.lastRecord,
    required this.mode,
    required this.cutoff,
    required this.service,
    required this.profiles,
    required this.reach,
    required this.children,
  });

  final List<dynamic> source;
  final int length;

  /// The last record of [source], by identity (null for an empty list).
  final Object? lastRecord;
  final ArrTabMode mode;
  final bool cutoff;
  final Object service;
  final Map<int, String> profiles;
  final _Reach reach;
  final List<Widget> children;
}

/// A tab-sized view over the shared *arr activity contract.
///
/// The per-service Activity page remains a useful aggregate view, but it has
/// its own three-way selector. A service bar needs one stable destination per
/// label, so this screen keeps the selected tab as the only content and leaves
/// the wanted/cutoff distinction as the one meaningful second axis.
///
/// A Sonarr Wanted list is a flat wall of episode rows until it is grouped
/// by series and season, and a Radarr cutoff row without its quality-profile
/// name does not say what cutoff it is failing: [SonarrWantedHierarchy] and
/// [ServiceWantedRow]'s cutoff line say both.
class ArrTabScreen extends ConsumerStatefulWidget {
  const ArrTabScreen({
    super.key,
    required this.serviceType,
    required this.mode,
    this.topPadding = 0,
    this.view,
  });

  final ServiceType serviceType;
  final ArrTabMode mode;
  final double topPadding;

  /// The Wanted list to open on, from the location's `?view=`. Read when the
  /// tab is built and again when the location changes its view; null is the
  /// first list.
  final WantedView? view;

  @override
  ConsumerState<ArrTabScreen> createState() => _ArrTabScreenState();
}

class _ArrTabScreenState extends ConsumerState<ArrTabScreen> {
  WantedSegment _wantedSegment = WantedSegment.missing;
  Future<List<dynamic>>? _future;

  /// The history read so far, while the rest of it is still coming: the first
  /// page is drawn when it arrives, and the pages after it are added below.
  /// Null until a first page has come, and again when a read starts.
  List<dynamic>? _partial;

  /// Which read [_partial] belongs to, so a page of a read that was replaced
  /// (a pull, another instance) is not drawn under the new one.
  int _read = 0;

  /// Radarr's quality profiles, resolved once per load.
  ///
  /// Only the cutoff view needs them, and only Radarr: Sonarr's rows carry
  /// their cutoff through the hierarchy instead.
  Future<Map<int, String>>? _movieQualityProfiles;

  /// The rows on screen, while the list they were built from is unchanged.
  _RowsCache? _cache;

  /// The history fold, fed only the records since the last page: a paged
  /// walk hands over a fresh copy of everything in hand on every page, and
  /// refolding all of it then is quadratic over the walk.
  ServiceHistoryFolder? _histFolder;

  /// How many records [_histFolder] has consumed, and the last of them.
  int _histFedCount = 0;
  Object? _histLastFed;

  /// Whether a Queue read is still out. The tick does not restart it: a read
  /// thrown away before it answers is never drawn, and against a server that
  /// takes the connection and says nothing it would never answer.
  bool _queueInFlight = false;

  /// The last Queue list drawn, so a tick that fails over rows on screen keeps
  /// them and says nothing.
  List<dynamic>? _lastQueue;

  ServiceKey get _service => switch (widget.serviceType) {
    ServiceType.movies => ServiceKey.radarr,
    ServiceType.series => ServiceKey.sonarr,
    ServiceType.music => ServiceKey.lidarr,
    ServiceType.books => ServiceKey.readarr,
    ServiceType.discover => throw UnsupportedError(
      'Seerr does not expose an arr activity tab',
    ),
  };

  bool get _isCutoff => _wantedSegment == WantedSegment.cutoffUnmet;

  @override
  void initState() {
    super.initState();
    _wantedSegment = _segmentOf(widget.view);
    if (ref.read(currentSettingsProvider).isServiceConfigured(_service)) {
      _future = _load();
    }
  }

  @override
  void didUpdateWidget(ArrTabScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A door that names another view moves the same tab, which is not
    // rebuilt: the segment follows the location, which the pill also writes
    // ([_writeView]), so a rebuild for any other reason leaves it alone.
    final segment = _segmentOf(widget.view);
    if (widget.view == oldWidget.view ||
        widget.mode != ArrTabMode.wanted ||
        segment == _wantedSegment) {
      return;
    }
    // Build-time assignment, not setState: this runs while the parent builds.
    _wantedSegment = segment;
    _movieQualityProfiles = null;
    if (ref.read(currentSettingsProvider).isServiceConfigured(_service)) {
      _future = _load();
    }
  }

  static WantedSegment _segmentOf(WantedView? view) => switch (view) {
    WantedView.cutoff => WantedSegment.cutoffUnmet,
    WantedView.missing || null => WantedSegment.missing,
  };

  Future<List<dynamic>> _load() {
    final service = ref.read(resolvedArrServiceProvider(widget.serviceType));
    final read = ++_read;
    _partial = null;
    final future = switch (widget.mode) {
      ArrTabMode.queue => service.getQueue(),
      ArrTabMode.history => service.getAllHistory(
        onProgress: (records) {
          if (!mounted || read != _read) return;
          setState(() => _partial = records);
        },
      ),
      ArrTabMode.wanted => switch (_wantedSegment) {
        WantedSegment.missing => service.getAllMissing(),
        WantedSegment.cutoffUnmet => service.getAllCutoff(),
      },
    };
    if (widget.mode == ArrTabMode.queue) {
      _queueInFlight = true;
      // Listened to only to clear the flag: the error is the FutureBuilder's.
      future.then<void>(
        (_) => _settleQueue(read),
        onError: (Object _) => _settleQueue(read),
      );
    }
    return future;
  }

  void _settleQueue(int read) {
    if (read == _read) _queueInFlight = false;
  }

  void _reload() => setState(() {
    _movieQualityProfiles = null;
    _future = _load();
  });

  /// The Queue's gated tick. Its read is held apart from [_future] until it
  /// answers, so the page never sees a failed tick: over rows on screen it
  /// keeps them silently, and the error page is for the first read, a pull,
  /// and a tick over no rows.
  void _tickQueue() {
    if (_queueInFlight || !mounted) return;
    final read = _read;
    _queueInFlight = true;
    final service = ref.read(resolvedArrServiceProvider(widget.serviceType));
    service.getQueue().then<void>(
      (rows) {
        // Superseded by a pull or a reload, which has its own read.
        if (read != _read) return;
        _queueInFlight = false;
        if (!mounted) return;
        setState(() {
          _future = Future.value(rows);
        });
      },
      onError: (Object error) {
        if (read != _read) return;
        _queueInFlight = false;
        if (!mounted || _lastQueue != null) return;
        setState(() {
          _future = Future.error(error);
        });
      },
    );
  }

  void _selectWanted(WantedSegment segment) {
    if (_wantedSegment == segment) return;
    setState(() {
      _wantedSegment = segment;
      _movieQualityProfiles = null;
      _future = _load();
    });
    _writeView(segment);
  }

  /// Puts the list just chosen in the location, the one place a door names a
  /// list. Without it the location kept the door's view after the user moved:
  /// the same door tapped again went to the location it already held, so the
  /// tab stayed on the list the user had picked, not the one the row names.
  /// The rebuild this causes finds the segment already chosen and reads
  /// nothing twice. Outside a router (a widget test) the pill only moves.
  void _writeView(WantedSegment segment) {
    if (GoRouter.maybeOf(context) == null) return;
    final uri = GoRouterState.of(context).uri;
    final view = switch (segment) {
      WantedSegment.cutoffUnmet => WantedView.cutoff,
      WantedSegment.missing => WantedView.missing,
    };
    context.go(
      uri
          .replace(
            queryParameters: {...uri.queryParameters, 'view': view.query},
          )
          .toString(),
    );
  }

  /// Where this tab's artwork is read from: the lens's connection, at the
  /// address it is reached at now. The same reading `watchMusicReach` makes.
  _Reach _watchReach() {
    final lens = ref.watch(activeInstanceProvider(_service))?.id ?? '';
    final route = ref.watch(connectionRouteProvider(lens));
    final (baseUrl, apiKey, _) = ref.watch(
      currentSettingsProvider.select((s) => s.artworkKeyOf(lens, route)),
    );
    return (baseUrl: baseUrl, apiKey: apiKey, instanceId: lens);
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(_service);
    if (!configured) {
      return NotConfiguredPlaceholder.forService(_service);
    }

    // The request is held in state, so moving the instance lens would
    // otherwise leave the previous server's rows on screen under the new
    // connection's label.
    ref.listen(activeInstanceProvider(_service), (previous, next) {
      if (previous?.id == next?.id) return;
      _reload();
    });

    final reach = _watchReach();
    final future = _future ??= _load();
    return AmbientScaffold(
      accent: _service.accent,
      body: RefreshIndicator(
        // Awaited: `_reload` is synchronous, so returning straight from it
        // snapped the spinner away before the new request had left the device.
        // A failed read is drawn by the page itself, so the pull does not
        // raise it again.
        onRefresh: () async {
          _reload();
          try {
            await _future;
          } catch (_) {}
        },
        child: VisibilityPoller(
          id: 'activity.arr.queue.${widget.serviceType.name}',
          interval: arrQueueInterval,
          enabled: widget.mode == ArrTabMode.queue,
          onTick: _tickQueue,
          child: FutureBuilder<List<dynamic>>(
            future: future,
            builder: (context, snapshot) => _content(context, snapshot, reach),
          ),
        ),
      ),
    );
  }

  EdgeInsets _padding(BuildContext context) => EdgeInsets.fromLTRB(
    // The rows stand in the reading well on a wide window; 0 on a phone.
    ServiceTabWell.insetOf(context),
    // The inset is part of the room the host's bands take: the band consumes
    // it, so the tab bar under it sits an inset lower than `topPadding` alone
    // says, and nothing here (no `SafeArea`, no app bar) takes it off first.
    widget.topPadding + MediaQuery.paddingOf(context).top,
    ServiceTabWell.insetOf(context),
    FloatingNavBarMetrics.getScrollViewBottomPadding(context),
  );

  Widget _pills() => SelectionPills<WantedSegment>(
    values: WantedSegment.values,
    selected: _wantedSegment,
    labelBuilder: (segment) => segment.label,
    onSelected: _selectWanted,
  );

  /// Wraps a single non-list state in its own scroll view.
  ///
  /// Every branch of [_content] owns its scrollable rather than being dropped
  /// into one shared `ListView(children:)`, for two reasons. Pull-to-refresh
  /// needs something scrollable beneath it in *every* state, including empty
  /// and error where there is nothing to scroll. And the data branch has to be
  /// free to build lazily, which it cannot do from inside a parent that has
  /// already committed to building all of its children.
  Widget _single(BuildContext context, Widget child) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: _padding(context),
    children: [if (widget.mode == ArrTabMode.wanted) _pills(), child],
  );

  Widget _content(
    BuildContext context,
    AsyncSnapshot<List<dynamic>> snapshot,
    _Reach reach,
  ) {
    final service = ref.read(resolvedArrServiceProvider(widget.serviceType));
    // A Queue re-read keeps the rows it has until the answer comes, so the
    // tick does not blank the list every fifteen seconds.
    final keepRows = widget.mode == ArrTabMode.queue && snapshot.hasData;
    if (widget.mode == ArrTabMode.queue && snapshot.hasData) {
      _lastQueue = snapshot.data;
    }
    if (snapshot.connectionState == ConnectionState.waiting && !keepRows) {
      final partial = _partial;
      // The newest page is on screen while the older ones are read, with the
      // same skeleton rows under it that stood in for the whole list.
      if (widget.mode == ArrTabMode.history && partial != null) {
        return _rows(
          context,
          _childrenFor(partial, service, reach: reach),
          tail: AppSkeleton.listRows(count: 2),
        );
      }
      return _single(context, AppSkeleton.listRows(count: 6));
    }
    if (snapshot.hasError) {
      final partial = _partial;
      // The pages that did arrive stay: what the person was reading is not
      // taken from them for a page that failed. The loading rows give way to
      // a notice saying so, and its Retry reads the history again.
      if (widget.mode == ArrTabMode.history && partial != null) {
        return _rows(
          context,
          _childrenFor(partial, service, reach: reach),
          tail: InlineErrorRetry.flush(
            message: sectionFailureMessage(
              _service,
              snapshot.error,
              consequence: 'the rest of the history did not arrive',
            ),
            error: snapshot.error,
            service: _service,
            instanceId: ref.read(activeInstanceProvider(_service))?.id,
            onRetry: _reload,
          ),
        );
      }
      return _single(
        context,
        AppErrorState(
          error: snapshot.error!,
          service: _service,
          onRetry: _reload,
        ),
      );
    }

    final items = snapshot.data ?? const <dynamic>[];
    if (items.isEmpty) {
      final view = switch (widget.mode) {
        ArrTabMode.queue => ArrTabView.queue,
        ArrTabMode.history => ArrTabView.history,
        ArrTabMode.wanted => _isCutoff ? ArrTabView.cutoff : ArrTabView.missing,
      };
      final words = arrTabEmptyWords(
        view,
        widget.serviceType,
        service: _service.title,
      );
      return _single(
        context,
        AppEmptyState(
          icon: switch (widget.mode) {
            ArrTabMode.queue => Symbols.download_done_rounded,
            ArrTabMode.history => Symbols.history_rounded,
            ArrTabMode.wanted => Symbols.manage_search_rounded,
          },
          title: words.title,
          message: words.message,
        ),
      );
    }

    // Sonarr's Wanted list is episodes, and a flat wall of them is unreadable:
    // which series, which season, how many. The grouped rendering is the
    // same one `/activity` uses.
    if (widget.mode == ArrTabMode.wanted &&
        widget.serviceType == ServiceType.series) {
      return _single(
        context,
        SonarrWantedHierarchy(
          items: items,
          service: service as SonarrService,
          isCutoff: _isCutoff,
          posterUrlOf: (record) => arrRecordPosterUrl(
            record,
            baseUrl: reach.baseUrl,
            apiKey: reach.apiKey,
          ),
        ),
      );
    }

    // A Radarr cutoff row has to name the profile whose cutoff it is failing,
    // or "cutoff unmet" is a claim with no referent.
    if (widget.mode == ArrTabMode.wanted &&
        widget.serviceType == ServiceType.movies &&
        _isCutoff) {
      _movieQualityProfiles ??= _loadMovieQualityProfiles(
        service as RadarrService,
      );
      return FutureBuilder<Map<int, String>>(
        future: _movieQualityProfiles,
        builder: (context, profileSnapshot) => _rows(
          context,
          _childrenFor(
            items,
            service,
            reach: reach,
            qualityProfiles: profileSnapshot.data ?? const <int, String>{},
          ),
        ),
      );
    }

    return _rows(context, _childrenFor(items, service, reach: reach));
  }

  /// The lazy list of the rows. The list stays a `ListView.builder` and never
  /// builds a day's rows in one `Column`: `_load` goes through
  /// `_fetchAllPages`, which will hand back up to 12,500 history records (250 a
  /// page, 50 pages), and a `Column` of them inside a `ListView` has no
  /// viewport culling. The pills ride as row zero so the list stays one
  /// scrollable rather than a header glued above a second one.
  Widget _rows(BuildContext context, List<Widget> children, {Widget? tail}) {
    final hasPills = widget.mode == ArrTabMode.wanted;
    final leading = hasPills ? 1 : 0;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _padding(context),
      itemCount: children.length + leading + (tail == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (hasPills && index == 0) return _pills();
        if (tail != null && index == children.length + leading) return tail;
        return children[index - leading];
      },
    );
  }

  /// The rows of [records] for this tab's mode, one widget per lazy-list
  /// entry: a day heading, a slab segment, or a queue item.
  List<Widget> _childrenFor(
    List<dynamic> records,
    ArrActivityMixin service, {
    required _Reach reach,
    Map<int, String> qualityProfiles = const {},
  }) {
    return switch (widget.mode) {
      ArrTabMode.queue => [
        for (final value in records)
          QueueItemTile(
            item: _recordOf(value),
            serviceType: widget.serviceType,
          ),
      ],
      ArrTabMode.history || ArrTabMode.wanted => _cachedRows(
        records,
        service,
        reach: reach,
        qualityProfiles: qualityProfiles,
      ),
    };
  }

  List<Widget> _cachedRows(
    List<dynamic> records,
    ArrActivityMixin service, {
    required _Reach reach,
    required Map<int, String> qualityProfiles,
  }) {
    final cached = _cache;
    final lastRecord = records.isEmpty ? null : records.last;
    if (cached != null &&
        cached.length == records.length &&
        (identical(cached.source, records) ||
            identical(cached.lastRecord, lastRecord)) &&
        cached.mode == widget.mode &&
        cached.cutoff == _isCutoff &&
        identical(cached.service, service) &&
        identical(cached.profiles, qualityProfiles) &&
        cached.reach == reach) {
      return cached.children;
    }

    final children = widget.mode == ArrTabMode.history
        ? _historyChildren(records, reach: reach)
        : _wantedChildren(
            records,
            service,
            reach: reach,
            qualityProfiles: qualityProfiles,
          );
    _cache = _RowsCache(
      source: records,
      length: records.length,
      lastRecord: lastRecord,
      mode: widget.mode,
      cutoff: _isCutoff,
      service: service,
      profiles: qualityProfiles,
      reach: reach,
      children: children,
    );
    return children;
  }

  /// History: one row per folded download, under a heading per local day.
  ///
  /// Fed a page at a time: [_histFolder] consumes only the records since the
  /// last page, and the groups nothing reached keep the item they had.
  List<Widget> _historyChildren(
    List<dynamic> records, {
    required _Reach reach,
  }) {
    final items = _histItemsFor(records);
    final days = serviceHistoryDays(items, now: DateTime.now());
    return [
      for (final day in days) ...[
        ActivitySectionHeading(title: day.label, meta: '${day.items.length}'),
        for (final (index, item) in day.items.indexed)
          ActivitySlabSegment(
            first: index == 0,
            last: index == day.items.length - 1,
            child: ServiceHistoryRow(
              item: item,
              posterUrl: arrRecordPosterUrl(
                item.records.first,
                baseUrl: reach.baseUrl,
                apiKey: reach.apiKey,
              ),
              service: _service,
              instanceId: reach.instanceId,
              divided: index > 0,
            ),
          ),
      ],
    ];
  }

  /// The folded items of [records], feeding [_histFolder] only the records
  /// since it last ate (a fresh folder when the prefix is not the records it
  /// ate: a new read, another service type).
  List<ServiceHistoryItem> _histItemsFor(List<dynamic> records) {
    var folder = _histFolder;
    final prefixOk =
        folder != null &&
        folder.type == widget.serviceType &&
        _histFedCount <= records.length &&
        (_histFedCount == 0 ||
            identical(records[_histFedCount - 1], _histLastFed));
    if (!prefixOk) {
      folder = _histFolder = ServiceHistoryFolder(widget.serviceType);
      _histFedCount = 0;
      _histLastFed = null;
    }
    if (_histFedCount < records.length) {
      folder.add(records.sublist(_histFedCount));
      _histLastFed = records.last;
      _histFedCount = records.length;
    }
    return folder.items;
  }

  /// Wanted, movies and music: one slab per section, with a heading for the
  /// sections that have a name. Sonarr and the cutoff of Lidarr share the
  /// same shape: one unheaded slab.
  List<Widget> _wantedChildren(
    List<dynamic> records,
    ArrActivityMixin service, {
    required _Reach reach,
    required Map<int, String> qualityProfiles,
  }) {
    final sections = serviceWantedSections(
      records,
      widget.serviceType,
      cutoff: _isCutoff,
      now: DateTime.now(),
      qualityProfiles: qualityProfiles,
    );
    return [
      for (final section in sections) ...[
        if (section.title case final title?)
          ActivitySectionHeading(title: title, meta: '${section.items.length}'),
        for (final (index, item) in section.items.indexed)
          ActivitySlabSegment(
            first: index == 0,
            last: index == section.items.length - 1,
            child: _wantedRow(item, service, reach: reach, divided: index > 0),
          ),
      ],
    ];
  }

  Widget _wantedRow(
    ServiceWantedItem item,
    ArrActivityMixin service, {
    required _Reach reach,
    required bool divided,
  }) {
    final canSearch =
        extractWantedItemId(widget.serviceType, item.record) != null;
    // Readarr has no interactive release search (`release_search_target.dart`),
    // so a book's row offers the automatic search alone rather than a sheet
    // that would open on nothing.
    final canChooseRelease =
        canSearch && widget.serviceType != ServiceType.books;
    return ServiceWantedRow(
      item: item,
      posterUrl: arrRecordPosterUrl(
        item.record,
        baseUrl: reach.baseUrl,
        apiKey: reach.apiKey,
      ),
      service: _service,
      instanceId: reach.instanceId,
      divided: divided,
      onAutoSearch: canSearch
          ? () => runWantedAutoSearch(
              context,
              service,
              widget.serviceType,
              item.record,
            )
          : null,
      onInteractiveSearch: canChooseRelease
          ? () => showWantedInteractiveSearch(
              context,
              ref,
              widget.serviceType,
              item.record,
            )
          : null,
    );
  }

  Future<Map<int, String>> _loadMovieQualityProfiles(
    RadarrService service,
  ) async {
    final profiles = await service.getQualityProfiles();
    final mapped = <int, String>{};
    for (final profile in profiles) {
      final id = intOrNull(profile['id']);
      final name = stringOrNull(profile['name']);
      if (id != null && name != null) mapped[id] = name;
    }
    return mapped;
  }
}

Map<String, dynamic> _recordOf(dynamic value) => value is Map<String, dynamic>
    ? value
    : Map<String, dynamic>.from(value as Map);
