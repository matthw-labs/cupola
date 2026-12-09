import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/truenas/domain/models/truenas_models.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// The live figures of the TrueNAS Overview's Machine section: CPU, memory and
/// network, all derived from the newest reporting samples.
class TrueNasDashboardMetrics {
  final TrueNasReportingGraph? cpu;
  final TrueNasReportingGraph? memory;

  /// The ZFS ARC size (`arcsize`), which the kernel does not count as
  /// available memory.
  final TrueNasReportingGraph? arc;
  final TrueNasReportingGraph? network;

  /// The network sparkline series, derived once per fetch. Deriving it in the
  /// widget re-walked every sample on every rebuild, and the dashboard
  /// rebuilds on a timer.
  final List<double> networkSeries;

  /// Whether the reporting RPC answered. A successful response with no
  /// matching graph is still an answer; a transport failure is not.
  final bool answered;

  const TrueNasDashboardMetrics({
    this.cpu,
    this.memory,
    this.arc,
    this.network,
    this.networkSeries = const [],
    this.answered = true,
  });

  /// CPU busy fraction from the newest sample.
  ///
  /// TrueNAS 25.04 and later chart `truenas_cpu_usage.cpu`: a `cpu` series for
  /// the whole machine and one `cpuN` per core, each already a busy
  /// percentage (idle and iowait left out). 24.10 charts netdata's
  /// `system.cpu` by CPU state, read as one minus the idle share.
  double? get cpuUsage =>
      _aggregateCpu(cpu) ?? _busyFraction(cpu, idleLabel: 'idle');

  /// The fraction of [totalBytes] (the `physmem` of `system.info`) that
  /// services use, from the newest samples.
  ///
  /// TrueNAS 25.04 and later chart `truenas_meminfo.available` (the kernel's
  /// `MemAvailable`, one `available` series in bytes) and `arcsize`. The ZFS
  /// ARC is not in `MemAvailable` and grows into whatever RAM is idle, so
  /// `total - available` reads near full on any healthy NAS. Services are
  /// `total - available - arc`, the figure the TrueNAS dashboard's own memory
  /// widget calls Services. A chart split by state with a `used` series is
  /// read as its share.
  double? memoryUsage({int? totalBytes}) {
    if (memoryBreakdown(totalBytes: totalBytes) case final split?) {
      return split.usedFraction;
    }
    final available = _available;
    if (available != null && totalBytes != null && totalBytes > 0) {
      return (1 - available / totalBytes).clamp(0, 1).toDouble();
    }
    return _fractionOf(memory, matching: 'used');
  }

  /// Where [totalBytes] of memory are, from the newest samples: the split the
  /// TrueNAS dashboard's memory widget draws. Null unless both the
  /// `available` and the ARC series answered.
  TrueNasMemoryBreakdown? memoryBreakdown({int? totalBytes}) {
    final available = _available;
    final arcBytes = _newest(arc, 'size');
    if (available == null ||
        arcBytes == null ||
        totalBytes == null ||
        totalBytes <= 0) {
      return null;
    }
    final free = available.round().clamp(0, totalBytes);
    final zfsCache = arcBytes.round().clamp(0, totalBytes - free);
    return TrueNasMemoryBreakdown(
      total: totalBytes,
      services: totalBytes - free - zfsCache,
      zfsCache: zfsCache,
      free: free,
    );
  }

  /// The newest `available` sample. No machine has nothing available: a zero
  /// is a gap netdata filled in, and reads as no answer.
  double? get _available {
    final available = _newest(memory, 'available');
    return available != null && available > 0 ? available : null;
  }

  /// The machine-wide busy fraction of a per-core usage chart: its `cpu`
  /// series, or the mean of its `cpuN` series when the aggregate is missing.
  static double? _aggregateCpu(TrueNasReportingGraph? g) {
    final whole = _newest(g, 'cpu');
    if (whole != null) return (whole / 100).clamp(0, 1).toDouble();
    if (g == null || g.data.isEmpty) return null;
    final last = g.data.last;
    final labels = g.seriesLabels;
    final cores = <double>[
      for (var i = 0; i < labels.length; i++)
        if (_coreLabel.hasMatch(labels[i].toLowerCase()) &&
            (i + 1) < last.length &&
            last[i + 1] != null)
          last[i + 1]!,
    ];
    if (cores.isEmpty) return null;
    final mean = cores.reduce((a, b) => a + b) / cores.length;
    return (mean / 100).clamp(0, 1).toDouble();
  }

  static final _coreLabel = RegExp(r'^cpu\d+$');

