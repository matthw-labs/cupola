import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';

/// Deluge's `state`, by the word it puts on the wire.
///
/// The words are the daemon's own and always English (`deluge/common.py`,
/// `TORRENT_STATE`); the labels are the house words, so a torrent somebody
/// stopped reads `Stopped` here as on the other three clients, whatever the
/// daemon calls it.
enum DelugeState {
  allocating('Allocating', 'Allocating'),
  checking('Checking', 'Checking'),
  downloading('Downloading', 'Downloading'),
  seeding('Seeding', 'Seeding'),
  paused('Paused', 'Stopped'),
  error('Error', 'Error'),
  queued('Queued', 'Queued'),
  moving('Moving', 'Moving files'),
  unknown('', 'Unknown');

  const DelugeState(this.wire, this.label);

  /// The value of `state` as the daemon sends it.
  final String wire;

  final String label;

  static DelugeState fromWire(String? wire) {
    for (final value in values) {
      if (value != unknown && value.wire == wire) return value;
    }
    return unknown;
  }
}

/// A file's priority, by the figures libtorrent and Deluge use: 0 leaves the
/// file out, 1 is low, 4 normal and 7 high. Deluge draws 2 and 3 as low, 5 and
/// 6 as high (`FILE_PRIORITY`, `deluge/ui/common.py`), and so does this.
enum DelugeFilePriority {
  skip(0, 'Do not download'),
  low(1, 'Low'),
  normal(4, 'Normal'),
  high(7, 'High');

  const DelugeFilePriority(this.code, this.label);

  final int code;
  final String label;

  static DelugeFilePriority fromCode(int code) => switch (code) {
    <= 0 => skip,
    < 4 => low,
    4 => normal,
    _ => high,
  };
}

/// Where a torrent should move in the queue.
enum DelugeQueueMove {
  top('core.queue_top'),
  up('core.queue_up'),
  down('core.queue_down'),
  bottom('core.queue_bottom');

  const DelugeQueueMove(this.method);

  /// The method name this move maps to.
  final String method;
}

/// One torrent, as `web.update_ui` reports it.
class DelugeTorrent {
  const DelugeTorrent({
    required this.hash,
    required this.name,
    required this.state,
    this.message = '',
    this.progress = 0,
    this.totalSize = 0,
    this.totalWanted = 0,
    this.totalDone = 0,
    this.totalRemaining = 0,
    this.rateDownload = 0,
    this.rateUpload = 0,
    this.eta = -1,
    this.ratio = -1,
    this.uploadedEver = 0,
    this.downloadedEver = 0,
    this.downloadLocation = '',
    this.addedDate = 0,
    this.doneDate = 0,
    this.lastTransferDate = 0,
    this.runningSince = 0,
    this.resumedDate = 0,
    this.peersConnected = 0,
    this.seedsConnected = 0,
    this.peersInSwarm = -1,
    this.seedsInSwarm = -1,
    this.queuePosition = -1,
    this.isFinished = false,
    this.isPrivate = false,
    this.downloadLimitKb = -1,
    this.uploadLimitKb = -1,
    this.trackerHost = '',
    this.trackerStatus = '',
    this.label = '',
    this.missingSortFields = const {},
  });

  /// The info hash: the torrent's one identity in this API, and what every
  /// write takes. It survives a daemon restart.
  final String hash;

  final String name;
  final DelugeState state;

  /// The daemon's sentence about the state: `OK` at rest, and what went wrong
  /// while [state] is [DelugeState.error]. Read [errorMessage].
  final String message;

  /// 0..1. The wire says 0..100. While the torrent is being checked this is how
  /// far the check has come.
  final double progress;

  /// Zero for a magnet whose metadata has not arrived yet.
  final int totalSize;

  /// The bytes the wanted files weigh, which [totalRemaining] is measured
  /// against.
  final int totalWanted;
  final int totalDone;
  final int totalRemaining;

  /// Payload, bytes per second. (Every *limit* in this API is KiB per second;
  /// see [downloadLimitKb].)
  final int rateDownload;
  final int rateUpload;

  /// Seconds remaining, or `-1` when Deluge has no estimate. On the wire that
  /// is `0` (nothing is moving) or `-1` (over a year), and neither is a time.
  final int eta;

