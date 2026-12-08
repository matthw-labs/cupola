import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

/// The kind of data-protection task, each backed by a distinct RPC namespace.
enum TrueNasTaskKind {
  snapshot('Snapshot tasks', 'pool.snapshottask'),
  replication('Replication', 'replication'),
  cloudSync('Cloud sync', 'cloudsync'),
  rsync('Rsync', 'rsynctask'),
  scrub('Scrub tasks', 'pool.scrub');

  final String label;
  final String namespace;
  const TrueNasTaskKind(this.label, this.namespace);

  String get queryMethod => '$namespace.query';
  String get deleteMethod => '$namespace.delete';
  String get updateMethod => '$namespace.update';

  /// The RPC that starts the task immediately.
  ///
  /// Most namespaces expose `<namespace>.run`, but cloud sync is the exception:
  /// the middleware method is `cloudsync.sync`; `cloudsync.run` does not exist
  /// and every "Run now" against it failed server-side.
  ///
  /// A scrub task starts through `pool.scrub.scrub` (see `TrueNasStorageApi.startScrub`):
  /// its own `pool.scrub.run` is the scheduled run, with a threshold this app
  /// does not send.
  String get runMethod => switch (this) {
    TrueNasTaskKind.cloudSync => 'cloudsync.sync',
    TrueNasTaskKind.scrub => 'pool.scrub.scrub',
    _ => '$namespace.run',
  };
}

/// A normalized data-protection task for list display + generic actions.
class TrueNasProtectionTask {
  final TrueNasTaskKind kind;
  final int id;
  final String title;
  final String subtitle;
  final bool enabled;

  /// The job's state as the app says it (`In progress`, `Failed`), or null when
  /// the task has no job to report.
  final TrueNasWord? stateWord;

  /// The pool a scrub task belongs to. `pool.scrub.run` is keyed by pool *name*
  /// (`run(name: str, threshold: int)`), not by task id, so the name has to
  /// survive parsing for "Run now" to work at all. Null for every other kind.
  final String? poolName;

  /// A replication task that pulls from a remote. TrueNAS gates changing or
  /// running one on its own role (`REPLICATION_TASK_WRITE_PULL`), so the
  /// capability gate needs the direction typed rather than only printed.
  final bool isPull;

  /// The last run's state as TrueNAS sent it (`FINISHED`, `ERROR`…), or null
  /// when the task has none. Replication and snapshot tasks keep it on
  /// `state`; cloud sync and rsync on `job`.
  final String? rawState;

  /// When the last run changed state, or null when TrueNAS gives no time.
  final DateTime? at;

  /// TrueNAS's failure text for the last run, in full, or null.
  final String? failure;

  /// The cron object (`minute`, `hour`, `dom`, `month`, `dow`, `begin`,
  /// `end`), or null when the task has no schedule.
  final Map<String, dynamic>? schedule;

  /// A snapshot task's retention (`lifetime_value` of `lifetime_unit`).
  final int? lifetimeValue;
  final String? lifetimeUnit;

  /// A snapshot task that snapshots the children of its dataset too.
  final bool recursive;

  /// A snapshot task's naming schema (`auto-%Y-%m-%d_%H-%M`), or null.
  final String? namingSchema;

  /// A replication that runs after each of its periodic snapshot tasks.
  final bool auto;

  /// The ids of the periodic snapshot tasks a replication follows.
  final List<int> periodicSnapshotIds;

  /// A scrub task's threshold in days, or null.
  final int? threshold;

  /// A replication's source datasets and target dataset.
  final List<String> sourceDatasets;
  final String? targetDataset;

  /// A cloud sync or rsync task's local path, and an rsync's remote host.
  final String? path;
  final String? remoteHost;

  /// A replication or a sync's raw `direction` (`PUSH`, `PULL`, `SYNC`…).
  final String? direction;

  /// A replication's raw `transport` (`SSH`, `SSH+NETCAT`, `LOCAL`).
  final String? transport;

  const TrueNasProtectionTask({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.enabled,
    this.stateWord,
    this.poolName,
    this.isPull = false,
    this.rawState,
    this.at,
    this.failure,
    this.schedule,
    this.lifetimeValue,
    this.lifetimeUnit,
    this.recursive = false,
    this.namingSchema,
    this.auto = false,
    this.periodicSnapshotIds = const [],
    this.threshold,
    this.sourceDatasets = const [],
    this.targetDataset,
    this.path,
    this.remoteHost,
    this.direction,
    this.transport,
  });

