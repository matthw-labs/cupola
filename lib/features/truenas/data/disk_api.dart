import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/domain/models/disk.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';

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

  /// The current temperature of each of [names], and on 25.10 the critical
  /// threshold TrueNAS reports for it (see [diskThresholdsOn]). A disk the
  /// reply does not name, or that reported none, reads as no temperature.
  ///
  /// The call is one positional list of names on both releases:
  /// `disk.temperatures(names)`. 25.10's second parameter,
  /// `include_thresholds`, defaults to false (`api/v25_10_0/disk.py:135-141`),
  /// so the thresholds ride only on a true there and a 25.04 server never sees
  /// the second argument. On 25.04 the second parameter is an `options` dict
  /// that defaults to `{}` (`schema/dict_schema.py:33-34`), so a bool sent
  /// there would fail. With thresholds on, a disk's value is `[temp_c, crit]`
  /// (`plugins/disk_/temperature.py:40-50`); without, a bare number.
  Future<Map<String, TrueNasDiskTemperature>> getTemperatures(
    List<String> names, {
    bool includeThresholds = false,
  }) async {
    if (names.isEmpty) return const {};
    final result =
        mapOrNull(
          await client.call('disk.temperatures', [
            names,
            if (includeThresholds) true,
          ], _temperatureTimeout),
        ) ??
        const {};
    return {
      for (final name in names)
        name: _temperatureOf(result[name], thresholds: includeThresholds),
    };
  }

  static TrueNasDiskTemperature _temperatureOf(
    Object? raw, {
    required bool thresholds,
  }) {
    if (thresholds && raw is List) {
      return TrueNasDiskTemperature(
        celsius: raw.isNotEmpty ? doubleOrNull(raw[0]) : null,
        critical: raw.length > 1 ? doubleOrNull(raw[1]) : null,
      );
    }
    return TrueNasDiskTemperature(celsius: doubleOrNull(raw));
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

/// Whether the release reports each disk's critical threshold with its
/// temperature: 25.10 onward (`include_thresholds`). Null, unreadable or
/// older versions get none, so a disk is never drawn hot on a guessed line.
bool diskThresholdsOn(TrueNasVersion? version) =>
    version != null && version >= const TrueNasVersion(25, 10);
