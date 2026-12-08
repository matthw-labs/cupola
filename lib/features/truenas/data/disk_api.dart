import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';

/// Disk reads (`disk.query`, `disk.temperatures`, `disk.temperature_agg`).
///
/// Temperature is a read the middleware answers from its own cache, which it
/// refreshes at most every five minutes, and a 25.04 server polls each disk
/// through SMART, up to 15 seconds apiece, eight at a time. Hence the long
/// timeout on the temperature reads.
class TrueNasDiskApi extends TrueNasApiBase {
  const TrueNasDiskApi(super.client);

  static const _temperatureTimeout = Duration(seconds: 60);

  /// Every disk, with the pool each one is in (`extra.pools`).
  Future<List<TrueNasDisk>> getDisks() =>
      queryList('disk.query', TrueNasDisk.fromJson, [
        [],
        {
          'extra': {'pools': true},
        },
      ]);

  /// The current temperature of each of [names] in degrees Celsius, or null
  /// for a disk that reported none.
  ///
  /// One positional argument works on both middleware releases:
  /// `disk.temperatures(names)`. On 25.10 the second parameter,
  /// `include_thresholds`, defaults to false (`api/v25_10_0/disk.py:135-141`).
  /// On 25.04 the second parameter, `options`, is a `Dict` that defaults to
  /// `{}` (`schema/dict_schema.py:33-34`), so the cache and power mode take
  /// their defaults (`plugins/disk_/temperature.py:93-118`). Sending a bool
  /// or a dict in that slot would fail one release or the other.
  Future<Map<String, double?>> getTemperatures(List<String> names) async {
    if (names.isEmpty) return const {};
    final result =
        mapOrNull(
          await client.call('disk.temperatures', [names], _temperatureTimeout),
        ) ??
        const {};
    return {for (final name in names) name: doubleOrNull(result[name])};
  }

  /// The lowest, highest and mean temperature of each of [names] over the last
  /// [truenasTemperatureDays] days. A disk the server did not answer for is
  /// absent from the map.
  ///
  /// Unreliable on 25.04. Its `temperature_agg` starts the window at `now` and
  /// ends it `days` later (`plugins/disk_/temperature.py:123-133`), so it reads
  /// the future, where the chart has no data. It also matches the chart's
  /// identifier against the names without the split 25.10 does
  /// (`plugins/disk_/temperature.py:72` on 25.10), which matches only if 25.04's
  /// identifier is the bare name (not confirmed). The page draws an absent
  /// range as unknown figures. 25.10 reads the past window
  /// (`plugins/disk_/temperature.py:60-79`).
  Future<Map<String, TrueNasTemperatureRange>> getTemperatureRange(
    List<String> names, {
    int days = truenasTemperatureDays,
  }) async {
    if (names.isEmpty) return const {};
    final result =
        mapOrNull(
          await client.call('disk.temperature_agg', [
            names,
            days,
          ], _temperatureTimeout),
        ) ??
        const {};
    return {
      for (final entry in result.entries)
        if (mapOrNull(entry.value) case final row?)
          entry.key: TrueNasTemperatureRange(
            min: doubleOrNull(row['min']),
            max: doubleOrNull(row['max']),
            avg: doubleOrNull(row['avg']),
          ),
    };
  }
}
