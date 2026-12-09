import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/not_configured_placeholder.dart';
import 'package:cupola/core/widgets/selection_pills.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/activity/domain/global_activity_status.dart';
import 'package:cupola/features/activity/domain/wanted_segment.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_section.dart';
import 'package:cupola/features/activity/presentation/widgets/service_wanted_row.dart';
import 'package:cupola/features/readarr/domain/readarr_wanted.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/services/domain/wanted_view.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

enum ReadarrActivityMode { queue, wanted }

/// Readarr's queue and wanted tabs share the same raw *arr contract as the
/// other activity clients but do not have a ServiceType (the Activity screen
/// intentionally covers only the three actively maintained arr products).
///
/// **The Wanted tab is the shared one in all but its rows' builder**: the same
/// Missing / Cutoff unmet pills, each with the client's own read
/// (`getAllMissing`, `getAllCutoff`), and rows built by
/// `readarrWantedItem` for the same [ServiceWantedRow] the other three
/// draw. Readarr has no interactive release search
/// (`release_search_target.dart`), so its rows offer the automatic one alone.
class ReadarrActivityScreen extends ConsumerStatefulWidget {
  const ReadarrActivityScreen({
    super.key,
    required this.mode,
    this.topPadding = 0,
    this.view,
  });

  final ReadarrActivityMode mode;
  final double topPadding;

  /// The Wanted list to open on, from the location's `?view=`, so the
  /// Overview's cutoff row lands on Cutoff unmet as it does on the other three.
  final WantedView? view;

  @override
  ConsumerState<ReadarrActivityScreen> createState() =>
      _ReadarrActivityScreenState();
}

class _ReadarrActivityScreenState extends ConsumerState<ReadarrActivityScreen> {
  Future<List<dynamic>>? _future;
  WantedSegment _wantedSegment = WantedSegment.missing;

  @override
  void initState() {
    super.initState();
    _wantedSegment = _segmentOf(widget.view);
    if (ref
        .read(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.readarr)) {
      _future = _load();
    }
  }

  @override
  void didUpdateWidget(ReadarrActivityScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A door that names another list moves the same tab, which is not rebuilt:
    // the segment follows the location.
    final segment = _segmentOf(widget.view);
    if (widget.view == oldWidget.view ||
        widget.mode != ReadarrActivityMode.wanted ||
        segment == _wantedSegment) {
      return;
    }
    // Build-time assignment, not setState: this runs while the parent builds.
    _wantedSegment = segment;
    if (ref
        .read(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.readarr)) {
      _future = _load();
    }
  }

  static WantedSegment _segmentOf(WantedView? view) => switch (view) {
    WantedView.cutoff => WantedSegment.cutoffUnmet,
    WantedView.missing || null => WantedSegment.missing,
  };

  bool get _isCutoff => _wantedSegment == WantedSegment.cutoffUnmet;

  Future<List<dynamic>> _load() {
    final service = ref.read(readarrServiceProvider);
    return switch (widget.mode) {
      ReadarrActivityMode.queue => service.getQueue(),
      ReadarrActivityMode.wanted => switch (_wantedSegment) {
        WantedSegment.missing => service.getAllMissing(),
        WantedSegment.cutoffUnmet => service.getAllCutoff(),
      },
    };
  }

  // A block body: an arrow would hand `setState` the Future it assigns, which
  // debug builds refuse.
  void _reload() => setState(() {
    _future = _load();
  });

  void _selectWanted(WantedSegment segment) {
    if (_wantedSegment == segment) return;
    setState(() {
      _wantedSegment = segment;
      _future = _load();
    });
    _writeView(segment);
  }

  /// Puts the list just chosen in the location, as the shared Wanted tab does:
  /// the Overview's cutoff row and the pill then name the same list. Outside a
  /// router (a widget test) the pill only moves.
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

  Future<void> _searchBook(int bookId) async {
    try {
      await ref.read(readarrServiceProvider).searchBooks([bookId]);
      if (!mounted) return;
      SnackBarHelper.success(context, 'Readarr is searching for this book');
    } catch (error) {
      if (!mounted) return;
      SnackBarHelper.error(
        context,
        'Could not start a search in Readarr.',
        detail: error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.readarr);
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.readarr);
    }

    // The request is held in state, so moving the instance lens would
    // otherwise leave the previous server's rows on screen under the new
    // connection's label.
    ref.listen(activeInstanceProvider(ServiceKey.readarr), (previous, next) {
      if (previous?.id == next?.id) return;
      _reload();
    });

