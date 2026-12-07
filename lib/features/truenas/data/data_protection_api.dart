import 'package:cupola/features/truenas/data/storage_api.dart';
import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/data_protection.dart';

/// Data-protection tasks: periodic snapshots, replication, cloud sync, rsync,
/// and scrub tasks. Each kind maps to its own RPC namespace via
/// [TrueNasTaskKind].
class TrueNasDataProtectionApi extends TrueNasApiBase {
  const TrueNasDataProtectionApi(super.client);

  Future<List<TrueNasProtectionTask>> getTasks(TrueNasTaskKind kind) =>
      queryList(
        kind.queryMethod,
        (json) => TrueNasProtectionTask.fromJson(kind, json),
      );

  /// Enables/disables a task. Scrub and periodic snapshot tasks use `enabled`.
  Future<void> setEnabled(TrueNasTaskKind kind, int id, bool enabled) =>
      client.call(kind.updateMethod, [
        id,
        {'enabled': enabled},
      ]);

  /// Runs [task] now.
  ///
  /// The RPC *and* its parameters differ per kind, so this takes the whole task
  /// rather than a bare id:
  /// * replication / rsync: `<namespace>.run(id)`, a job we wait on.
  /// * cloud sync: `cloudsync.sync(id)`, a job. (`cloudsync.run` does not
  ///   exist; sending it made every "Run now" fail server-side.)
  /// * snapshot: `pool.snapshottask.run(id)`, fire-and-forget.
  /// * scrub: the pool's scrub started now, through [TrueNasStorageApi.startScrub]
  ///   (`pool.scrub.scrub`, START), keyed by *pool name*, not by task id. Not
  ///   `pool.scrub.run`, whose threshold skips a pool scrubbed recently. A scrub
  ///   runs for hours, so the call is fire-and-forget; the UI does not wait.
  Future<dynamic> run(TrueNasProtectionTask task) {
    switch (task.kind) {
      case TrueNasTaskKind.replication:
      case TrueNasTaskKind.cloudSync:
      case TrueNasTaskKind.rsync:
        return client.callJob(task.kind.runMethod, [task.id]);
      case TrueNasTaskKind.snapshot:
        return client.call(task.kind.runMethod, [task.id]);
      case TrueNasTaskKind.scrub:
        final pool = task.poolName;
        if (pool == null || pool.isEmpty) {
          throw const TrueNasException('Scrub task is missing its pool name');
        }
        return TrueNasStorageApi(client).startScrub(pool);
    }
  }

  Future<void> delete(TrueNasTaskKind kind, int id) =>
      client.call(kind.deleteMethod, [id]);
}
