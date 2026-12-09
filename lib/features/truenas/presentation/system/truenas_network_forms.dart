import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/network_api.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';
import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_settings_form.dart';

/// The host Cupola reaches TrueNAS at right now, for the Network page and its
/// forms: the reach of the active connection (`connectionReachProvider`), never
/// the saved address. Null when there is no connection or no address.
String? watchTrueNasReachedHost(WidgetRef ref) {
  final instance = ref.watch(activeInstanceProvider(ServiceKey.truenas));
  if (instance == null) return null;
  final url = ref.watch(connectionReachProvider(instance.id))?.url;
  return url == null ? null : reachedHost(url);
}

/// The fields of `This machine`: the name the machine answers to, and its
/// domain. A cleared domain is sent as `''`, which TrueNAS takes.
List<TrueNasSettingSection> trueNasThisMachineSections() => const [
  TrueNasSettingSection('Name and domain', [
    TrueNasTextField(
      key: 'hostname',
      label: 'Name',
      requiredValue: true,
      kind: TrueNasTextKind.address,
    ),
    TrueNasTextField(
      key: 'domain',
      label: 'Domain',
      emptyWhenCleared: true,
      kind: TrueNasTextKind.address,
    ),
  ]),
];

/// The fields of `The way out`. Each may be left empty, sent as `''`: a NAS
/// whose gateway and name servers come from DHCP holds none of them.
List<TrueNasSettingSection> trueNasWayOutSections() => const [
  TrueNasSettingSection('Gateways', [
    TrueNasTextField(
      key: 'ipv4gateway',
      kind: TrueNasTextKind.address,
      label: 'Gateway',
      emptyWhenCleared: true,
    ),
    TrueNasTextField(
      key: 'ipv6gateway',
      kind: TrueNasTextKind.address,
      label: 'IPv6 gateway',
      emptyWhenCleared: true,
    ),
  ]),
  TrueNasSettingSection('Name servers', [
    TrueNasTextField(
      key: 'nameserver1',
      kind: TrueNasTextKind.address,
      label: 'Name server 1',
      emptyWhenCleared: true,
    ),
    TrueNasTextField(
      key: 'nameserver2',
      kind: TrueNasTextKind.address,
      label: 'Name server 2',
      emptyWhenCleared: true,
    ),
    TrueNasTextField(
      key: 'nameserver3',
      kind: TrueNasTextKind.address,
      label: 'Name server 3',
      emptyWhenCleared: true,
    ),
  ]),
];

/// Writes the changed keys, then the form reads the config back.
Future<String?> trueNasNetworkSave(
  TrueNasNetworkApi api,
  Map<String, Object?> patch,
) async {
  await api.updateConfig(patch);
  return null;
}

/// The `This machine` form, opened on the config as it was read.
TrueNasSettingsForm trueNasThisMachineForm({
  required Map<String, Object?> config,
  required TrueNasNetworkApi api,
  required String? host,
}) => TrueNasSettingsForm(
  title: 'This machine',
  summary: 'TrueNAS\u00A0· Network',
  sections: trueNasThisMachineSections(),
  config: config,
  save: (patch) => trueNasNetworkSave(api, patch),
  reread: api.getConfigMap,
  invalidate: [truenasNetworkConfigProvider, truenasInterfacesProvider],
  reviewWarning: thisMachineWarning(
    host: host,
    hostname: config['hostname']?.toString(),
    domain: config['domain']?.toString(),
  ),
);

/// The `The way out` form, opened on the config as it was read.
TrueNasSettingsForm trueNasWayOutForm({
  required Map<String, Object?> config,
  required TrueNasNetworkApi api,
}) => TrueNasSettingsForm(
  title: 'The way out',
  summary: 'TrueNAS\u00A0· Network',
  sections: trueNasWayOutSections(),
  config: config,
  save: (patch) => trueNasNetworkSave(api, patch),
  reread: api.getConfigMap,
  invalidate: [truenasNetworkConfigProvider, truenasInterfacesProvider],
  reviewWarning: trueNasWayOutWarning,
);
