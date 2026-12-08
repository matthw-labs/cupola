import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';

/// Which RPC namespace a server keeps its snapshots under.
///
/// TrueNAS 25.04 and earlier serve them from `zfs.snapshot.*`. From 25.10 the
/// `zfs.snapshot` service is declared `private = True` (`plugins/zfs_/snapshot.py`
/// at tag TS-25.10.0), so the call fails over `/api/current`; the public
/// namespace there is `pool.snapshot.*` (`api/v25_10_0/pool_snapshot.py`).
enum TrueNasSnapshotNamespace {
  /// `zfs.snapshot.*`: 25.04 and earlier.
  zfs('zfs.snapshot'),

  /// `pool.snapshot.*`: 25.10 and later.
  pool('pool.snapshot');

  const TrueNasSnapshotNamespace(this.prefix);

  /// The method prefix every snapshot call of this namespace starts with.
  final String prefix;
}

/// The namespace a server's version reads. 25.10 is the first with the public
/// `pool.snapshot.*`, so everything below it keeps `zfs.snapshot.*`. A version
/// that does not parse gets `pool.snapshot.*`: every server this app meets
/// past 25.04 uses it, and the app's floor is 25.04, which the version gate
/// already checks.
TrueNasSnapshotNamespace snapshotNamespaceFor(TrueNasVersion? version) {
  if (version == null) return TrueNasSnapshotNamespace.pool;
  return version >= const TrueNasVersion(25, 10)
      ? TrueNasSnapshotNamespace.pool
      : TrueNasSnapshotNamespace.zfs;
}

/// Dataset / zvol / snapshot operations (`pool.dataset.*`, `zfs.snapshot.*` or
/// `pool.snapshot.*`, by the server's version: see [snapshotNamespaceFor]).
class TrueNasDatasetApi extends TrueNasApiBase {
  const TrueNasDatasetApi(super.client);

  /// Top-level datasets with nested `children` (a tree per pool).
  Future<List<TrueNasDataset>> getDatasetTree() =>
      queryList('pool.dataset.query', TrueNasDataset.fromJson, [
        const <dynamic>[],
        {
          'extra': {'flat': false},
        },
      ]);

  Future<TrueNasDataset?> getDataset(String id) =>
      queryFirst('pool.dataset.query', TrueNasDataset.fromJson, [
        [
          ['id', '=', id],
        ],
      ]);

  Future<void> createDataset(Map<String, dynamic> payload) =>
      client.call('pool.dataset.create', [payload]);

  Future<void> updateDataset(String id, Map<String, dynamic> patch) =>
      client.call('pool.dataset.update', [id, patch]);

  /// Deletes a dataset. [recursive] also removes child datasets/snapshots.
  Future<dynamic> deleteDataset(String id, {bool recursive = false}) =>
      client.call('pool.dataset.delete', [
        id,
        {'recursive': recursive},
      ]);

  /// What uses [dataset]: its shares, apps, VMs and tasks, one entry per
  /// service with the names under it (`pool.dataset.attachments`, the same
  /// shape on 25.04 and 25.10).
  Future<List<TrueNasDatasetAttachment>> getAttachments(String dataset) =>
      queryList('pool.dataset.attachments', TrueNasDatasetAttachment.fromJson, [
        dataset,
      ]);

  /// `filesystem.stat` of [path] (a dataset's mountpoint): owner, mode bits
  /// and whether an access list is set.
  Future<TrueNasFileStat> statPath(String path) =>
      fetchObject('filesystem.stat', TrueNasFileStat.fromJson, [path]);

  /// The snapshots of [dataset].
  ///
  /// `pool.snapshot.query` is not yet verified against a live 25.10 server:
  /// the 25.10 path is written from the middleware's source, and the e2e tier
  /// exercises only the 25.04 namespace. A failure here reads as the dataset
  /// page's own retry, while the rest of the page still reads.
  Future<List<TrueNasSnapshot>> getSnapshots(
    String dataset, {
    required TrueNasSnapshotNamespace namespace,
  }) => queryList('${namespace.prefix}.query', TrueNasSnapshot.fromJson, [
    [
      ['dataset', '=', dataset],
    ],
  ]);

  Future<void> createSnapshot(
    String dataset,
    String name, {
    required TrueNasSnapshotNamespace namespace,
    bool recursive = false,
  }) => client.call('${namespace.prefix}.create', [
    {'dataset': dataset, 'name': name, 'recursive': recursive},
  ]);

  Future<void> deleteSnapshot(
    String id, {
    required TrueNasSnapshotNamespace namespace,
  }) => client.call('${namespace.prefix}.delete', [id]);
}
