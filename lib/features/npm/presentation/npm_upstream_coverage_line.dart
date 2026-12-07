// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/npm/data/npm_upstream_probe.dart';

/// The probe's coverage, one plain sentence in the dim ink under the rows it
/// describes: `Upstreams checked from this device: 6 of 6 enabled hosts.`
///
/// Drawn by the Overview's Proxy hosts section and at the foot of the Proxy
/// hosts tab, so a partial column reads as partial in both places. Draws
/// nothing when no host was checked ([NpmUpstreamReport.coverage] is null).
class NpmUpstreamCoverageLine extends StatelessWidget {
  const NpmUpstreamCoverageLine({
    super.key,
    required this.report,
    this.padding = EdgeInsets.zero,
  });

  final NpmUpstreamReport? report;

  /// The caller's inset: the Overview's column is already inset, the tab's
  /// rows carry their own horizontal gutter.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final coverage = report?.coverage;
    if (coverage == null) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Text(
        coverage,
        style: AppType.meta.copyWith(
          color: CupolaThemeColors.of(context).dimText,
        ),
      ),
    );
  }
}

/// The gap a coverage line takes above itself, shared so both call sites
/// spend the same air.
const EdgeInsets npmUpstreamCoverageInset = EdgeInsets.only(top: AppSpacing.xs);