  /// The newest value of the series labelled exactly [label], or null when
  /// the graph has no such series or no samples.
  static double? _newest(TrueNasReportingGraph? g, String label) {
    if (g == null || g.data.isEmpty) return null;
    final labels = g.seriesLabels;
    for (var i = 0; i < labels.length; i++) {
      if (labels[i].toLowerCase() != label) continue;
      final last = g.data.last;
      return (i + 1) < last.length ? last[i + 1] : null;
    }
    return null;
  }

  static double? _busyFraction(
    TrueNasReportingGraph? g, {
    required String idleLabel,
  }) {
    final idle = _fractionOf(g, matching: idleLabel);
    return idle == null ? null : (1 - idle).clamp(0, 1).toDouble();
  }

  /// Fraction of the newest sample carried by the series whose label contains
  /// [matching], or null when **no** series matches.
  ///
  /// Answering null rather than a number is the whole point. Netdata's
  /// `system.cpu` chart is a stacked percentage that *excludes* idle, so with
  /// no `idle` dimension the old arithmetic returned `total/total`, a flat
  /// 100% CPU on a completely idle box, and non-null, so the load-per-core
  /// fallback never got a chance to run. The memory side had the mirror bug:
  /// no `used` dimension meant `0/total`, a confident 0%. A metric we cannot
  /// compute has to say so.
  static double? _fractionOf(
    TrueNasReportingGraph? g, {
    required String matching,
  }) {
    if (g == null || g.data.isEmpty) return null;
    final last = g.data.last;
    final labels = g.seriesLabels;
    double total = 0;
    double matched = 0;
    var sawMatch = false;
    for (var i = 0; i < labels.length; i++) {
      final v = (i + 1) < last.length ? (last[i + 1] ?? 0) : 0;
      total += v;
      if (labels[i].toLowerCase().contains(matching)) {
        matched += v;
        sawMatch = true;
      }
    }
    if (!sawMatch || total <= 0) return null;
    return (matched / total).clamp(0, 1).toDouble();
  }
}

/// The machine's memory split three ways, in bytes, summing to [total].
class TrueNasMemoryBreakdown {
  final int total;

  /// What the system and its apps hold: neither free nor ZFS cache.
  final int services;

  /// The ZFS ARC, which gives memory back when something else needs it.
  final int zfsCache;
  final int free;

  const TrueNasMemoryBreakdown({
    required this.total,
    required this.services,
    required this.zfsCache,
    required this.free,
  });

  /// The share of [total] in use: services, without the cache.
  double get usedFraction => services / total;
}

/// How often the Machine figures are read again while the Overview is on
/// screen. The same as Unraid's two-figure poll: the rows are a list, not a
/// chart, and the reporting call runs on the NAS being measured.
const truenasMetricsInterval = Duration(seconds: 5);

/// Fetches the reporting graphs behind the Machine figures.
///
/// Best-effort: if the whole call fails, or an individual graph is missing,
/// the affected metric degrades to null rather than failing the section.
final truenasDashboardMetricsProvider =
    FutureProvider.autoDispose<TrueNasDashboardMetrics>((ref) async {
      ref.watch(truenasClientProvider);
      final reporting = ref.watch(truenasReportingApiProvider);

      // One WS round-trip for all four graphs, over the shortest window that
      // still feeds a sparkline; the gauges only ever read the last sample.
      List<TrueNasReportingGraph> graphs;
      var answered = true;
      try {
        graphs = await reporting.getLiveGraphs([
          'cpu',
          'memory',
          'arcsize',
          'interface',
        ]);
      } catch (_) {
        graphs = const [];
        answered = false;
      }

      TrueNasReportingGraph? byName(String name) {
        for (final g in graphs) {
          if (g.name.toLowerCase() == name) return g;
        }
        return null;
      }

      final network = byName('interface');
      return TrueNasDashboardMetrics(
        cpu: byName('cpu'),
        memory: byName('memory'),
        arc: byName('arcsize'),
        network: network,
        networkSeries: (network == null || network.seriesLabels.isEmpty)
            ? const []
            : network.series(0).map((p) => p.v ?? 0).toList(growable: false),
        answered: answered,
      );
    }, retry: noProviderRetry);

/// Reads [truenasDashboardMetricsProvider] again every [truenasMetricsInterval]
/// while the Overview is the page on screen (`poller` on its page), and never
/// while a read is still out.
final truenasMetricsPollProvider = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: 'truenas.metrics',
    interval: truenasMetricsInterval,
    onTick: () =>
        ref.readAgainUnlessInFlight([truenasDashboardMetricsProvider]),
  );
});
