import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/core/widgets/status_badge.dart';

/// The transfer summary at the top of a download service's Overview.
class DownloadServiceReadout extends StatelessWidget {
  const DownloadServiceReadout({
    super.key,
    required this.kpis,
    required this.torrent,
    this.lastKnown = false,
    this.activity = const [],
  });

  final AsyncValue<List<ServiceKpi>> kpis;
  final bool torrent;
  final bool lastKnown;
  final List<String> activity;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final scheme = Theme.of(context).colorScheme;
    final unavailable = lastKnown || kpis.hasError;
    final figures = unavailable ? const <ServiceKpi>[] : kpis.value ?? [];
    final download = figures
        .where((kpi) => kpi.label == 'Download' || kpi.label == 'Speed')
        .firstOrNull;
    final secondary = figures
        .where(
          (kpi) => torrent
              ? kpi.label == 'Upload'
              : kpi.label == 'Remaining' || kpi.label == 'Left',
        )
        .firstOrNull;
    final status = figures.where((kpi) => kpi.label == 'Status').firstOrNull;
    final estimate = figures.where((kpi) => kpi.label == 'ETA').firstOrNull;
    final facts = [
      ...activity,
      if (status != null && status.value != 'Active') status.value,
    ];
    final loading = !unavailable && kpis.isLoading && !kpis.hasValue;
    final main = _Figure(
      label: 'Download speed',
      value: download?.value,
      icon: Symbols.south_rounded,
      style: AppType.figureHero,
      loading: loading,
      valueScaler: TextScaleMetrics.displayScalerOf(context),
    );
    final side = _Figure(
      label: torrent ? 'Upload speed' : 'Left in queue',
      value: secondary?.value,
      icon: torrent ? Symbols.north_rounded : null,
      style: AppType.figure,
      loading: loading,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xs,
        AppSpacing.gutter,
        AppSpacing.gutter,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.gutter),
        decoration: ShapeDecoration(
          color: room.door,
          shape: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusSlab,
            side: BorderSide(color: room.hair),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 240 ||
                    MediaQuery.textScalerOf(context).scale(15) > 20) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      main,
                      const SizedBox(height: AppSpacing.l),
                      side,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(flex: 3, child: main),
                    const SizedBox(width: AppSpacing.m),
                    Expanded(
                      flex: 2,
                      child: Container(
                        padding: const EdgeInsetsDirectional.only(
                          start: AppSpacing.l,
                        ),
                        decoration: BoxDecoration(
                          border: BorderDirectional(
                            start: BorderSide(color: room.hair),
                          ),
                        ),
                        child: side,
                      ),
                    ),
                  ],
                );
              },
            ),
            if (unavailable ||
                (!loading && (facts.isNotEmpty || estimate != null))) ...[
              const SizedBox(height: AppSpacing.l),
              Divider(height: 1, color: room.hair),
              const SizedBox(height: AppSpacing.l),
              Wrap(
                spacing: AppSpacing.l,
                runSpacing: AppSpacing.xs,
                children: [
                  if (unavailable || facts.isNotEmpty)
                    Text(
                      unavailable
                          ? 'Current figures unavailable'
                          : joinDisplayParts(facts),
                      style: AppType.meta.copyWith(
                        color: status?.tone == StatusTone.warning
                            ? statusToneColor(
                                scheme,
                                StatusTone.warning,
                                surface: room.door,
                              )
                            : room.inkSecondary,
                      ),
                    ),
                  if (estimate case final kpi?)
                    Semantics(
                      label: kpi.semanticLabel,
                      excludeSemantics: true,
                      child: Text(
                        'ETA ${kpi.value}',
                        style: AppType.meta.copyWith(color: room.inkSecondary),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    required this.icon,
    required this.style,
    required this.loading,
    this.valueScaler,
  });

  final String label;
  final String? value;
  final IconData? icon;
  final TextStyle style;
  final bool loading;

  /// The value's text scale. A display role passes the display ceiling; the
  /// caption and unit stay on the reading scale.
  final TextScaler? valueScaler;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final parts = (value ?? ServiceKpi.unavailableValue).split(
      RegExp(r'[\s\u00A0]+'),
    );
    return Semantics(
      label: loading
          ? 'Loading ${label.toLowerCase()}'
          : '$label, ${value == null || value == ServiceKpi.unavailableValue ? 'unavailable' : value}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: DesignTokens.sizeIconXxs,
                  color: room.inkSecondary,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Flexible(
                child: Text(
                  label,
                  style: AppType.caption.copyWith(color: room.inkSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.m),
          if (loading)
            ShimmerPlaceholder.text(width: 72, height: 28)
          else
            // Two texts, not two spans: a paragraph has one text scale, and the
            // unit under the figure's own came out half the size of the one
            // beside the smaller figure.
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    parts.first,
                    style: style.copyWith(color: room.ink),
                    textScaler: valueScaler,
                  ),
                ),
                if (parts.length > 1) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    parts.skip(1).join(' '),
                    style: AppType.meta.copyWith(color: room.inkSecondary),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
