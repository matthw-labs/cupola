import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/dot_separator.dart';

/// TrueNAS's own values, as the app says them.
///
/// Each family is one pure function from the raw value the middleware sent to
/// the word the screen draws. A state takes the lexicon's word and its tone
/// (`Running` green, `Stopped` neutral, a crash or an error amber, never red);
/// a kind or a setting takes sentence case and the name people know (`SMB` for
/// `cifs`, `RAIDZ2`, `LZ4`). A value this build does not know is shown
/// sentence-cased: never upper-cased, never blank.
///
/// `test/features/truenas/domain/truenas_words_test.dart` pins every value of
/// every family, so a new TrueNAS release shows up as a test to extend.
typedef TrueNasWord = ({String label, StatusTone? tone});

/// The word for a value this build does not know: `openvpn_client` reads
/// `Openvpn client`. Blank input reads as the unknown-figure dash, never as
/// an empty label.
String trueNasSentenceCase(String raw) {
  final spaced = raw.trim().replaceAll('_', ' ').toLowerCase();
  if (spaced.isEmpty) return '—';
  return spaced[0].toUpperCase() + spaced.substring(1);
}

String _key(String raw) => raw.trim().toUpperCase();

TrueNasWord _state(String label, StatusTone? tone) =>
    (label: label, tone: tone);

/// `Running`, `Stopped`, `Crashed`… for an app's `state` (`app.query`).
TrueNasWord appStateWord(String raw) => switch (_key(raw)) {
  'RUNNING' => _state('Running', StatusTone.success),
  'STOPPED' => _state(StateWord.stopped.label, StateWord.stopped.tone),
  'DEPLOYING' => _state('Deploying', StatusTone.info),
  'CRASHED' => _state('Crashed', StatusTone.warning),
  _ => _state(trueNasSentenceCase(raw), null),
};

/// A container's `state` inside an app (`active_workloads.container_details`).
/// `crashed` is amber, a fault TrueNAS reported; `exited` reads as stopped.
TrueNasWord containerStateWord(String raw) => switch (_key(raw)) {
  'RUNNING' => _state('Running', StatusTone.success),
  'STARTING' => _state('Starting', StatusTone.info),
  'CREATED' => _state('Created', StateWord.stopped.tone),
  'EXITED' => _state(StateWord.stopped.label, StateWord.stopped.tone),
  'CRASHED' => _state('Crashed', StatusTone.warning),
  _ => _state(trueNasSentenceCase(raw), null),
};

/// An instance's `status`: Incus's own (`virt.instance.query`), or the
/// `status.state` of a classic VM or a container (`vm.query`,
/// `container.query`), which say `SUSPENDED` where Incus says `FROZEN`. A
/// container or a VM that failed reads `Failed`, the fault the lexicon already
/// carries.
TrueNasWord instanceStatusWord(String raw) => switch (_key(raw)) {
  'RUNNING' => _state('Running', StatusTone.success),
  'STOPPED' => _state(StateWord.stopped.label, StateWord.stopped.tone),
  'FROZEN' || 'SUSPENDED' => _state('Frozen', StateWord.stopped.tone),
  'STARTING' => _state('Starting', StatusTone.info),
  'STOPPING' || 'ABORTING' => _state('Stopping', StatusTone.info),
  'PENDING' => _state('Waiting', StatusTone.info),
  'ERROR' => _state(StateWord.failed.label, StateWord.failed.tone),
  _ => _state(trueNasSentenceCase(raw), null),
};

/// `VM` or `Container` for an instance's `type`.
String instanceTypeWord(String raw) => switch (_key(raw)) {
  'VM' => 'VM',
  'CONTAINER' => 'Container',
  _ => trueNasSentenceCase(raw),
};

/// How a classic VM's CPUs are laid out: `1 socket · 2 cores · 2 threads`,
/// the cores of each socket and the threads of each core.
String trueNasCpuLayout(({int sockets, int cores, int threads}) layout) {
  // Unbroken, so a narrow row wraps between two counts and never inside one.
  String count(int n, String one, String many) =>
      '$n\u00A0${n == 1 ? one : many}';
  return [
    count(layout.sockets, 'socket', 'sockets'),
    count(layout.cores, 'core', 'cores'),
    count(layout.threads, 'thread', 'threads'),
  ].join(dotSeparator);
}

/// A system service's `state` (`service.query`).
TrueNasWord serviceStateWord(String raw) => switch (_key(raw)) {
  'RUNNING' => _state('Running', StatusTone.success),
  'STOPPED' => _state(StateWord.stopped.label, StateWord.stopped.tone),
  _ => _state(trueNasSentenceCase(raw), null),
};

/// A system service's id (`cifs`) as the name people know it.
String serviceNameWord(String raw) => switch (raw.trim().toLowerCase()) {
  'cifs' => 'SMB',
  'nfs' => 'NFS',
  'iscsitarget' => 'iSCSI',
  'ssh' => 'SSH',
  'snmp' => 'SNMP',
  'ups' => 'UPS',
  'ftp' => 'FTP',
  'rsync' => 'rsync',
  's3' => 'S3',
  'webdav' => 'WebDAV',
  'nvmet' => 'NVMe-oF',
  'smartd' => 'S.M.A.R.T.',
  'netdata' => 'Netdata',
  'webshare' => 'WebShare',
  _ => trueNasSentenceCase(raw),
};

/// A scan's `state` on a pool (`pool.query`, `scan.state`).
TrueNasWord scanStateWord(String raw) => switch (_key(raw)) {
  'SCANNING' => _state('Scanning', StatusTone.info),
  'FINISHED' => _state('Finished', StatusTone.success),
  'CANCELED' ||
  'CANCELLED' => _state(StateWord.stopped.label, StateWord.stopped.tone),
  'PAUSED' => _state(StateWord.stopped.label, StateWord.stopped.tone),
  _ => _state(trueNasSentenceCase(raw), null),
};

