import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';

/// Transmission's `status` field.
///
/// The integers are the wire values and are not arbitrary: they are the order
/// a torrent moves through, which is why `checkWait`/`downloadWait`/`seedWait`
/// sit immediately before the states they queue for.
enum TransmissionStatus {
  stopped(0, 'Stopped'),
  checkWait(1, 'Queued to check'),
  check(2, 'Checking'),
  downloadWait(3, 'Queued'),
  download(4, 'Downloading'),
  seedWait(5, 'Queued to seed'),
  seed(6, 'Seeding'),
  unknown(-1, 'Unknown');

  const TransmissionStatus(this.code, this.label);

  final int code;
  final String label;

  static TransmissionStatus fromCode(int code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return TransmissionStatus.unknown;
  }

  /// Whether this torrent is doing work right now, as opposed to sitting in a
  /// queue or stopped. Drives the "active" KPI and the in-flight filter.
  bool get isActive =>
      this == TransmissionStatus.download ||
      this == TransmissionStatus.seed ||
      this == TransmissionStatus.check;

  /// Whether bytes are (meant to be) coming in: the set the hub's in-flight
  /// rail shows. Seeding is deliberately excluded: a library of four hundred
  /// seeding torrents is not "in flight" and would crowd out every other
  /// source.
  bool get isIncoming =>
      this == TransmissionStatus.download ||
      this == TransmissionStatus.downloadWait ||
      this == TransmissionStatus.check ||
      this == TransmissionStatus.checkWait;
}

/// Transmission's `error` field: what kind of problem a torrent is reporting.
enum TransmissionErrorKind {
  none(0),
  trackerWarning(1),
  trackerError(2),
  localError(3);

  const TransmissionErrorKind(this.code);

  final int code;

  static TransmissionErrorKind fromCode(int code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return TransmissionErrorKind.none;
  }

  /// A tracker *warning* is noise on a healthy torrent: announce hiccups are
  /// routine, while a tracker error or a local error means it has actually
  /// stopped working. Only the latter two deserve a warning badge.
  bool get isBlocking =>
      this == TransmissionErrorKind.trackerError ||
      this == TransmissionErrorKind.localError;
}

/// A file's priority, by the values `torrent-set` reads back for it: `1`
/// high, `0` normal, `-1` low.
enum TransmissionFilePriority {
  low(-1, 'Low'),
  normal(0, 'Normal'),
  high(1, 'High');

  const TransmissionFilePriority(this.code, this.label);

  final int code;
  final String label;