  /// Uploaded over downloaded, or `-1` when nothing was ever downloaded: Deluge
  /// uses the one sentinel for "no ratio" and for an infinite one. Read
  /// [ratioLabel].
  final double ratio;

  final int uploadedEver;
  final int downloadedEver;

  /// The folder **on the daemon's filesystem**, which in a container is not
  /// the user's.
  final String downloadLocation;

  /// Epoch **seconds**; `0` when it never happened.
  final int addedDate;
  final int doneDate;

  /// When a byte last moved in either direction, epoch seconds; `0` when none
  /// ever did. Deluge sends it as an age (`time_since_transfer`), dated here
  /// by the moment it was read.
  final int lastTransferDate;

  /// The earliest its present run can have begun, epoch seconds: the moment of
  /// the read less all the time it has ever spent running (`active_time`). `0`
  /// when it never ran, or when Deluge did not say.
  final int runningSince;

  /// When Cupola saw it start again after a stop, epoch seconds; `0` when it
  /// did not. Deluge keeps no such date, and without one a torrent stopped for
  /// weeks and started now would read as stuck for weeks.
  final int resumedDate;

  /// Connected right now. [peersConnected] are the ones still downloading,
  /// [seedsConnected] the complete ones: Deluge counts them apart.
  final int peersConnected;
  final int seedsConnected;

  /// What the tracker says the swarm holds, `-1` while it has not said.
  final int peersInSwarm;
  final int seedsInSwarm;

  /// From 0; `-1` for a torrent that is out of the queue, which is every
  /// finished one.
  final int queuePosition;

  final bool isFinished;

  /// Marked private in its metadata: it finds peers through its tracker only.
  final bool isPrivate;

  /// This torrent's own limits, in **KiB per second**; `-1` for none.
  final int downloadLimitKb;
  final int uploadLimitKb;

  final String trackerHost;

  /// The last word from the trackers: `Announce OK`, `Error: Host not found`,
  /// or empty before the first announce.
  final String trackerStatus;

  /// The Label plugin's one label for this torrent, or empty.
  final String label;

  /// Wire fields absent or unreadable in this answer. A zero on the wire can
  /// sort as zero, while a value defaulted by the parser sorts last.
  final Set<String> missingSortFields;

  /// A magnet still asking its peers for the torrent itself: no size, no files.
  bool get fetchesMetadata =>
      state == DelugeState.downloading && totalSize <= 0 && !isFinished;

  /// Whether bytes are (meant to be) coming in: the set the hub's in-flight
  /// rail shows. A finished torrent being re-checked, moved or queued to seed
  /// is not incoming.
  bool get isIncoming =>
      !isFinished &&
      switch (state) {
        DelugeState.allocating ||
        DelugeState.checking ||
        DelugeState.downloading ||
        DelugeState.queued ||
        DelugeState.moving => true,
        DelugeState.seeding ||
        DelugeState.paused ||
        DelugeState.error ||
        DelugeState.unknown => false,
      };

  /// Whether the one start and stop control offers a start: a stopped torrent,
  /// and one the daemon stopped over an error, which resuming tries again.
  bool get canStart =>
      state == DelugeState.paused || state == DelugeState.error;

  /// The state in words. `Queued` is one word on the wire for two different
  /// waits, and a magnet without metadata is not downloading anything yet, so
  /// both get the words the other clients' rows use.
  String get stateLabel {
    if (state == DelugeState.queued && isFinished) return 'Queued to seed';
    if (fetchesMetadata) return 'Fetching metadata';
    return state.label;
  }

  /// What the daemon says went wrong, while [state] is an error.
  String? get errorMessage {
    if (state != DelugeState.error) return null;
    final text = message.trim();
    return text.isEmpty || text == 'OK' ? 'Error' : text;
  }

  /// The tracker's failure when it is what holds this torrent up, or null.
  ///
  /// [trackerStatus] is the last announce's result, and on a public torrent an
  /// `Error:` there is routine: one dead tracker out of five says it while the
  /// bytes keep moving. So it counts only where the tracker is the way to the
  /// peers and nothing else is working: a torrent still coming in with nobody
  /// connected, or a private one, which has no other source at all.
  String? get trackerProblem {
    const prefix = 'Error:';
    if (!trackerStatus.startsWith('Error')) return null;
    final running =
        state == DelugeState.downloading || state == DelugeState.seeding;
    if (!running) return null;
    if (rateDownload > 0 || rateUpload > 0) return null;
    if (peersConnected > 0 || seedsConnected > 0) return null;
    if (!isPrivate && state == DelugeState.seeding) return null;
    final reason = trackerStatus.startsWith(prefix)
        ? trackerStatus.substring(prefix.length).trim()
        : '';
    return reason.isEmpty ? 'Tracker error' : 'Tracker error: $reason';
  }

