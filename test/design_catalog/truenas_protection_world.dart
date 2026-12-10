import 'package:cupola/features/truenas/data/truenas_ws_client.dart';

/// The data-protection tab's server, one map per scene. Times are built from
/// `DateTime.now()` minus a duration, so the relative words read the same on
/// every render. A read the map does not name answers nothing (an empty list).
Map<String, Object?> protectionWorld({
  List<Map<String, Object?>>? pools,
  List<Map<String, Object?>>? replication,
  List<Map<String, Object?>>? snapshots,
  List<Map<String, Object?>>? scrubs,
}) => {
  'pool.query': pools ?? const [],
  'replication.query': replication ?? const [],
  'pool.snapshottask.query': snapshots ?? const [],
  'pool.scrub.query': scrubs ?? const [],
  'cloudsync.query': const <Map<String, Object?>>[],
  'rsynctask.query': const <Map<String, Object?>>[],
  'system.version': 'TrueNAS-SCALE-25.04.1',
  'system.info': {'hostname': 'nas', 'version': '25.04.1'},
};

/// A TrueNAS date as the middleware sends it.
Map<String, Object?> truenasDate(DateTime at) => {
  r'$date': at.millisecondsSinceEpoch,
};

/// A pool row as `pool.query` answers it. [scanEnded] gives its last scrub,
/// finished then; without it the pool was never scrubbed. [scan] overrides
/// the whole scan object, for a paused scrub or a finished one whose error
/// count TrueNAS did not send.
Map<String, Object?> protectionPool({
  required int id,
  required String name,
  DateTime? scanEnded,
  String status = 'ONLINE',
  bool healthy = true,
  Map<String, Object?>? scan,
}) => {
  'id': id,
  'name': name,
  'status': status,
  'healthy': healthy,
  'size': 47960000000000,
  'allocated': 34300000000000,
  if (scan != null)
    'scan': scan
  else if (scanEnded != null)
    'scan': {
      'function': 'SCRUB',
      'state': 'FINISHED',
      'end_time': truenasDate(scanEnded),
      'errors': 0,
    },
};

/// A replication task. [state] is TrueNAS's job state; [at] its time.
Map<String, Object?> protectionReplication({
  required int id,
  required String name,
  required String state,
  DateTime? at,
  String? error,
  bool enabled = true,
  Map<String, Object?>? schedule,
  bool auto = false,
}) => {
  'id': id,
  'name': name,
  'direction': 'PUSH',
  'transport': 'SSH',
  'enabled': enabled,
  'auto': auto,
  'source_datasets': ['tank/media'],
  'target_dataset': 'backup/media',
  'schedule': schedule,
  'state': {
    'state': state,
    'datetime': ?(at == null ? null : truenasDate(at)),
    'error': ?error,
  },
};

/// A periodic snapshot task.
Map<String, Object?> protectionSnapshot({
  required int id,
  required String dataset,
  bool enabled = true,
  bool recursive = false,
  Map<String, Object?>? schedule,
  String? state,
  DateTime? at,
}) => {
  'id': id,
  'dataset': dataset,
  'recursive': recursive,
  'naming_schema': 'auto-%Y-%m-%d_%H-%M',
  'enabled': enabled,
  'lifetime_value': 2,
  'lifetime_unit': 'WEEK',
  'schedule': schedule,
  if (state != null)
    'state': {'state': state, if (at != null) 'datetime': truenasDate(at)},
};

/// A scrub task for a pool (the pool by name, as TrueNAS keys it).
Map<String, Object?> protectionScrub({
  required int id,
  required String pool,
  Map<String, Object?>? schedule,
}) => {
  'id': id,
  'pool_name': pool,
  'threshold': 35,
  'description': '',
  'enabled': true,
  'schedule': schedule,
};

/// Answers every read from the map it is given; nothing is written while a
/// scene is drawn.
class ProtectionCatalogBackend extends TrueNasWsClient {
  ProtectionCatalogBackend(this.world)
    : super(baseUrl: 'https://nas.catalog', apiKey: 'catalog');

  final Map<String, Object?> world;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => world[method];

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async => world[method];
}