  static TransmissionFilePriority? tryFromCode(int code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// Where a torrent should move in the queue.
enum TransmissionQueueMove {
  top('queue-move-top'),
  up('queue-move-up'),
  down('queue-move-down'),
  bottom('queue-move-bottom');

  const TransmissionQueueMove(this.method);

  /// The RPC method name this move maps to.
  final String method;
}

/// One torrent, as returned by `torrent-get`.
class TransmissionTorrent {
  const TransmissionTorrent({
    required this.id,
    required this.hashString,
    required this.name,
    required this.status,
    required this.percentDone,
    required this.totalSize,
    required this.sizeWhenDone,
    required this.leftUntilDone,
    required this.rateDownload,
    required this.rateUpload,
    required this.eta,
    required this.uploadRatio,
    required this.uploadedEver,
    required this.downloadedEver,
    required this.downloadDir,
    required this.errorKind,
    required this.errorString,
    required this.addedDate,
    required this.doneDate,
    required this.activityDate,
    this.startDate = 0,
    required this.peersConnected,
    required this.peersSendingToUs,
    required this.peersGettingFromUs,
    required this.queuePosition,
    required this.isFinished,
    required this.isStalled,
    required this.labels,
    required this.recheckProgress,
    this.downloadLimit = 0,
    this.downloadLimited = false,
    this.uploadLimit = 0,
    this.uploadLimited = false,
    this.missingSortFields = const {},
    this.files = const [],
    this.trackerStats = const [],
  });

  /// Per-session integer id.
  ///
  /// **Not durable.** Transmission reuses ids after a daemon restart, so
  /// anything persisted or matched across a restart must key on [hashString].
  /// The RPC `ids` argument accepts hash strings as well as integers, which is
  /// why every write in [TransmissionClient] takes `List<String>`; see
  /// [rpcId].
  final int id;

  final String hashString;
  final String name;
  final TransmissionStatus status;

  /// 0..1, not a percentage.
  final double percentDone;

  final int totalSize;
  final int sizeWhenDone;
  final int leftUntilDone;

  /// Bytes per second. (Every *limit* in this API is kilobytes per second
  /// instead; see `TransmissionClient.setSpeedLimits`.)
  final int rateDownload;
  final int rateUpload;

  /// Seconds remaining, or negative when Transmission does not know: `-1`
  /// meaning "not available" and `-2` "unknown". Read [etaLabel] rather than
  /// formatting this directly.
  final int eta;

  /// Ratio, or `-1` when not available and `-2` when it is infinite (bytes
  /// sent, none received: a torrent added over data already on disk). Read
  /// [ratioLabel].
  final double uploadRatio;

  final int uploadedEver;
  final int downloadedEver;

  /// The download directory **on the daemon's filesystem**, which in a
  /// container is not the user's.
  final String downloadDir;

  final TransmissionErrorKind errorKind;
  final String errorString;

  /// Epoch **seconds**, not milliseconds. [doneDate] and [activityDate] are `0`
  /// rather than null when the thing never happened, so formatting them
  /// unguarded prints 1 January 1970.
  final int addedDate;
  final int doneDate;
  final int activityDate;

  /// When the torrent was last started, epoch seconds; `0` when never.
  final int startDate;

  final int peersConnected;
  final int peersSendingToUs;
  final int peersGettingFromUs;
  final int queuePosition;

  /// Wire fields absent or unreadable in this response. A zero on the wire
  /// can sort as zero, while a value defaulted by the parser sorts last.
  final Set<String> missingSortFields;
  final bool isFinished;
  final bool isStalled;
  final List<String> labels;

  /// 0..1 while [TransmissionStatus.check] is running.
  final double recheckProgress;

  /// This torrent's own speed limits, in **kilobytes** per second: the unit
  /// every *limit* in this API uses even though every *rate* it reports is
  /// bytes per second. [downloadLimited] is the flag that makes the figure
  /// apply, and Transmission keeps the number while it is false, so a limit
  /// that is off must be read as off rather than as the value beside it.
  ///
  /// The torrent menu starts its limit dialog from these
  /// ([TransmissionClient.setSpeedLimits] writes them back).
  final int downloadLimit;
  final bool downloadLimited;
  final int uploadLimit;
  final bool uploadLimited;

  /// The torrent's files, joined from `files`, `fileStats`, `priorities` and
  /// `wanted`. Empty on a list read: the queue poll never asks for them, only
  /// the torrent page's Files tab does.
  final List<TransmissionTorrentFile> files;

  /// The torrent's tracker statistics, from `trackerStats`. Empty on a list
  /// read, for the same reason as [files].
  final List<TransmissionTrackerStat> trackerStats;

  /// The durable identifier to send in an RPC `ids` array.
  ///
  /// The hash when there is one, falling back to the session id. Writes address
  /// torrents this way so a daemon restart between reading a list and acting on
  /// it cannot make an action land on a different torrent.
  String get rpcId => hashString.isNotEmpty ? hashString : id.toString();

  double get progress => percentDone.clamp(0, 1).toDouble();

  String get remainingLabel => formatSize(leftUntilDone);

  String get sizeLabel => formatSize(totalSize);

  String get downloadedLabel => formatSize(downloadedEver);

  String get uploadedLabel => formatSize(uploadedEver);

  String get progressPercentLabel => formatPercent(progress * 100, decimals: 1);

  /// The torrent's own download limit **as it applies**, or `No limit` when the
  /// daemon's flag is off.
  ///
  /// The daemon keeps the number while the limit is switched off, exactly as it
  /// keeps a session limit that is not in force, so the bare figure would claim
  /// a cap nobody is applying.
  String get downloadLimitLabel => _limitLabel(downloadLimit, downloadLimited);

  String get uploadLimitLabel => _limitLabel(uploadLimit, uploadLimited);

  static String _limitLabel(int kbPerSec, bool limited) =>
      limited && kbPerSec > 0 ? withUnit(kbPerSec, 'KB/s') : 'No limit';

  String get downloadSpeedLabel => formatSpeed(rateDownload);

  String get uploadSpeedLabel => formatSpeed(rateUpload);

  String get etaLabel => eta < 0 ? 'Unknown' : formatDuration(eta);

  /// `∞` for Transmission's infinite ratio (`TR_RATIO_INF`, `-2`), the em
  /// dash of an unknown figure for `-1` (`TR_RATIO_NA`).
  String get ratioLabel => switch (uploadRatio) {
    -2.0 => '∞',
    < 0 => '—',
    final ratio => ratio.toStringAsFixed(2),
  };

  /// The short phrase shown under the name: the torrent's own status, or the
  /// reason it is not progressing when there is one.
  ///
  /// A stalled torrent is the state most worth surfacing: it looks exactly like
  /// a slow download until you notice it has not moved.
  String? get warning {
    if (errorKind.isBlocking) {
      return errorString.isEmpty ? 'Error' : errorString;
    }
    if (isStalled && status == TransmissionStatus.download) {
      return StateWord.stuck.label;
    }
    return null;
  }

  factory TransmissionTorrent.fromJson(Map<String, dynamic> json) {
    final rawLabels = json['labels'];
    const sortFields = [
      'queuePosition',
      'percentDone',
      'eta',
      'rateDownload',
      'rateUpload',
      'totalSize',
      'addedDate',
    ];
    return TransmissionTorrent(
      id: parseInt(json['id']),
      hashString: json['hashString']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      status: TransmissionStatus.fromCode(parseInt(json['status'])),
      percentDone: parseDouble(json['percentDone']),
      totalSize: parseInt(json['totalSize']),
      sizeWhenDone: parseInt(json['sizeWhenDone']),
      leftUntilDone: parseInt(json['leftUntilDone']),
      rateDownload: parseInt(json['rateDownload']),
      rateUpload: parseInt(json['rateUpload']),
      // Defaults to -1 ("unknown") rather than 0, so a field absent on an older
      // daemon reads as "no estimate" instead of "arriving now".
      eta: json.containsKey('eta') ? parseInt(json['eta']) : -1,
      uploadRatio: json.containsKey('uploadRatio')
          ? parseDouble(json['uploadRatio'])
          : -1,
      uploadedEver: parseInt(json['uploadedEver']),
      downloadedEver: parseInt(json['downloadedEver']),
      downloadDir: json['downloadDir']?.toString() ?? '',
      errorKind: TransmissionErrorKind.fromCode(parseInt(json['error'])),
      errorString: json['errorString']?.toString() ?? '',
      addedDate: parseInt(json['addedDate']),
      doneDate: parseInt(json['doneDate']),
      activityDate: parseInt(json['activityDate']),
      startDate: parseInt(json['startDate']),
      peersConnected: parseInt(json['peersConnected']),
      peersSendingToUs: parseInt(json['peersSendingToUs']),
      peersGettingFromUs: parseInt(json['peersGettingFromUs']),
      queuePosition: parseInt(json['queuePosition']),
      missingSortFields: Set.unmodifiable({
        for (final field in sortFields)
          if (num.tryParse(json[field]?.toString() ?? '')?.isFinite != true)
            field,
      }),
      isFinished: parseBool(json['isFinished']),
      isStalled: parseBool(json['isStalled']),
      labels: rawLabels is List
          ? rawLabels.map((e) => e.toString()).toList(growable: false)
          : const [],
      recheckProgress: parseDouble(json['recheckProgress']),
      downloadLimit: parseInt(json['downloadLimit']),
      downloadLimited: parseBool(json['downloadLimited']),
      uploadLimit: parseInt(json['uploadLimit']),
      uploadLimited: parseBool(json['uploadLimited']),
      files: _filesFromJson(json),
      trackerStats: _trackerStatsFromJson(json),
    );
  }
}

/// Joins the four per-file answers of one `torrent-get` into file rows, by
/// index: `files` carries name and length, `fileStats` the same index's
/// priority and wanted state, and `priorities` and `wanted` repeat those two
/// as flat arrays. `fileStats` wins where both answer; either flat array
/// stands in where the stat is absent. An answer with no `files` joins to
/// nothing, which is the list read's shape.
List<TransmissionTorrentFile> _filesFromJson(Map<String, dynamic> json) {
  final rawFiles = json['files'];
  if (rawFiles is! List) return const [];
  final rawStats = json['fileStats'];
  final rawPriorities = json['priorities'];
  final rawWanted = json['wanted'];
  return [
    for (var index = 0; index < rawFiles.length; index++)
      if (rawFiles[index] is Map)
        TransmissionTorrentFile.fromJson(
          (rawFiles[index] as Map).cast<String, dynamic>(),
          index: index,
          stat:
              rawStats is List &&
                  index < rawStats.length &&
                  rawStats[index] is Map
              ? (rawStats[index] as Map).cast<String, dynamic>()
              : null,
          priorityFallback:
              rawPriorities is List && index < rawPriorities.length
              ? parseInt(rawPriorities[index])
              : null,
          wantedFallback: rawWanted is List && index < rawWanted.length
              ? parseBool(rawWanted[index])
              : null,
        ),
  ];
}

/// The `trackerStats` array, or nothing when the answer carries none.
List<TransmissionTrackerStat> _trackerStatsFromJson(Map<String, dynamic> json) {
  final raw = json['trackerStats'];
  if (raw is! List) return const [];
  return [
    for (final entry in raw)
      if (entry is Map)
        TransmissionTrackerStat.fromJson(entry.cast<String, dynamic>()),
  ];
}

/// One file of a torrent, by the index `torrent-set` addresses it with.
class TransmissionTorrentFile {
  const TransmissionTorrentFile({
    required this.index,
    required this.name,
    required this.length,
    required this.bytesCompleted,
    required this.beginPiece,
    required this.endPiece,
    required this.priority,
    required this.wanted,
  });

  /// The file's position in the torrent's `files` array. The write API takes
  /// these indices, never names, so this is the identity a row writes with.
  final int index;

  final String name;

  /// Bytes, from `length`.
  final int length;

  final int bytesCompleted;
  final int beginPiece;
  final int endPiece;

  /// `1` high, `0` normal, `-1` low, as read back.
  final int priority;

  final bool wanted;

  factory TransmissionTorrentFile.fromJson(
    Map<String, dynamic> json, {
    required int index,
    Map<String, dynamic>? stat,
    int? priorityFallback,
    bool? wantedFallback,
  }) {
    return TransmissionTorrentFile(
      index: index,
      name: json['name']?.toString() ?? '',
      length: parseInt(json['length']),
      // Both halves carry the figure in the captures; the stat is the one
      // joined by index, so it wins when it answers.
      bytesCompleted: stat != null && stat.containsKey('bytesCompleted')
          ? parseInt(stat['bytesCompleted'])
          : parseInt(json['bytesCompleted']),
      beginPiece: parseInt(json['begin_piece']),
      endPiece: parseInt(json['end_piece']),
      priority: stat?.containsKey('priority') ?? false
          ? parseInt(stat!['priority'])
          : priorityFallback ?? 0,
      wanted: stat?.containsKey('wanted') ?? false
          ? parseBool(stat!['wanted'])
          : wantedFallback ?? true,
    );
  }

  double get progress =>
      length <= 0 ? 0 : (bytesCompleted / length).clamp(0, 1).toDouble();

  String get sizeFormatted => formatSize(length);

  String get progressFormatted => formatPercent(progress * 100, decimals: 1);

  String get priorityLabel =>
      TransmissionFilePriority.tryFromCode(priority)?.label ??
      'Priority $priority';

  String get wantedLabel => wanted ? 'Wanted' : 'Not wanted';

  /// The row's one subtitle sentence, as qBittorrent's file row words its
  /// priority: priority in words, then the wanted state in words.
  String get subtitleLabel => '$priorityLabel$dotSeparator$wantedLabel';
}

/// One tracker of a torrent, from `trackerStats`.
///
/// The counts keep Transmission's `-1` sentinel for "the tracker has not
/// answered": a formatted label is where it becomes the em dash of an unknown
/// figure, never `-1` and never `0`, because `0` would claim the tracker
/// answered with nobody home.
class TransmissionTrackerStat {
  const TransmissionTrackerStat({
    required this.id,
    required this.announce,
    required this.scrape,
    required this.host,
    required this.sitename,
    required this.tier,
    required this.isBackup,
    required this.announceState,
    required this.hasAnnounced,
    required this.lastAnnounceSucceeded,
    required this.lastAnnounceResult,
    required this.lastAnnounceTime,
    required this.nextAnnounceTime,
    required this.lastAnnouncePeerCount,
    required this.seederCount,
    required this.leecherCount,
    required this.downloadCount,
    required this.hasScraped,
    required this.scrapeState,
    required this.lastScrapeSucceeded,
    required this.lastScrapeResult,
    required this.lastScrapeTime,
    required this.nextScrapeTime,
  });

  final int id;
  final String announce;
  final String scrape;
  final String host;
  final String sitename;
  final int tier;
  final bool isBackup;
  final int announceState;
  final bool hasAnnounced;
  final bool lastAnnounceSucceeded;
  final String lastAnnounceResult;
  final int lastAnnounceTime;
  final int nextAnnounceTime;
  final int lastAnnouncePeerCount;

  /// `-1` while the tracker has not answered a scrape.
  final int seederCount;
  final int leecherCount;
  final int downloadCount;

  final bool hasScraped;
  final int scrapeState;
  final bool lastScrapeSucceeded;
  final String lastScrapeResult;
  final int lastScrapeTime;
  final int nextScrapeTime;

  factory TransmissionTrackerStat.fromJson(Map<String, dynamic> json) {
    return TransmissionTrackerStat(
      id: parseInt(json['id']),
      announce: json['announce']?.toString() ?? '',
      scrape: json['scrape']?.toString() ?? '',
      host: json['host']?.toString() ?? '',
      sitename: json['sitename']?.toString() ?? '',
      tier: parseInt(json['tier']),
      isBackup: parseBool(json['isBackup']),
      announceState: parseInt(json['announceState']),
      hasAnnounced: parseBool(json['hasAnnounced']),
      lastAnnounceSucceeded: parseBool(json['lastAnnounceSucceeded']),
      lastAnnounceResult: json['lastAnnounceResult']?.toString() ?? '',
      lastAnnounceTime: parseInt(json['lastAnnounceTime']),
      nextAnnounceTime: parseInt(json['nextAnnounceTime']),
      lastAnnouncePeerCount: parseInt(json['lastAnnouncePeerCount']),
      seederCount: parseInt(json['seederCount']),
      leecherCount: parseInt(json['leecherCount']),
      downloadCount: parseInt(json['downloadCount']),
      hasScraped: parseBool(json['hasScraped']),
      scrapeState: parseInt(json['scrapeState']),
      lastScrapeSucceeded: parseBool(json['lastScrapeSucceeded']),
      lastScrapeResult: json['lastScrapeResult']?.toString() ?? '',
      lastScrapeTime: parseInt(json['lastScrapeTime']),
      nextScrapeTime: parseInt(json['nextScrapeTime']),
    );
  }

  /// A swarm count as printed: the em dash while unknown (`-1` on the wire),
  /// the figure itself once the tracker answered, `0` included.
  static String countLabel(int count) => count < 0 ? '—' : '$count';

  String get seederCountLabel => countLabel(seederCount);

  String get leecherCountLabel => countLabel(leecherCount);

  String get downloadCountLabel => countLabel(downloadCount);

  String get hostLabel =>
      host.isNotEmpty ? host : (sitename.isNotEmpty ? sitename : '—');

  String get announceLabel => announce.isNotEmpty ? announce : hostLabel;

  /// The announce in words, from the booleans the daemon answers with. The
  /// `announceState` code stays a number in the model: no capture in this
  /// repository names its values, so no word is invented for it.
  String get announceStatusLabel {
    if (!hasAnnounced) return 'Not announced yet';
    return lastAnnounceSucceeded ? 'Working' : 'Last announce failed';
  }

  /// Epoch seconds, or an em dash when the thing never happened: the daemon
  /// writes `0` for "never" here too.
  String get lastAnnounceLabel => formatEpochDate(lastAnnounceTime);

  String get nextAnnounceLabel => formatEpochDate(nextAnnounceTime);

  String get lastScrapeLabel => formatEpochDate(lastScrapeTime);

  String get nextScrapeLabel => formatEpochDate(nextScrapeTime);

  String get lastAnnouncePeerCountLabel =>
      hasAnnounced ? '$lastAnnouncePeerCount' : '—';
}

/// The subset of `session-get` this app reads.
class TransmissionSession {
  const TransmissionSession({
    required this.version,
    required this.rpcVersion,
    required this.downloadDir,
    required this.incompleteDir,
    required this.incompleteDirEnabled,
    required this.altSpeedEnabled,
    required this.speedLimitDownKbPerSec,
    required this.speedLimitDownEnabled,
    required this.speedLimitUpKbPerSec,
    required this.speedLimitUpEnabled,
    required this.peerPort,
    required this.peerPortRandomOnStart,
    required this.portForwardingEnabled,
    required this.encryption,
    required this.peerLimitGlobal,
    required this.peerLimitPerTorrent,
    required this.seedRatioLimit,
    required this.seedRatioLimited,
    required this.idleSeedingLimitMinutes,
    required this.idleSeedingLimitEnabled,
    required this.blocklistEnabled,
    required this.blocklistSize,
    required this.downloadQueueEnabled,
    required this.downloadQueueSize,
    required this.seedQueueEnabled,
    required this.seedQueueSize,
    required this.startAddedTorrents,
    required this.renamePartialFiles,
    required this.cacheSizeMb,
  });

  final String version;

  /// The RPC feature level, which is what a client must branch on rather than
  /// the display version: `labels`, `availability`, `file-count` and friends
  /// are simply absent on older daemons, and Transmission tolerates being asked
  /// for an unknown field by omitting it from the response rather than
  /// erroring. Without checking this, a client written against 4.x degrades
  /// silently on 3.x.
  /// Nullable for the reason the figures below are: a daemon that did not say
  /// which RPC revision it speaks has not said it speaks revision zero.
  final int? rpcVersion;

  /// Where a finished download ends up.
  final String downloadDir;

  /// Where a download is written **while it runs**, when
  /// [incompleteDirEnabled]. Transmission keeps the stored path while the flag
  /// is false, exactly as it keeps a speed limit that is not in force, so the
  /// two fields have to be read together; see [activeDownloadDir].
  final String incompleteDir;
  final bool incompleteDirEnabled;

  final bool altSpeedEnabled;

  /// The directory a running download is actually filling.
  ///
  /// This, and not [downloadDir], is the volume a free-space figure has to
  /// measure: on the common setup that downloads into a separate incomplete
  /// directory (a fast SSD in front of a slow array is the usual reason), the
  /// space at `download-dir` describes a disk the grab is not touching until
  /// it finishes. The figure was never wrong about its own path; it answered
  /// the wrong question.
  ///
  /// Falls back to [downloadDir] when the flag is on but the path is blank,
  /// which is what Transmission itself does with an unset `incomplete-dir`.
  String get activeDownloadDir {
    if (incompleteDirEnabled) {
      final dir = incompleteDir.trim();
      if (dir.isNotEmpty) return dir;
    }
    return downloadDir.trim();
  }

  /// True when [activeDownloadDir] is the incomplete directory rather than the
  /// download directory, so a row can name which one it measured.
  bool get usesIncompleteDir =>
      incompleteDirEnabled && incompleteDir.trim().isNotEmpty;

  /// Kilobytes per second, per this API's limit convention.
  final int speedLimitDownKbPerSec;
  final bool speedLimitDownEnabled;
  final int speedLimitUpKbPerSec;
  final bool speedLimitUpEnabled;

  /// **Nullable on purpose, all of them: `parseInt` answers a missing field
  /// with 0, and 0 is a value several of these can legitimately hold.**
  ///
  /// A daemon that does not send `cache-size-mb` and a daemon with its cache
  /// switched off are different facts, and the Session tab has to be able to
  /// tell them apart: one reads an em dash, the other reads `0 MB`. Only
  /// `peerPort` used to be guarded, with a `> 0` test at the call site, which
  /// left the other eight asserting a figure nobody sent.
  ///
  /// The flags stay non-nullable: `parseBool` cannot distinguish absent from
  /// false either, but a switch has to be drawn in one position or the other,
  /// and off is the safe one to show for a setting the daemon never mentioned.
  final int? peerPort;
  final bool peerPortRandomOnStart;
  final bool portForwardingEnabled;
  final String encryption;
  final int? peerLimitGlobal;
  final int? peerLimitPerTorrent;
  final double? seedRatioLimit;
  final bool seedRatioLimited;
  final int? idleSeedingLimitMinutes;
  final bool idleSeedingLimitEnabled;
  final bool blocklistEnabled;
  final int? blocklistSize;
  final bool downloadQueueEnabled;
  final int? downloadQueueSize;
  final bool seedQueueEnabled;
  final int? seedQueueSize;
  final bool startAddedTorrents;
  final bool renamePartialFiles;
  final int? cacheSizeMb;

  factory TransmissionSession.fromJson(Map<String, dynamic> json) {
    return TransmissionSession(
      version: json['version']?.toString() ?? '',
      rpcVersion: intOrNull(json['rpc-version']),
      downloadDir: json['download-dir']?.toString() ?? '',
      incompleteDir: json['incomplete-dir']?.toString() ?? '',
      incompleteDirEnabled: parseBool(json['incomplete-dir-enabled']),
      altSpeedEnabled: parseBool(json['alt-speed-enabled']),
      speedLimitDownKbPerSec: parseInt(json['speed-limit-down']),
      speedLimitDownEnabled: parseBool(json['speed-limit-down-enabled']),
      speedLimitUpKbPerSec: parseInt(json['speed-limit-up']),
      speedLimitUpEnabled: parseBool(json['speed-limit-up-enabled']),
      peerPort: intOrNull(json['peer-port']),
      peerPortRandomOnStart: parseBool(json['peer-port-random-on-start']),
      portForwardingEnabled: parseBool(json['port-forwarding-enabled']),
      encryption: json['encryption']?.toString() ?? '',
      peerLimitGlobal: intOrNull(json['peer-limit-global']),
      peerLimitPerTorrent: intOrNull(json['peer-limit-per-torrent']),
      seedRatioLimit: doubleOrNull(json['seedRatioLimit']),
      seedRatioLimited: parseBool(json['seedRatioLimited']),
      idleSeedingLimitMinutes: intOrNull(json['idle-seeding-limit']),
      idleSeedingLimitEnabled: parseBool(json['idle-seeding-limit-enabled']),
      blocklistEnabled: parseBool(json['blocklist-enabled']),
      blocklistSize: intOrNull(json['blocklist-size']),
      downloadQueueEnabled: parseBool(json['download-queue-enabled']),
      downloadQueueSize: intOrNull(json['download-queue-size']),
      seedQueueEnabled: parseBool(json['seed-queue-enabled']),
      seedQueueSize: intOrNull(json['seed-queue-size']),
      startAddedTorrents: parseBool(json['start-added-torrents']),
      renamePartialFiles: parseBool(json['rename-partial-files']),
      cacheSizeMb: intOrNull(json['cache-size-mb']),
    );
  }
}

/// `session-stats`: the aggregate counters, without listing any torrent.
class TransmissionStats {
  const TransmissionStats({
    required this.downloadSpeed,
    required this.uploadSpeed,
    required this.torrentCount,
    required this.activeTorrentCount,
    required this.pausedTorrentCount,
    required this.downloadedBytes,
    required this.uploadedBytes,
  });

  /// Bytes per second.
  final int downloadSpeed;
  final int uploadSpeed;

  final int torrentCount;
  final int activeTorrentCount;
  final int pausedTorrentCount;

  /// Cumulative totals for the current session.
  final int downloadedBytes;
  final int uploadedBytes;

  String get downloadSpeedLabel => formatSpeed(downloadSpeed);

  String get uploadSpeedLabel => formatSpeed(uploadSpeed);

  factory TransmissionStats.fromJson(Map<String, dynamic> json) {
    final current = json['current-stats'];
    final currentMap = current is Map
        ? current.cast<String, dynamic>()
        : const <String, dynamic>{};
    return TransmissionStats(
      downloadSpeed: parseInt(json['downloadSpeed']),
      uploadSpeed: parseInt(json['uploadSpeed']),
      torrentCount: parseInt(json['torrentCount']),
      activeTorrentCount: parseInt(json['activeTorrentCount']),
      pausedTorrentCount: parseInt(json['pausedTorrentCount']),
      downloadedBytes: parseInt(currentMap['downloadedBytes']),
      uploadedBytes: parseInt(currentMap['uploadedBytes']),
    );
  }
}