  /// The short phrase shown in the state's place when something is wrong.
  String? get warning => errorMessage ?? trackerProblem;

  String get progressPercentLabel => formatPercent(progress * 100, decimals: 1);

  String get remainingLabel => formatSize(totalRemaining);

  String get sizeLabel => formatSize(totalSize);

  String get downloadedLabel => formatSize(downloadedEver);

  String get uploadedLabel => formatSize(uploadedEver);

  String get downloadSpeedLabel => formatSpeed(rateDownload);

  String get uploadSpeedLabel => formatSpeed(rateUpload);

  String get etaLabel => eta <= 0 ? 'Unknown' : formatDuration(eta);

  /// `∞` when bytes went out and none ever came in, the em dash of an unknown
  /// figure when none went either way.
  String get ratioLabel {
    if (ratio >= 0) return ratio.toStringAsFixed(2);
    return uploadedEver > 0 ? '∞' : '—';
  }

  String get downloadLimitLabel => _limitLabel(downloadLimitKb);

  String get uploadLimitLabel => _limitLabel(uploadLimitKb);

  static String _limitLabel(int kbPerSec) =>
      kbPerSec > 0 ? withUnit(kbPerSec, 'KB/s') : 'No limit';

  /// `3 of 12` once the tracker has said how many there are, `3` until then.
  String get seedsLabel => _swarmLabel(seedsConnected, seedsInSwarm);

  String get peersLabel => _swarmLabel(peersConnected, peersInSwarm);

  static String _swarmLabel(int connected, int inSwarm) =>
      inSwarm < 0 ? '$connected' : '$connected of $inSwarm';

  /// [readAt] is when the answer was read, epoch seconds: Deluge reports the
  /// last transfer as an age.
  factory DelugeTorrent.fromJson(
    String hash,
    Map<String, dynamic> json, {
    required int readAt,
    int resumedDate = 0,
  }) {
    const sortFields = [
      'queue',
      'progress',
      'eta',
      'download_payload_rate',
      'upload_payload_rate',
      'total_size',
      'time_added',
    ];
    final eta = parseInt(json['eta']);
    final sinceTransfer = intOrNull(json['time_since_transfer']);
    return DelugeTorrent(
      hash: hash,
      name: json['name']?.toString() ?? '',
      state: DelugeState.fromWire(json['state']?.toString()),
      message: json['message']?.toString() ?? '',
      progress: (parseDouble(json['progress']) / 100).clamp(0, 1).toDouble(),
      totalSize: parseInt(json['total_size']),
      totalWanted: parseInt(json['total_wanted']),
      totalDone: parseInt(json['total_done']),
      totalRemaining: parseInt(json['total_remaining']),
      rateDownload: parseInt(json['download_payload_rate']),
      rateUpload: parseInt(json['upload_payload_rate']),
      eta: eta > 0 ? eta : -1,
      ratio: json.containsKey('ratio') ? parseDouble(json['ratio']) : -1,
      uploadedEver: parseInt(json['total_uploaded']),
      downloadedEver: parseInt(json['all_time_download']),
      downloadLocation: json['download_location']?.toString() ?? '',
      addedDate: parseInt(json['time_added']),
      doneDate: parseInt(json['completed_time']),
      lastTransferDate: sinceTransfer == null || sinceTransfer < 0
          ? 0
          : readAt - sinceTransfer,
      runningSince: switch (intOrNull(json['active_time'])) {
        final int active when active > 0 => readAt - active,
        _ => 0,
      },
      resumedDate: resumedDate,
      peersConnected: parseInt(json['num_peers']),
      seedsConnected: parseInt(json['num_seeds']),
      peersInSwarm: intOrNull(json['total_peers']) ?? -1,
      seedsInSwarm: intOrNull(json['total_seeds']) ?? -1,
      queuePosition: intOrNull(json['queue']) ?? -1,
      isFinished: parseBool(json['is_finished']),
      isPrivate: parseBool(json['private']),
      downloadLimitKb: _limitKb(json['max_download_speed']),
      uploadLimitKb: _limitKb(json['max_upload_speed']),
      trackerHost: json['tracker_host']?.toString() ?? '',
      trackerStatus: json['tracker_status']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      missingSortFields: Set.unmodifiable({
        for (final field in sortFields)
          if (num.tryParse(json[field]?.toString() ?? '')?.isFinite != true)
            field,
      }),
    );
  }
}

