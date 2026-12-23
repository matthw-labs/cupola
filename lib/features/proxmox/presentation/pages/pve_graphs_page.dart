import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/line_area_chart.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_read.dart';

/// One graph: its lines, by the names Proxmox records them under.
class PveGraph {
  const PveGraph(this.title, this.lines, this.unit, {this.ceiling});

  final String title;

  /// The name of each figure and what it is called.
  final Map<String, String> lines;
  final PveGraphUnit unit;

  /// The figure the lines are a part of, said beside them.
  final String? ceiling;
}

enum PveGraphUnit {
  share,
  bytes,
  speed,
  plain;

  /// The least the axis reaches, so a machine at rest is a flat line near zero
  /// and not a mountain range one percent tall.
  double get least => switch (this) {
    share => 0.04,
    bytes || speed => 4096,
    plain => 1,
  };

  String words(double value) => switch (this) {
    share => formatPercent(value * 100),
    bytes => formatBytes(value.round()),
    speed => formatBytesPerSecond(value.round()),
    plain => value.toStringAsFixed(2),
  };
}

const pveGuestGraphs = [
  PveGraph('CPU', {'cpu': 'In use'}, PveGraphUnit.share),
  PveGraph('Memory', {'mem': 'In use'}, PveGraphUnit.bytes, ceiling: 'maxmem'),
  PveGraph('Network', {'netin': 'In', 'netout': 'Out'}, PveGraphUnit.speed),
  PveGraph('Disk', {
    'diskread': 'Read',
    'diskwrite': 'Written',
  }, PveGraphUnit.speed),
  PveGraph('Pressure', {
    'pressurecpusome': 'CPU',
    'pressurememorysome': 'Memory',
    'pressureiosome': 'Disk',
  }, PveGraphUnit.share),
];

const pveNodeGraphs = [
  PveGraph('CPU', {
    'cpu': 'In use',
    'iowait': 'Waiting for disks',
  }, PveGraphUnit.share),
  PveGraph('Load', {'loadavg': 'Load average'}, PveGraphUnit.plain),
  PveGraph(
    'Memory',
    {'memused': 'In use', 'arcsize': 'ZFS cache'},
    PveGraphUnit.bytes,
    ceiling: 'memtotal',
  ),
  PveGraph(
    'Swap',
    {'swapused': 'In use'},
    PveGraphUnit.bytes,
    ceiling: 'swaptotal',
  ),
  PveGraph('Network', {'netin': 'In', 'netout': 'Out'}, PveGraphUnit.speed),
  PveGraph(
    'Root disk',
    {'rootused': 'In use'},
    PveGraphUnit.bytes,
    ceiling: 'roottotal',
  ),
  PveGraph('Pressure', {
    'pressurecpusome': 'CPU',
    'pressurememorysome': 'Memory',
    'pressureiosome': 'Disk',
  }, PveGraphUnit.share),
];

const pveStorageGraphs = [
  PveGraph('Space', {'used': 'In use'}, PveGraphUnit.bytes, ceiling: 'total'),
];

/// What Proxmox recorded of a guest, a node or a storage, from the last hour to
/// the last year.
class PveGraphsPage extends ConsumerStatefulWidget {
  PveGraphsPage.guest({super.key, required PveGuest guest})
    : path = '${guest.ref.path}/rrddata',
      subject = guest.name,
      graphs = pveGuestGraphs;

  const PveGraphsPage.node({super.key, required String node})
    : path = '/nodes/$node/rrddata',
      subject = node,
      graphs = pveNodeGraphs;

  const PveGraphsPage.storage({
    super.key,
    required String node,
    required String storage,
  }) : path = '/nodes/$node/storage/$storage/rrddata',
       subject = storage,
       graphs = pveStorageGraphs;

  final String path;
  final String subject;
  final List<PveGraph> graphs;

  @override
  ConsumerState<PveGraphsPage> createState() => _PveGraphsPageState();
}

class _PveGraphsPageState extends ConsumerState<PveGraphsPage> {
  var _span = PveSpan.hour;
  var _peaks = false;