    final future = _future ??= _load();
    // The host's two bands and the status bar the upper one consumes: this
    // page has no `SafeArea` and no app bar to take the inset off first.
    final top = widget.topPadding + MediaQuery.paddingOf(context).top;
    final well = ServiceTabWell.insetOf(context);
    return AmbientScaffold(
      accent: ServiceKey.readarr.accent,
      body: RefreshIndicator(
        onRefresh: () async {
          _reload();
          await _future;
        },
        child: FutureBuilder<List<dynamic>>(
          future: future,
          builder: (context, snapshot) => _content(
            context,
            snapshot,
            well: well,
            top: top,
            instanceId: ref
                .read(activeInstanceProvider(ServiceKey.readarr))
                ?.id,
          ),
        ),
      ),
    );
  }

  Widget _pills() => SelectionPills<WantedSegment>(
    values: WantedSegment.values,
    selected: _wantedSegment,
    labelBuilder: (segment) => segment.label,
    onSelected: _selectWanted,
  );

  /// Wraps a single non-list state in its own scroll view, with the pills above
  /// it in Wanted so the list can still be changed while the read is out.
  Widget _single(
    BuildContext context,
    Widget child, {
    required double well,
    required double top,
  }) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(well, top, well, 0),
    children: [if (widget.mode == ReadarrActivityMode.wanted) _pills(), child],
  );

  Widget _content(
    BuildContext context,
    AsyncSnapshot<List<dynamic>> snapshot, {
    required double well,
    required double top,
    required String? instanceId,
  }) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return _single(
        context,
        AppSkeleton.listRows(count: 6),
        well: well,
        top: top,
      );
    }
    if (snapshot.hasError) {
      return _single(
        context,
        AppErrorState(
          error: snapshot.error!,
          onRetry: _reload,
          serviceName: ServiceKey.readarr.title,
          service: ServiceKey.readarr,
          instanceId: instanceId,
        ),
        well: well,
        top: top,
      );
    }
    final items = snapshot.data ?? const <dynamic>[];
    if (items.isEmpty) {
      final cutoff = _isCutoff;
      return _single(
        context,
        AppEmptyState(
          icon: widget.mode == ReadarrActivityMode.queue
              ? Icons.download_done_rounded
              : Icons.manage_search_rounded,
          title: switch (widget.mode) {
            ReadarrActivityMode.queue => 'Queue is empty',
            ReadarrActivityMode.wanted =>
              cutoff ? 'Everything meets its cutoff' : 'Nothing missing',
          },
          message: switch (widget.mode) {
            ReadarrActivityMode.queue =>
              'What Readarr is downloading shows up here.',
            ReadarrActivityMode.wanted =>
              cutoff
                  ? 'No book is waiting for a better copy.'
                  : 'Every monitored book that is out is in the library.',
          },
        ),
        well: well,
        top: top,
      );
    }

    if (widget.mode == ReadarrActivityMode.queue) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          well,
          top + AppSpacing.md,
          well,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        itemCount: items.length,
        separatorBuilder: (context, index) => const SizedBox(height: 4),
        itemBuilder: (context, index) => _ReadarrRecordTile(
          item: Map<String, dynamic>.from(items[index] as Map),
        ),
      );
    }

    final now = DateTime.now();
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        well,
        top,
        well,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      // The pills ride as row zero so the list stays one scrollable, exactly as
      // the shared Wanted tab draws them, and each row is built as it scrolls
      // in: Readarr answers a backlog of thousands of books.
      itemCount: items.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return _pills();
        final first = index == 1;
        final item = readarrWantedItem(
          items[index - 1],
          cutoff: _isCutoff,
          now: now,
        );
        if (item == null) return const SizedBox.shrink();
        return ActivitySlabSegment(
          first: first,
          last: index == items.length,
          child: ServiceWantedRow(
            item: item,
            posterUrl: '',
            service: ServiceKey.readarr,
            instanceId: instanceId ?? '',
            divided: !first,
            // Readarr has no interactive release search: the row offers the
            // automatic one alone rather than a sheet that never opens.
            onAutoSearch: switch (intOrNull(item.record['id'])) {
              final id? => () => _searchBook(id),
              null => null,
            },
          ),
        );
      },
    );
  }
}

/// One record of Readarr's queue: its artless plate, the book and author, and
/// where it stands.
class _ReadarrRecordTile extends StatelessWidget {
  const _ReadarrRecordTile({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final status = resolveQueueDisplayStatus(item);
    final theme = Theme.of(context);
    final author = mapOrNull(item['author']);
    final book = mapOrNull(item['book']);
    final title =
        stringOrNull(book?['title'] ?? item['title'] ?? item['sourceTitle']) ??
        stringOrNull(author?['authorName']) ??
        'Readarr record';
    final subtitle = [
      stringOrNull(author?['authorName'] ?? item['authorName']),
      stringOrNull(item['releaseTitle'] ?? item['quality']?['name']),
    ].whereType<String>().where((value) => value.isNotEmpty).join(dotSeparator);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: AppCard.outlined(
        padding: const EdgeInsets.all(12),
        semanticLabel: '$title, ${status.label}',
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.weight(FontWeight.w600),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  StatusBadge(info: status),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