/// A speed limit off the wire: KiB per second as an integer or a double, and
/// `-1` for none. Absent is none too.
int _limitKb(dynamic value) {
  final kb = doubleOrNull(value);
  return kb == null || kb <= 0 ? -1 : kb.round();
}

/// The daemon's own figures, from the `stats` of `web.update_ui`.
class DelugeStats {
  const DelugeStats({
    required this.downloadSpeed,
    required this.uploadSpeed,
    this.connections = 0,
    this.dhtNodes = 0,
    this.hasIncomingConnections = false,
    this.freeSpace,
  });

  /// Bytes per second.
  final int downloadSpeed;
  final int uploadSpeed;

  final int connections;
  final int dhtNodes;

  /// Whether anybody has reached this daemon from outside: Deluge's own test
  /// of its port, and the only one it offers here.
  final bool hasIncomingConnections;

  /// Free bytes on the volume of the default download folder, or null when the
  /// daemon could not measure it. **Zero is kept**: it is a full disk.
  final int? freeSpace;

  String get downloadSpeedLabel => formatSpeed(downloadSpeed);

  String get uploadSpeedLabel => formatSpeed(uploadSpeed);

  factory DelugeStats.fromJson(Map<String, dynamic> json) {
    final free = intOrNull(json['free_space']);
    return DelugeStats(
      downloadSpeed: parseInt(json['download_rate']),
      uploadSpeed: parseInt(json['upload_rate']),
      connections: parseInt(json['num_connections']),
      dhtNodes: parseInt(json['dht_nodes']),
      hasIncomingConnections: parseBool(json['has_incoming_connections']),
      freeSpace: free == null || free < 0 ? null : free,
    );
  }
}

/// One `web.update_ui` answer: the queue, the daemon's figures and the Label
/// plugin's registry, all of the same instant.
class DelugeSnapshot {
  const DelugeSnapshot({
    required this.torrents,
    required this.stats,
    this.labels,
  });

  final List<DelugeTorrent> torrents;
  final DelugeStats stats;

  /// Every label the Label plugin holds, with or without a torrent wearing it,
  /// or **null when the plugin is off**: no labels and no plugin are different
  /// facts, and only the second has something to switch on.
  final List<String>? labels;
}

/// One file of a torrent, by the index Deluge's priority list addresses it
/// with.
class DelugeTorrentFile {
  const DelugeTorrentFile({
    required this.index,
    required this.path,
    required this.size,
    required this.progress,
    required this.priority,
  });

  /// The file's position in the torrent's own list, padding files counted:
  /// a priority is written by it, so it is not the row's position on screen.
  final int index;

  final String path;
  final int size;

  /// 0..1.
  final double progress;

  final DelugeFilePriority priority;

  String get sizeFormatted => formatSize(size);

  String get progressFormatted => formatPercent(progress * 100, decimals: 1);
}

/// Joins the three per-file answers of one torrent into rows, by index.
///
/// Hybrid and v2 torrents align their files with padding (`.pad/1234`), which
/// libtorrent lists like any other file. Nobody chose them and nothing is on
/// disk, so they are not rows; the rest keep their own index.
List<DelugeTorrentFile> delugeFilesFromJson(Map<String, dynamic> json) {
  final files = json['files'];
  if (files is! List) return const [];
  final progress = json['file_progress'];
  final priorities = json['file_priorities'];
  return [
    for (var at = 0; at < files.length; at++)
      if (files[at] case final Map<dynamic, dynamic> file)
        if (!_isPadding(file['path']?.toString() ?? ''))
          DelugeTorrentFile(
            index: intOrNull(file['index']) ?? at,
            path: file['path']?.toString() ?? '',
            size: parseInt(file['size']),
            progress: progress is List && at < progress.length
                ? parseDouble(progress[at]).clamp(0, 1).toDouble()
                : 0,
            priority: priorities is List && at < priorities.length
                ? DelugeFilePriority.fromCode(parseInt(priorities[at]))
                : DelugeFilePriority.normal,
          ),
  ];
}

