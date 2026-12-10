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

  /// Pauses the running scrub of [poolName] (`zpool scrub -p`). A scrub can
  /// then be started again with [resumeScrub] or stopped with [stopScrub].
  ///
  /// `pool.scrub.scrub` with `PAUSE` runs `zpool scrub -p <pool>` on the
  /// server (`plugins/zfs_/pool_actions.py:28-36`, release/25.10.9).
  Future<void> pauseScrub(String poolName) =>
      client.call('pool.scrub.scrub', [poolName, 'PAUSE']);

  /// Stops the scrub of [poolName] where it is. The next scrub starts from the
  /// beginning (`pool.scrub.scrub` with `STOP` calls libzfs `stop_scrub`,
  /// `plugins/zfs_/pool_actions.py:24-25`, release/25.10.9).
  Future<void> stopScrub(String poolName) =>
      client.call('pool.scrub.scrub', [poolName, 'STOP']);

  /// Starts a paused scrub of [poolName] again: the same `START` a new scrub
  /// sends.
  ///
  /// The middleware has no separate resume. `START` calls libzfs
  /// `start_scrub` (`plugins/zfs_/pool_actions.py:12-23`, release/25.10.9),
  /// and the scrub job's loop stops at `scrub['pause']`
  /// (`plugins/pool_/scrub.py:199-206`). Whether libzfs resumes a paused scan
  /// rather than refusing it is not in this source and is not verified on a
  /// live 25.10 server, so the button says only that it starts the scrub
  /// again, never that it picks up where the pause left it.
  Future<void> resumeScrub(String poolName) => startScrub(poolName);
}
