import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';

/// Network interface + global network configuration (`interface.*`,
/// `network.configuration.*`).
class TrueNasNetworkApi extends TrueNasApiBase {
  const TrueNasNetworkApi(super.client);

  Future<List<TrueNasInterface>> getInterfaces() =>
      queryList('interface.query', TrueNasInterface.fromJson);

  Future<TrueNasNetworkConfig> getConfig() => fetchObject(
    'network.configuration.config',
    TrueNasNetworkConfig.fromJson,
  );

  /// The config as a raw map: what the settings forms hold and read back.
  Future<Map<String, Object?>> getConfigMap() => fetchObject(
    'network.configuration.config',
    (json) => Map<String, Object?>.of(json),
  );

  /// Writes the changed keys of a network config. [patch] is the argument
  /// `network.configuration.update` takes (its `data`), with only the keys
  /// that change; an optional text that is cleared is sent as `''`, which the
  /// schema takes and `null` it refuses.
  Future<void> updateConfig(Map<String, Object?> patch) => client.call(
    'network.configuration.update',
    [patch],
    truenasConfigWriteTimeout,
  );

  /// The interface called [name] as TrueNAS holds it now, or null when there is
  /// none by that name.
  Future<TrueNasInterface?> interfaceNamed(String name) async {
    final rows = await queryList('interface.query', TrueNasInterface.fromJson, [
      [
        ['id', '=', name],
      ],
    ]);
    return rows.where((iface) => iface.name == name).firstOrNull;
  }

  /// Stages one interface's DHCP flag and whole alias list (`interface.update`,
  /// `[name, data]`). Nothing reaches the machine until [commitInterfaces].
  Future<void> updateInterface(
    String name, {
    required bool ipv4Dhcp,
    required List<TrueNasAlias> aliases,
  }) => client.call('interface.update', [
    name,
    {
      'ipv4_dhcp': ipv4Dhcp,
      'aliases': [for (final alias in aliases) alias.toJson()],
    },
  ]);

  /// Applies the staged changes with TrueNAS's own trial: it goes back on its
  /// own after [checkinTimeout] seconds unless the client checks in.
  Future<void> commitInterfaces({
    int checkinTimeout = trueNasTrialSeconds,
    bool rollback = true,
    Duration? timeout,
  }) => client.call('interface.commit', [
    {'rollback': rollback, 'checkin_timeout': checkinTimeout},
  ], timeout);

  /// Seconds left before TrueNAS goes back, or null when no trial waits.
  Future<int?> checkinWaiting({Duration? timeout}) async {
    final result = await client.call(
      'interface.checkin_waiting',
      const [],
      timeout,
    );
    return result is int ? result : null;
  }

  /// Keeps the trial's settings.
  Future<void> checkinInterfaces() => client.call('interface.checkin');

  /// Undoes the trial now, or the staged changes before a commit.
  Future<void> rollbackInterfaces() => client.call('interface.rollback');

  Future<bool> hasPendingInterfaceChanges() async =>
      await client.call('interface.has_pending_changes') == true;

  /// The gateway and name servers the next apply would wipe (25.10).
  Future<List<String>> networkConfigToBeRemoved() async {
    final result = await client.call('interface.network_config_to_be_removed');
    return [
      for (final item in result is List ? result : const <Object?>[])
        if (item is String) item,
    ];
  }

  /// Keeps the gateway and name servers through the apply (25.10): the
  /// argument is one object, the fields of `config` at its top level.
  ///
  /// [ipv4gateway] is left out when there is none to keep: the server is never
  /// sent an empty string for a gateway it does not hold.
  Future<void> saveNetworkConfig({
    String? ipv4gateway,
    Map<String, String> nameservers = const {},
  }) => client.call('interface.save_network_config', [
    {'ipv4gateway': ?ipv4gateway, ...nameservers},
  ]);
}