bool _isPadding(String path) => path.split('/').contains('.pad');

/// One tracker of a torrent.
///
/// The counts keep libtorrent's `-1` for "the tracker has not answered a
/// scrape": a label is where it becomes the em dash of an unknown figure,
/// never `0`, which would claim an empty swarm.
class DelugeTracker {
  const DelugeTracker({
    required this.url,
    this.tier = 0,
    this.message = '',
    this.fails = 0,
    this.verified = false,
    this.updating = false,
    this.nextAnnounce = 0,
    this.seeders = -1,
    this.leechers = -1,
    this.downloads = -1,
  });

  final String url;
  final int tier;

  /// The tracker's own words with its last answer, usually empty.
  final String message;

  /// Failed announces in a row.
  final int fails;

  /// Answered at least once since the daemon started.
  final bool verified;

  /// An announce is on its way.
  final bool updating;

  /// Epoch seconds, or nothing at all: libtorrent writes the smallest date it
  /// has for "none planned".
  final int nextAnnounce;

  final int seeders;
  final int leechers;
  final int downloads;

  bool get failed => fails > 0;

  String get statusLabel {
    if (failed) return 'Last announce failed';
    if (updating) return 'Announcing';
    return verified ? 'Working' : 'Not announced yet';
  }

  static String countLabel(int count) => count < 0 ? '—' : '$count';

  String get nextAnnounceLabel => formatEpochDate(nextAnnounce);

  factory DelugeTracker.fromJson(Map<String, dynamic> json) => DelugeTracker(
    url: json['url']?.toString() ?? '',
    tier: parseInt(json['tier']),
    message: json['message']?.toString() ?? '',
    fails: parseInt(json['fails']),
    verified: parseBool(json['verified']),
    updating: parseBool(json['updating']),
    nextAnnounce: parseInt(json['next_announce']),
    seeders: intOrNull(json['scrape_complete']) ?? -1,
    leechers: intOrNull(json['scrape_incomplete']) ?? -1,
    downloads: intOrNull(json['scrape_downloaded']) ?? -1,
  );
}

/// How Deluge treats encrypted peers, one direction at a time: the figures of
/// `enc_in_policy` and `enc_out_policy`.
enum DelugeEncryption {
  forced(0, 'Required'),
  enabled(1, 'Allowed'),
  disabled(2, 'Off');

  const DelugeEncryption(this.code, this.label);

  final int code;
  final String label;

