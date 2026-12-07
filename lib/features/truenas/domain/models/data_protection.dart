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

  /// The job's state as the app says it (`Running`, `Failed`), or null when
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

  const TrueNasProtectionTask({
    required this.kind,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.enabled,
    this.stateWord,
    this.poolName,
    this.isPull = false,
  });

  factory TrueNasProtectionTask.fromJson(
    TrueNasTaskKind kind,
    Map<String, dynamic> json,
  ) {
    final id = intOrNull(json['id']) ?? 0;
    String title;
    String subtitle;
    String? rawState;
    String? poolName;

    switch (kind) {
      case TrueNasTaskKind.snapshot:
        title = stringOrNull(json['dataset']) ?? 'Snapshot task';
        final schema = stringOrNull(json['naming_schema']) ?? '';
        final recursive = json['recursive'] == true ? '\u00A0· recursive' : '';
        subtitle = '$schema$recursive';
      case TrueNasTaskKind.replication:
        title = stringOrNull(json['name']) ?? 'Replication';
        subtitle =
            '${_word(json['direction'], directionWord)}\u00A0· '
            '${_word(json['transport'], transportWord)}';
        rawState = stringOrNull(mapOrNull(json['state'])?['state']);
      case TrueNasTaskKind.cloudSync:
        title = stringOrNull(json['description']) ?? 'Cloud sync';
        subtitle =
            '${_word(json['direction'], directionWord)}\u00A0· '
            '${stringOrNull(json['path']) ?? ''}';
        rawState = stringOrNull(mapOrNull(json['job'])?['state']);
      case TrueNasTaskKind.rsync:
        title = stringOrNull(json['path']) ?? 'Rsync task';
        final host = stringOrNull(json['remotehost']) ?? '';
        subtitle = '${_word(json['direction'], directionWord)}\u00A0· $host';
      case TrueNasTaskKind.scrub:
        poolName =
            stringOrNull(json['pool_name']) ??
            stringOrNull(mapOrNull(json['pool'])?['name']);
        title = poolName ?? 'Scrub';
        subtitle =
            stringOrNull(json['description']) ??
            'Threshold '
                '${intOrNull(json['threshold']) ?? '?'} days';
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
    );
  }
}

/// A raw TrueNAS value as its word, or nothing when the value is absent.
String _word(Object? raw, String Function(String) word) {
  final value = stringOrNull(raw);
  return value == null ? '' : word(value);
}
