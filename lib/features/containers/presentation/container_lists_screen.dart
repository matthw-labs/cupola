import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/containers/presentation/widgets/container_tiles.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The Stacks tab: every Compose stack on the host in view, the ones the
/// manager made and the ones it only found running.
class ContainerStacksScreen extends ConsumerWidget {
  const ContainerStacksScreen({
    super.key,
    required this.service,
    this.topPadding = 0,
  });

  final ServiceKey service;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_configured(ref, service)) return _notConfigured(service);
    ref.watchWhileLive(context, containerPollingProvider(service));
    final reading = ref.watch(containerReadingProvider(service));
    final hostId = reading.value?.host?.id;
    return ServiceListPage<ManagedStack>(
      service: service,
      topPadding: topPadding,
      value: reading.whenDataKept((reading) => reading.snapshot.stacks),
      serviceName: '${service.title} stacks',
      emptyIcon: Symbols.layers_clear_rounded,
      emptyTitle: hostId == null ? _noHostTitle : 'No stacks here yet',
      emptyMessage: hostId == null
          ? _noHostMessage(service)
          : 'Compose stacks on this host will appear here.',
      onRetry: () => _readAgain(ref, service),
      summary: (stacks) =>
          stacksSummary(stacks, host: hostNameWhenSeveral(reading.value)),
      rowBuilder: (stack) => StackTile(
        key: ValueKey(stack.id),
        service: service,
        hostId: hostId!,
        stack: stack,
      ),
    );
  }
}

/// The Containers tab: every container on the host in view, in a stack or not.
class ContainersScreen extends ConsumerWidget {
  const ContainersScreen({
    super.key,
    required this.service,
    this.topPadding = 0,
  });

  final ServiceKey service;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_configured(ref, service)) return _notConfigured(service);
    ref.watchWhileLive(context, containerPollingProvider(service));
    final reading = ref.watch(containerReadingProvider(service));
    final hostId = reading.value?.host?.id;
    return ServiceListPage<ManagedContainer>(
      service: service,
      topPadding: topPadding,
      value: reading.whenDataKept((reading) => reading.snapshot.containers),
      serviceName: '${service.title} containers',
      emptyIcon: Symbols.deployed_code_rounded,
      emptyTitle: hostId == null ? _noHostTitle : 'No containers here yet',
      emptyMessage: hostId == null
          ? _noHostMessage(service)
          : 'Containers on this host will appear here.',
      onRetry: () => _readAgain(ref, service),
      summary: (containers) => containersSummary(
        containers,
        host: hostNameWhenSeveral(reading.value),
      ),
      rowBuilder: (container) => ContainerTile(
        key: ValueKey(container.id),
        service: service,
        hostId: hostId!,
        container: container,
        stackId: reading.value?.snapshot.stackOf(container)?.id,
      ),
    );
  }
}

/// The host in view, named only when there is another it could be mistaken for.
String? hostNameWhenSeveral(ContainerReading? reading) =>
    (reading?.hosts.length ?? 0) > 1 ? reading?.host?.name : null;

const _noHostTitle = 'No Docker host yet';

String _noHostMessage(ServiceKey service) =>
    'Add one in ${service.title} and its containers will appear here.';

bool _configured(WidgetRef ref, ServiceKey service) => ref.watch(
  currentSettingsProvider.select(
    (settings) => settings.isServiceConfigured(service),
  ),
);

Widget _notConfigured(ServiceKey service) => AmbientScaffold(
  accent: service.accent,
  body: SafeArea(
    bottom: false,
    child: NotConfiguredPlaceholder.forService(service),
  ),
);

void _readAgain(WidgetRef ref, ServiceKey service) {
  ref.invalidate(containerHostsProvider(service));
  ref.invalidate(containerReadingProvider(service));
}