/// A scan's `function`: `Scrub` or `Resilver`.
String scanFunctionWord(String raw) => switch (_key(raw)) {
  'SCRUB' => 'Scrub',
  'RESILVER' => 'Resilver',
  _ => trueNasSentenceCase(raw),
};

/// A vdev's `type` (`topology`), as ZFS writes its layout.
String vdevTypeWord(String raw) => switch (_key(raw)) {
  'DISK' => 'Disk',
  'MIRROR' => 'Mirror',
  'RAIDZ1' => 'RAIDZ1',
  'RAIDZ2' => 'RAIDZ2',
  'RAIDZ3' => 'RAIDZ3',
  'RAIDZ' => 'RAIDZ',
  'STRIPE' => 'Stripe',
  _ => trueNasSentenceCase(raw),
};

/// A topology category's key (`data`, `log`, `cache`, `spare`, `special`,
/// `dedup`): the heading a pool's vdevs are grouped under.
String topologyCategoryWord(String raw) => switch (raw.trim().toLowerCase()) {
  'data' => 'Data',
  'log' => 'Log',
  'cache' => 'Cache',
  'spare' => 'Spare',
  'special' => 'Special',
  'dedup' => 'Dedup',
  _ => trueNasSentenceCase(raw),
};

/// A dataset's `type`: `Dataset` for a filesystem, `Volume` for a zvol.
String datasetTypeWord(String raw) => switch (_key(raw)) {
  'FILESYSTEM' => 'Dataset',
  'VOLUME' => 'Volume',
  _ => trueNasSentenceCase(raw),
};

/// A dataset's `compression`: `Off`, or the algorithm's own name (`LZ4`,
/// `ZSTD`, `GZIP-9`).
String compressionWord(String raw) {
  final key = _key(raw);
  if (key == 'OFF') return 'Off';
  final algorithm = RegExp(
    r'^(LZ4|ZSTD|GZIP|ZLE|LZJB)(-\d+)?$',
  ).firstMatch(key);
  if (algorithm != null) return key;
  return trueNasSentenceCase(raw);
}

/// A dataset's `deduplication`: `On`, `Off`, `Verify`.
String dedupWord(String raw) => switch (_key(raw)) {
  'ON' => 'On',
  'OFF' => 'Off',
  'VERIFY' => 'Verify',
  _ => trueNasSentenceCase(raw),
};

/// The state of a data-protection job (a replication or a cloud sync):
/// `In progress`, `Succeeded`, `Failed`, `Stopped`, `Waiting`, `Not run yet`.
/// `SUCCESS` reads as `Succeeded`; `HOLD` as `Waiting`.
TrueNasWord jobStateWord(String raw) => switch (_key(raw)) {
  'RUNNING' => _state('In progress', StatusTone.info),
  'WAITING' || 'PENDING' || 'HOLD' => _state('Waiting', StatusTone.info),
  'FINISHED' || 'SUCCESS' => _state('Succeeded', StatusTone.success),
  'ERROR' || 'FAILED' => _state(StateWord.failed.label, StateWord.failed.tone),
  'ABORTED' => _state(StateWord.stopped.label, StateWord.stopped.tone),
  'NEVER' => _state('Not run yet', StateWord.stopped.tone),
  _ => _state(trueNasSentenceCase(raw), null),
};

/// A replication's `direction`.
String directionWord(String raw) => switch (_key(raw)) {
  'PUSH' => 'Push',
  'PULL' => 'Pull',
  _ => trueNasSentenceCase(raw),
};

/// A replication's `transport`: the names of the protocols as people write
/// them.
String transportWord(String raw) => switch (_key(raw)) {
  'SSH' => 'SSH',
  'SSH+NETCAT' => 'SSH + netcat',
  'LOCAL' => 'Local',
  _ => trueNasSentenceCase(raw),
};

/// A network interface's `link_state` (`interface.query`).
TrueNasWord linkStateWord(String raw) => switch (_key(raw)) {
  'LINK_STATE_UP' => _state('Up', StatusTone.success),
  'LINK_STATE_DOWN' => _state('No link', StateWord.stopped.tone),
  _ => _state(
    trueNasSentenceCase(
      raw.replaceFirst(RegExp('^LINK_STATE_', caseSensitive: false), ''),
    ),
    null,
  ),
};

/// The syslog level (`system.advanced` `sysloglevel`), written as its name.
String syslogLevelWord(String raw) => switch (_key(raw)) {
  'F_EMERG' || 'EMERG' || 'EMERGENCY' => 'Emergency',
  'F_ALERT' || 'ALERT' => 'Alert',
  'F_CRIT' || 'CRIT' || 'CRITICAL' => 'Critical',
  'F_ERR' || 'ERR' || 'ERROR' => 'Error',
  'F_WARNING' || 'WARNING' => 'Warning',
  'F_NOTICE' || 'NOTICE' => 'Notice',
  'F_INFO' || 'INFO' => 'Info',
  'F_DEBUG' || 'DEBUG' => 'Debug',
  _ => trueNasSentenceCase(
    raw.replaceFirst(RegExp('^F_', caseSensitive: false), ''),
  ),
};

/// The mail server's `security` (`mail.config`): a plain connection, SSL or
/// TLS.
String mailSecurityWord(String raw) => switch (_key(raw)) {
  'PLAIN' => 'No encryption',
  'SSL' => 'SSL',
  'TLS' => 'TLS',
  _ => trueNasSentenceCase(raw),
};