  factory TrueNasProtectionTask.fromJson(
    TrueNasTaskKind kind,
    Map<String, dynamic> json,
  ) {
    final id = intOrNull(json['id']) ?? 0;
    String title;
    String subtitle;
    String? rawState;
    DateTime? at;
    String? failure;
    String? poolName;
    final direction = stringOrNull(json['direction']);
    String? transport;
    String? path;
    String? remoteHost;
    final schedule = mapOrNull(json['schedule']);
    var lifetimeValue = intOrNull(json['lifetime_value']);
    var lifetimeUnit = stringOrNull(json['lifetime_unit']);
    var recursive = json['recursive'] == true;
    final auto = json['auto'] == true;
    final periodic = json['periodic_snapshot_tasks'];
    final periodicIds = periodic is List
        ? [
            for (final item in periodic)
              if (intOrNull(mapOrNull(item)?['id']) case final int periodicId)
                periodicId,
          ]
        : const <int>[];
    final sourceDatasets = <String>[
      for (final dataset in (json['source_datasets'] as List? ?? const []))
        if (stringOrNull(dataset) case final String name) name,
    ];
    final targetDataset = stringOrNull(json['target_dataset']);
    int? threshold;

    switch (kind) {
      case TrueNasTaskKind.snapshot:
        title = stringOrNull(json['dataset']) ?? 'Snapshot task';
        final schema = stringOrNull(json['naming_schema']) ?? '';
        final recursiveWord = recursive ? '\u00A0· recursive' : '';
        subtitle = '$schema$recursiveWord';
        final state = mapOrNull(json['state']);
        rawState = stringOrNull(state?['state']);
        at = _dateOrNull(state?['datetime']);
        failure = stringOrNull(state?['error']);
      case TrueNasTaskKind.replication:
        title = stringOrNull(json['name']) ?? 'Replication';
        subtitle =
            '${_word(json['direction'], directionWord)}\u00A0· '
            '${_word(json['transport'], transportWord)}';
        final state = mapOrNull(json['state']);
        rawState = stringOrNull(state?['state']);
        at = _dateOrNull(state?['datetime']);
        failure = stringOrNull(state?['error']);
        transport = stringOrNull(json['transport']);
      case TrueNasTaskKind.cloudSync:
        title = stringOrNull(json['description']) ?? 'Cloud sync';
        subtitle =
            '${_word(json['direction'], directionWord)}\u00A0· '
            '${stringOrNull(json['path']) ?? ''}';
        final job = mapOrNull(json['job']);
        rawState = stringOrNull(job?['state']);
        at = _dateOrNull(job?['time_finished']);
        failure = stringOrNull(job?['error']);
        path = stringOrNull(json['path']);
      case TrueNasTaskKind.rsync:
        title = stringOrNull(json['path']) ?? 'Rsync task';
        final host = stringOrNull(json['remotehost']) ?? '';
        subtitle = '${_word(json['direction'], directionWord)}\u00A0· $host';
        final job = mapOrNull(json['job']);
        rawState = stringOrNull(job?['state']);
        at = _dateOrNull(job?['time_finished']);
        failure = stringOrNull(job?['error']);
        path = stringOrNull(json['path']);
        remoteHost = stringOrNull(json['remotehost']);
      case TrueNasTaskKind.scrub:
        poolName =
            stringOrNull(json['pool_name']) ??
            stringOrNull(mapOrNull(json['pool'])?['name']);
        title = poolName ?? 'Scrub';
        subtitle =
            stringOrNull(json['description']) ??
            'Threshold '
                '${intOrNull(json['threshold']) ?? '?'} days';
        threshold = intOrNull(json['threshold']);
    }

    // The lifetime and recursion only mean something to a snapshot task.
    if (kind != TrueNasTaskKind.snapshot) {
      lifetimeValue = null;
      lifetimeUnit = null;
      recursive = false;
    }

    return TrueNasProtectionTask(
      kind: kind,
      id: id,
      title: title.isEmpty ? kind.label : title,
      subtitle: subtitle.trim().replaceAll(RegExp(r'^·\s*|\s*·$'), ''),
      enabled: json['enabled'] == true,
      stateWord: rawState == null ? null : jobStateWord(rawState),
      poolName: poolName,
      isPull:
          kind == TrueNasTaskKind.replication &&
          stringOrNull(json['direction'])?.toUpperCase() == 'PULL',
      rawState: rawState,
      at: at,
      failure: failure,
      schedule: schedule,
      lifetimeValue: lifetimeValue,
      lifetimeUnit: lifetimeUnit,
      recursive: recursive,
      namingSchema: stringOrNull(json['naming_schema']),
      auto: auto,
      periodicSnapshotIds: periodicIds,
      threshold: threshold,
      sourceDatasets: sourceDatasets,
      targetDataset: targetDataset,
      path: path,
      remoteHost: remoteHost,
      direction: direction,
      transport: transport,
    );
  }
}

/// A TrueNAS `{"$date": ms}` time, or null when the value is not one.
DateTime? _dateOrNull(Object? raw) {
  final ms = intOrNull(mapOrNull(raw)?[r'$date']);
  if (ms == null || ms <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
}

/// A raw TrueNAS value as its word, or nothing when the value is absent.
String _word(Object? raw, String Function(String) word) {
  final value = stringOrNull(raw);
  return value == null ? '' : word(value);
}