  @override
  Widget build(BuildContext context) => PvePushedPage(
    title: 'Graphs',
    summary: Text(widget.subject),
    onRefresh: () async => ref.invalidate(pveReadProvider),
    children: (context) => [
      SelectionPills<PveSpan>(
        values: PveSpan.values,
        selected: _span,
        padding: EdgeInsets.zero,
        labelBuilder: (span) => span.label,
        onSelected: (span) => setState(() => _span = span),
      ),
      const SizedBox(height: AppSpacing.m),
      // Over a day and more each point stands for a while of its own.
      SelectionPills<bool>(
        values: const [false, true],
        selected: _peaks,
        padding: EdgeInsets.zero,
        labelBuilder: (peaks) => peaks ? 'Highest' : 'Average',
        onSelected: (peaks) => setState(() => _peaks = peaks),
      ),
      const SizedBox(height: AppSpacing.l),
      PveRead(
        query: PveQuery(widget.path, {
          'timeframe': _span.name,
          'cf': _peaks ? 'MAX' : 'AVERAGE',
        }),
        consequence: 'the graphs are not shown',
        builder: (context, body) {
          final samples = PveSample.listFromJson(body);
          final drawn = [
            for (final graph in widget.graphs)
              if (_has(graph, samples)) _GraphCard(graph, samples),
          ];
          return drawn.isEmpty
              ? const [PveQuiet('Proxmox recorded nothing in this time.')]
              : drawn;
        },
      ),
    ],
  );

  /// Whether there is anything to draw. A cache or a swap that is not there is
  /// zero from end to end, and says nothing.
  bool _has(PveGraph graph, List<PveSample> samples) {
    final always = const {'CPU', 'Memory', 'Network', 'Space'};
    return samples.any(
      (sample) => graph.lines.keys.any(
        (name) =>
            sample[name] != null &&
            (always.contains(graph.title) || sample[name]! > 0),
      ),
    );
  }
}

class _GraphCard extends StatelessWidget {
  const _GraphCard(this.graph, this.samples);

  final PveGraph graph;
  final List<PveSample> samples;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Two shades of ink and the blue of information: a line is told from
    // another by the legend, never by a colour that would mean a state.
    final inks = [
      scheme.onSurface,
      statusToneColor(scheme, StatusTone.info),
      scheme.onSurfaceVariant.withValues(alpha: 0.6),
    ];
    final lines = [
      for (final entry in graph.lines.entries)
        if (samples.any((sample) => (sample[entry.key] ?? 0) > 0) ||
            graph.lines.length == 1)
          entry,
    ];
    final shown = lines.isEmpty ? graph.lines.entries.toList() : lines;
    final ceiling = graph.ceiling == null
        ? null
        : samples.reversed
              .map((sample) => sample[graph.ceiling!])
              .nonNulls
              .firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.l),
      child: Semantics(
        container: true,
        label: _spoken(shown, ceiling),
        child: ExcludeSemantics(
          child: AppCard.surfaceOutlined(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ceiling == null
                      ? graph.title
                      : '${graph.title}\u00A0· of ${graph.unit.words(ceiling)}',
                  style: AppTheme.chrome(
                    context,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.m),
                LineAreaChart(
                  valueFormatter: graph.unit.words,
                  floor: 0,
                  ceiling: ceiling ?? graph.unit.least,
                  series: [
                    for (final (index, line) in shown.indexed)
                      ChartSeries(
                        label: line.value,
                        color: inks[index % inks.length],
                        points: [
                          for (final sample in samples)
                            Offset(
                              sample.at.millisecondsSinceEpoch / 1000,
                              sample[line.key] ?? double.nan,
                            ),
                        ],
                      ),
                  ],
                ),
                if (samples.length > 1) ...[
                  const SizedBox(height: AppSpacing.s),
                  Text(
                    _between(samples.first.at, samples.last.at),
                    style: theme.textTheme.labelSmall!.copyWith(
                      color: CupolaThemeColors.of(context).dimText,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// From when to when, in no more words than the time between them needs.
  static String _between(DateTime from, DateTime to) {
    if (DateUtils.isSameDay(from, to)) {
      return '${formatClockTime(from)} to ${formatClockTime(to)}';
    }
    return to.difference(from) > const Duration(days: 2)
        ? '${formatDayMonth(from)} to ${formatDayMonth(to)}'
        : '${formatDateTimeStamp(from)} to ${formatDateTimeStamp(to)}';
  }

  /// The last and the highest figure of each line: a picture says nothing to
  /// somebody who hears the page.
  String _spoken(List<MapEntry<String, String>> lines, double? ceiling) => [
    graph.title,
    for (final line in lines)
      if (samples.map((sample) => sample[line.key]).nonNulls.toList()
          case final figures when figures.isNotEmpty)
        '${line.value} ${graph.unit.words(figures.last)}, at most '
            '${graph.unit.words(figures.reduce(math.max))}',
    if (ceiling != null) 'of ${graph.unit.words(ceiling)}',
  ].join('. ');
}
