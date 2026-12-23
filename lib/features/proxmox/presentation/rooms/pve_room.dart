import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Whether there is a Proxmox to read. Asked before any provider is watched.
bool watchPveConfigured(WidgetRef ref) => ref.watch(
  currentSettingsProvider.select(
    (settings) => settings.isServiceConfigured(ServiceKey.proxmox),
  ),
);

Widget pveNotConfigured() => AmbientScaffold(
  accent: ServiceKey.proxmox.accent,
  body: SafeArea(
    bottom: false,
    child: NotConfiguredPlaceholder.forService(ServiceKey.proxmox),
  ),
);

/// Reads the cluster and every open page of it again: what a pull does.
void readPveAgain(WidgetRef ref) {
  for (final source in pveSources) {
    ref.invalidate(source);
  }
}

/// A tab made of headings and cards, drawn from one reading of the cluster.
class PveRoom extends ConsumerWidget {
  const PveRoom({
    super.key,
    required this.name,
    required this.topPadding,
    required this.children,
  });

  /// `Proxmox storage`: what is missing when the cluster does not answer.
  final String name;
  final double topPadding;
  final List<Widget> Function(
    BuildContext context,
    WidgetRef ref,
    PveReading reading,
  )
  children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!watchPveConfigured(ref)) return pveNotConfigured();
    ref.watchWhileLive(context, pvePollingProvider);
    final value = ref.watch(pveReadingProvider);
    final well = ServiceTabWell.insetOf(context);
    final page = AsyncValueWidget<PveReading>(
      value: value,
      serviceName: name,
      silentService: ServiceKey.proxmox,
      onRetry: () => readPveAgain(ref),
      skeleton: const ListRowsShimmer(count: 6),
      data: (reading) => RefreshIndicator(
        onRefresh: () async {
          readPveAgain(ref);
          await Future<void>.delayed(AppAnimation.durationMd);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.gutter + well,
            0,
            AppSpacing.gutter + well,
            FloatingNavBarMetrics.getScrollViewBottomPadding(context),
          ),
          children: children(context, ref, reading),
        ),
      ),
    );
    return AmbientScaffold(
      accent: ServiceKey.proxmox.accent,
      body: Padding(
        padding: EdgeInsets.only(
          top: topPadding + MediaQuery.paddingOf(context).top,
        ),
        child: value.hasError && !value.hasValue
            ? AppScrollablePage(child: page)
            : page,
      ),
    );
  }
}
