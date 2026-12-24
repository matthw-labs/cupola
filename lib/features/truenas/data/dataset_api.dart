import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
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

  /// Top-level datasets with nested `children` (a tree per pool). Only the
  /// properties the list reads (used, volsize): without the limit the
  /// middleware reads every ZFS and user property of every dataset, which
  /// times out on a server with many datasets.
  Future<List<TrueNasDataset>> getDatasetTree() =>
      queryList('pool.dataset.query', TrueNasDataset.fromJson, [
        const <dynamic>[],
        {
          'extra': {
            'flat': false,
            'properties': ['used', 'volsize'],
            'retrieve_user_props': false,
          },
        },
      ], truenasHeavyReadTimeout);

  /// One dataset with all its properties and user properties, without its
  /// subtree: the page reads no `children`, and the default would send every
  /// dataset below it.
  Future<TrueNasDataset?> getDataset(String id) =>
      queryFirst('pool.dataset.query', TrueNasDataset.fromJson, [
        [
          ['id', '=', id],
        ],
        {
          'extra': {'retrieve_children': false},
        },
      ]);

  /// Whether [id] has child datasets. One id read with the subtree, the
  /// properties and the user properties all off: the answer is a single row
  /// or none, cheap on a server with many datasets.
  Future<bool> hasChildDatasets(String id) async {
    final rows = await queryRawList('pool.dataset.query', [
      [
        ['id', '^', '$id/'],
      ],
      {
        'extra': {
          'flat': true,
          'retrieve_children': false,
          'properties': <String>[],
          'retrieve_user_props': false,
        },
        'select': ['id'],
        'limit': 1,
      },
    ]);
    return rows.isNotEmpty;
  }

  Future<void> createDataset(Map<String, dynamic> payload) =>
      client.call('pool.dataset.create', [payload]);

  Future<void> updateDataset(String id, Map<String, dynamic> patch) =>
      client.call('pool.dataset.update', [id, patch]);

  /// Deletes a dataset with its snapshots and the datasets under it, always
  /// `recursive` as TrueNAS's own page sends it. Without it ZFS refuses a
  /// dataset that has a snapshot, and on 25.04 and 25.10 that refusal comes
  /// after the server has already deleted the shares and tasks on it.
  Future<dynamic> deleteDataset(String id) =>
      client.call('pool.dataset.delete', [
        id,
        {'recursive': true},
      ], truenasDatasetDeleteTimeout);

  /// What uses [dataset]: its shares, apps, VMs and tasks, one entry per
  /// service with the names under it (`pool.dataset.attachments`, the same
  /// shape on 25.04 and 25.10).
  Future<List<TrueNasDatasetAttachment>> getAttachments(String dataset) =>
      queryList('pool.dataset.attachments', TrueNasDatasetAttachment.fromJson, [
        dataset,
      ], truenasHeavyReadTimeout);

  /// `filesystem.stat` of [path] (a dataset's mountpoint): owner, mode bits
  /// and whether an access list is set.
  Future<TrueNasFileStat> statPath(String path) =>
      fetchObject('filesystem.stat', TrueNasFileStat.fromJson, [path]);

  /// The snapshots of [dataset], names only, newest name first.
  ///
  /// `select: ['name']` is the one shape the middleware reads fast. On 25.10
  /// `pool.snapshot.query` passes straight to `zfs.snapshot.query`, and only
  /// `select == ['name']` with filters on name, pool or dataset takes the fast
  /// path, which walks this dataset alone. Any other shape, `createtxg` included,
  /// takes the general path: it walks every snapshot on the system and filters
  /// in Python, which timed out on a 25.10.6 server with many snapshots. The
  /// fast path applies `select` before any ordering, so the rows carry the name
  /// alone, in ZFS hash order. That is why the server cannot sort them, and why
  /// the rows are sorted on the client by name (see
  /// [snapshotsByNameNewestFirst]), as TrueNAS's own snapshot page does on 25.10.
  /// The used space and creation date come from [getSnapshotDetail], one row
  /// at a time.
  ///
  /// `pool.snapshot.query` is not yet verified against a live 25.10 server:
  /// the 25.10 path is written from the middleware's source, and the e2e tier
  /// exercises only the 25.04 namespace. A failure here reads as the dataset
  /// page's own retry, while the rest of the page still reads.
  Future<List<TrueNasSnapshot>> getSnapshots(
    String dataset, {
    required TrueNasSnapshotNamespace namespace,
  }) async {
    final snapshots = await queryList(
      '${namespace.prefix}.query',
      TrueNasSnapshot.fromJson,
      [
        [
          ['dataset', '=', dataset],
        ],
        {
          'select': ['name'],
        },
      ],
      truenasHeavyReadTimeout,
    );
    return snapshotsByNameNewestFirst(snapshots);
  }

  /// One snapshot with its used space and creation date. The `id` filter
  /// reads that snapshot alone; `properties` limits what is read for it.
  /// Null when nothing matched.
  Future<TrueNasSnapshot?> getSnapshotDetail(
    String id, {
    required TrueNasSnapshotNamespace namespace,
  }) => queryFirst('${namespace.prefix}.query', TrueNasSnapshot.fromJson, [
    [
      ['id', '=', id],
    ],
    {
      'extra': {
        'properties': ['used', 'creation'],
      },
    },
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
