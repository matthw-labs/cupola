import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';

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
  Future<void> updateConfig(Map<String, Object?> patch) =>
      client.call('network.configuration.update', [patch]);
}
