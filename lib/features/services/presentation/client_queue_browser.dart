import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/status/read_age.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/domain/download_queue_sort.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/client_queue_frame.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

class _ClientQueueSortPanel extends StatelessWidget {
  const _ClientQueueSortPanel({
    required this.sort,
    required this.options,
    required this.reverse,
    required this.onSort,
    required this.onReverse,
  });

  final DownloadQueueSort sort;
  final List<DownloadQueueSort> options;
  final bool reverse;
  final ValueChanged<DownloadQueueSort> onSort;
  final ValueChanged<bool> onReverse;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: room.door,
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          side: BorderSide(color: room.hair),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final fields = [
              _sortField(
                context,
                label: 'Sort by',
                value: sort,
                choices: {for (final value in options) value: value.label},
                onChanged: onSort,
              ),
              _sortField(
                context,
                label: 'Direction',
                value: reverse,
                choices: {false: sort.forwardLabel, true: sort.reverseLabel},
                onChanged: onReverse,
              ),
            ];
            return constraints.maxWidth < 255 ||
                    MediaQuery.textScalerOf(context).scale(14) > 20
                ? Column(children: fields)
                : Row(
                    children: [
                      Expanded(child: fields.first),
                      const SizedBox(width: AppSpacing.l),
                      Expanded(child: fields.last),
                    ],
                  );
          },
        ),
      ),
    );
  }

  Widget _sortField<T>(
    BuildContext context, {
    required String label,
    required T value,
    required Map<T, String> choices,
    required ValueChanged<T> onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      Semantics(
        label: label,
        child: DropdownButton<T>(
          icon: const Icon(Symbols.arrow_drop_down_rounded),
          value: value,
          isExpanded: true,
          items: [
            for (final entry in choices.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(entry.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
      ),
    ],
  );
}

/// The searchable, grouped queue shared by download services. Screens supply
/// the daemon's data and commands. This widget only changes display order.
class ClientQueueBrowser<T> extends StatefulWidget {
  const ClientQueueBrowser({
    super.key,
    required this.service,
    required this.value,
    required this.sections,
    required this.sectionOf,
    required this.matches,
    required this.sorts,
    required this.sortValue,
    required this.rowBuilder,
    required this.summary,
    required this.countLabel,
    required this.onRefresh,
    required this.onRetry,
    required this.emptyTitle,
    this.topPadding = 0,
    this.noun = 'jobs',
    this.searchHint = 'Search jobs',
    this.actions,
    this.band,
    this.extraFilters,
    this.hasExternalFilter = false,
  });

  final ServiceKey service;
  final AsyncValue<List<T>> value;
  final List<String> sections;
  final String Function(T row) sectionOf;
  final bool Function(T row, String query) matches;
  final List<DownloadQueueSort> sorts;
  final Object? Function(T row, DownloadQueueSort sort) sortValue;
  final Widget Function(
    BuildContext context,
    T row,
    String section,
    DownloadQueueSort sort,
  )
  rowBuilder;
  final String? summary;
  final String Function(int count) countLabel;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final String emptyTitle;
  final double topPadding;
  final String noun;
  final String searchHint;
  final Widget? actions;
  final Widget? band;
  final Widget? extraFilters;
  final bool hasExternalFilter;

  @override
  State<ClientQueueBrowser<T>> createState() => _ClientQueueBrowserState<T>();
}

class _ClientQueueBrowserState<T> extends State<ClientQueueBrowser<T>> {
  String? _section;
  String _query = '';
  late DownloadQueueSort _sort = widget.sorts.first;
  bool _reverse = false;
  bool _sortOpen = false;
  bool _filtersOpen = false;

  @override
  void didUpdateWidget(ClientQueueBrowser<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The offered sorts can shrink while this page stays mounted (the queue
    // order sort goes once no torrent carries a queue priority): a sort the
    // dropdown no longer offers would leave it with a value among no items.
    if (!widget.sorts.contains(_sort)) {
      _sort = widget.sorts.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = widget.topPadding;
    final room = CupolaRoom.of(context);
    final well = ServiceTabWell.insetOf(context);
    final items = widget.value.whenOrNull(data: (data) => data);
    final query = _query.toLowerCase();
    final grouped = <String, List<T>>{};
    for (final row in items ?? <T>[]) {
      final section = widget.sectionOf(row);
      if ((_section == null || section == _section) &&
          widget.matches(row, query)) {
        (grouped[section] ??= []).add(row);
      }
    }
    final shown = grouped.values.fold(0, (sum, rows) => sum + rows.length);
    final direction = _reverse ? _sort.reverseLabel : _sort.forwardLabel;
    final narrowed =
        _section != null || _query.isNotEmpty || widget.hasExternalFilter;
    final changedOrder = _sort != widget.sorts.first || _reverse;
    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                if (topPadding > 0) SizedBox(height: topPadding),
                ?widget.band,
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.gutter + well,
              AppSpacing.m,
              AppSpacing.gutter + well,
              AppSpacing.gutter,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.actions case final actions?)
                    SectionHeader.flushAction(
                      title: 'Queue',
                      subtitle: widget.summary,
                      trailing: actions,
                    )
                  else
                    SectionHeader.flush(
                      title: 'Queue',
                      subtitle: widget.summary,
                    ),
                  const SizedBox(height: AppSpacing.m),
                  Row(
                    children: [
                      Expanded(
                        child: SearchBarHeader(
                          padding: EdgeInsets.zero,
                          hintText: widget.searchHint,
                          initialQuery: _query,
                          onQueryChanged: (_) {},
                          onTextChanged: (value) =>
                              setState(() => _query = value),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.m),
                      _toggle(
                        'Sort',
                        _sortOpen,
                        () => setState(() => _sortOpen = !_sortOpen),
                        hint: joinDisplayParts([_sort.label, direction]),
                      ),
                      if (widget.extraFilters != null)
                        IconButton(
                          tooltip: 'More filters',
                          isSelected: _filtersOpen || widget.hasExternalFilter,
                          onPressed: () =>
                              setState(() => _filtersOpen = !_filtersOpen),
                          icon: const Icon(Symbols.tune_rounded),
                        ),
                    ],
                  ),
                  if (_sortOpen) ...[
                    const SizedBox(height: AppSpacing.m),
                    _ClientQueueSortPanel(
                      options: widget.sorts,
                      sort: _sort,
                      reverse: _reverse,
                      onSort: (value) => setState(() {
                        _sort = value;
                        _reverse = false;
                      }),
                      onReverse: (value) => setState(() => _reverse = value),
                    ),
                  ],
                  if (_filtersOpen) ?widget.extraFilters,
                  const SizedBox(height: AppSpacing.m),
                  Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      _filter(null),
                      for (final section in widget.sections) _filter(section),
                      if (_section != null &&
                          !widget.sections.contains(_section))
                        _filter(_section),
                    ],
                  ),
                  if ((narrowed && items != null) || changedOrder)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        joinDisplayParts([
                          if (narrowed && items != null)
                            shown == 1 ? '1 match' : '$shown matches',
                          if (changedOrder) _sort.label,
                          if (changedOrder) direction,
                        ]),
                        style: AppType.caption.copyWith(
                          color: room.inkSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (grouped.isEmpty)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: well),
              sliver: clientRowsSliver<List<T>, T>(
                service: widget.service,
                value: widget.value,
                rowsOf: (_) => const [],
                emptyTitle: narrowed
                    ? 'No matching ${widget.noun}'
                    : widget.emptyTitle,
                rowBuilder: (context, row) => widget.rowBuilder(
                  context,
                  row,
                  widget.sectionOf(row),
                  _sort,
                ),
                consequence: 'the queue is not shown',
                onRetry: widget.onRetry,
              ),
            ),
          for (final section in widget.sections)
            if (grouped[section] case final rows?)
              ClientQueueGroupSliver(
                title: section,
                subtitle: widget.countLabel(rows.length),
                rows: _sort.orderRows(
                  rows,
                  (row) => widget.sortValue(row, _sort),
                  reverse: _reverse,
                ),
                rowBuilder: (BuildContext context, T row) =>
                    widget.rowBuilder(context, row, section, _sort),
              ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: FloatingNavBarMetrics.getScrollViewBottomPadding(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filter(String? section) => ChoiceChip(
    label: Text(section ?? 'All'),
    selected: section == _section,
    onSelected: (_) => setState(() => _section = section),
  );

  Widget _toggle(
    String label,
    bool open,
    VoidCallback toggle, {
    String? hint,
  }) => OutlinedButton(
    onPressed: toggle,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(44, 44),
      visualDensity: VisualDensity.standard,
    ),
    child: Semantics(hint: hint, expanded: open, child: Text(label)),
  );
}

class ClientQueueGroupSliver<T> extends StatelessWidget {
  const ClientQueueGroupSliver({
    super.key,
    required this.title,
    required this.subtitle,
    required this.rows,
    required this.rowBuilder,
  });

  final String title;
  final String subtitle;
  final List<T> rows;
  final Widget Function(BuildContext context, T item) rowBuilder;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final well = ServiceTabWell.insetOf(context);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter + well,
        0,
        AppSpacing.gutter + well,
        AppSpacing.gutter,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.m),
              child: SectionHeader.flush(title: title, subtitle: subtitle),
            ),
          ),
          DecoratedSliver(
            decoration: ShapeDecoration(
              color: room.door,
              shape: RoundedSuperellipseBorder(
                borderRadius: BorderRadius.circular(AppRadius.group),
                side: BorderSide(color: room.hair),
              ),
            ),
            sliver: SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.l,
                AppSpacing.l,
                AppSpacing.l,
                0,
              ),
              sliver: SliverList.separated(
                itemCount: rows.length,
                separatorBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.l),
                  child: Divider(height: 1, color: room.hair),
                ),
                itemBuilder: (context, index) =>
                    rowBuilder(context, rows[index]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String? clientQueueSummary(
  String? count,
  AsyncValue<List<ServiceKpi>> figures, {
  required bool delayed,
}) {
  final download = figures.hasError
      ? null
      : figures.value
            ?.where((figure) => figure.label == 'Download')
            .firstOrNull;
  final summary = joinDisplayParts([
    count,
    if (!delayed && download != null && !download.isUnavailable)
      '${download.value} down',
  ]);
  return summary.isEmpty ? null : summary;
}

/// Keeps the last-known readout beside the band that explains its age.
Widget? clientQueueBand({
  required ServiceKey service,
  required ServiceSummary? failed,
  required Duration? silentFor,
  required Duration? staleAge,
  required AsyncValue<List<ServiceKpi>> figures,
  required VoidCallback onRefresh,
}) {
  if (failed == null && staleAge == null) return null;
  return Column(
    children: [
      if (failed != null)
        FaultBand.fromSummary(
          summary: failed,
          since: silentFor,
          onRetry: onRefresh,
        )
      else
        FaultBand.stale(
          age: staleAge!,
          detail: queueStaleDetail(service),
          onRefresh: onRefresh,
        ),
      ServiceKpiPeek(kpis: queueRailOf(figures, stale: true), service: service),
    ],
  );
}