  static DelugeEncryption? fromCode(int? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// The subset of `core.get_config_values` this app reads, with the version.
///
/// **Figures are nullable**: a key the daemon does not know comes back null,
/// and `0` is a value several of these can hold. In the connection and queue
/// figures `-1` is Deluge's "no limit", which is a value too.
class DelugeSession {
  const DelugeSession({
    this.version = '',
    this.downloadLocation = '',
    this.moveCompleted = false,
    this.moveCompletedPath = '',
    this.downloadLimitKb = -1,
    this.uploadLimitKb = -1,
    this.listenPort,
    this.randomPort = false,
    this.activePort,
    this.upnp = false,
    this.natPmp = false,
    this.dht = false,
    this.peerExchange = false,
    this.localDiscovery = false,
    this.encryptionIn,
    this.encryptionOut,
    this.maxConnections,
    this.maxConnectionsPerTorrent,
    this.maxActiveDownloading,
    this.maxActiveSeeding,
    this.maxActive,
    this.ignoreSlowTorrents = false,
    this.queueNewToTop = false,
    this.stopSeedAtRatio = false,
    this.stopSeedRatio,
    this.removeSeedAtRatio = false,
    this.addPaused = false,
    this.preAllocate = false,
  });

  /// The keys asked for, all of them read below.
  static const configKeys = [
    'download_location',
    'move_completed',
    'move_completed_path',
    'max_download_speed',
    'max_upload_speed',
    'listen_ports',
    'random_port',
    'upnp',
    'natpmp',
    'dht',
    'utpex',
    'lsd',
    'enc_in_policy',
    'enc_out_policy',
    'max_connections_global',
    'max_connections_per_torrent',
    'max_active_downloading',
    'max_active_seeding',
    'max_active_limit',
    'dont_count_slow_torrents',
    'queue_new_to_top',
    'stop_seed_at_ratio',
    'stop_seed_ratio',
    'remove_seed_at_ratio',
    'add_paused',
    'pre_allocate_storage',
  ];

  final String version;

  /// Where a download is written, on the daemon's filesystem.
  final String downloadLocation;

  /// Whether a finished download is moved, and where to.
  final bool moveCompleted;
  final String moveCompletedPath;

  /// The global limits, in KiB per second; `-1` for none.
  final int downloadLimitKb;
  final int uploadLimitKb;

  /// The first port of the range Deluge listens on. Not in force while
  /// [randomPort] is on.
  final int? listenPort;
  final bool randomPort;

  /// The port in use now, whichever way it was chosen.
  final int? activePort;

  final bool upnp;
  final bool natPmp;
  final bool dht;
  final bool peerExchange;
  final bool localDiscovery;
  final DelugeEncryption? encryptionIn;
  final DelugeEncryption? encryptionOut;

  final int? maxConnections;
  final int? maxConnectionsPerTorrent;

  final int? maxActiveDownloading;
  final int? maxActiveSeeding;
  final int? maxActive;
  final bool ignoreSlowTorrents;
  final bool queueNewToTop;

  final bool stopSeedAtRatio;
  final double? stopSeedRatio;
  final bool removeSeedAtRatio;

  final bool addPaused;
  final bool preAllocate;

  factory DelugeSession.fromConfig(
    Map<String, dynamic> json, {
    String version = '',
    int? activePort,
  }) {
    final ports = json['listen_ports'];
    return DelugeSession(
      version: version,
      downloadLocation: json['download_location']?.toString().trim() ?? '',
      moveCompleted: parseBool(json['move_completed']),
      moveCompletedPath: json['move_completed_path']?.toString().trim() ?? '',
      downloadLimitKb: _limitKb(json['max_download_speed']),
      uploadLimitKb: _limitKb(json['max_upload_speed']),
      listenPort: ports is List && ports.isNotEmpty
          ? intOrNull(ports.first)
          : null,
      randomPort: parseBool(json['random_port']),
      activePort: activePort,
      upnp: parseBool(json['upnp']),
      natPmp: parseBool(json['natpmp']),
      dht: parseBool(json['dht']),
      peerExchange: parseBool(json['utpex']),
      localDiscovery: parseBool(json['lsd']),
      encryptionIn: DelugeEncryption.fromCode(intOrNull(json['enc_in_policy'])),
      encryptionOut: DelugeEncryption.fromCode(
        intOrNull(json['enc_out_policy']),
      ),
      maxConnections: intOrNull(json['max_connections_global']),
      maxConnectionsPerTorrent: intOrNull(json['max_connections_per_torrent']),
      maxActiveDownloading: intOrNull(json['max_active_downloading']),
      maxActiveSeeding: intOrNull(json['max_active_seeding']),
      maxActive: intOrNull(json['max_active_limit']),
      ignoreSlowTorrents: parseBool(json['dont_count_slow_torrents']),
      queueNewToTop: parseBool(json['queue_new_to_top']),
      stopSeedAtRatio: parseBool(json['stop_seed_at_ratio']),
      stopSeedRatio: doubleOrNull(json['stop_seed_ratio']),
      removeSeedAtRatio: parseBool(json['remove_seed_at_ratio']),
      addPaused: parseBool(json['add_paused']),
      preAllocate: parseBool(json['pre_allocate_storage']),
    );
  }
}

/// What this run of the daemon has moved, in bytes of payload.
class DelugeSessionTotals {
  const DelugeSessionTotals({required this.downloaded, required this.uploaded});

  final int downloaded;
  final int uploaded;

  factory DelugeSessionTotals.fromJson(Map<String, dynamic> json) =>
      DelugeSessionTotals(
        downloaded: parseInt(json['total_payload_download']),
        uploaded: parseInt(json['total_payload_upload']),
      );
}
