import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';

/// Storage pool operations (`pool.*`, `pool.scrub.*`).
class TrueNasStorageApi extends TrueNasApiBase {
  const TrueNasStorageApi(super.client);

  /// All pools, without topology (lighter, used for lists/KPIs).
  Future<List<TrueNasPool>> getPools() =>
      queryList('pool.query', TrueNasPool.fromJson);

  /// A single pool including its full topology.
  Future<TrueNasPool?> getPool(String name) =>
      queryFirst('pool.query', TrueNasPool.fromJson, [
        [
          ['name', '=', name],
        ],
        {
          'extra': {'topology': true},
        },
      ]);

  /// Starts a scrub of [poolName] now: the one call every "start a scrub"
  /// makes (the pool page, the Home card, and Data protection's "Run now" on a
  /// scrub task).
  ///
  /// Why `pool.scrub.scrub` with `START` and not `pool.scrub.run`:
  /// `pool.scrub.run(name, threshold)` is the call a scheduled scrub task
  /// makes. Its threshold skips a pool scrubbed within that many days, so it
  /// only starts a scrub "now" when the threshold is 0, and a 0 that is
  /// forgotten skips silently. `pool.scrub.scrub` takes a pool and an action
  /// and nothing else, so it starts at once; its START is exercised by the
  /// e2e tier. Not yet verified live against a 25.10 server; the same call
  /// is the only one this app makes for both versions.
  Future<void> startScrub(String poolName) =>
      client.call('pool.scrub.scrub', [poolName, 'START']);
}
