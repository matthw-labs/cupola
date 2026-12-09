import 'package:cupola/core/utils/dynamic_map_utils.dart';

import 'parse_utils.dart';

/// What qBittorrent does when a torrent reaches the seed ratio limit.
///
/// The values and the words are the WebUI API wiki's own, under *Get
/// application preferences*, "Possible values of `max_ratio_act`".
enum QbittorrentRatioAction {
  pause(0, 'Pause torrent'),
  remove(1, 'Remove torrent');

  const QbittorrentRatioAction(this.code, this.label);

  final int code;
  final String label;

  static QbittorrentRatioAction? fromCode(int? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// The `encryption` preference, with the wiki's words for the three values.
enum QbittorrentEncryption {
  prefer(0, 'Prefer encryption'),
  forceOn(1, 'Force encryption on'),
  forceOff(2, 'Force encryption off');

  const QbittorrentEncryption(this.code, this.label);

  final int code;
  final String label;

  static QbittorrentEncryption? fromCode(int? code) {
    for (final value in values) {
      if (value.code == code) return value;
    }
    return null;
  }
}

/// The part of qBittorrent's application preferences this app reads and writes,
/// and **nothing else**.
///
/// **The document is a secret.** `/api/v2/app/preferences` also carries the
/// proxy credentials (`proxy_username`, `proxy_password`), the Web UI's user
/// name and password hash, every save path and the mail and DDNS credentials.
/// None of that may reach this app: [QbittorrentPreferences.fromJson] reads the
/// ten fields above out of the answer and the answer is then dropped, so no
/// model, no `toString`, no log line and no error text can hold one. A new field
/// here is a review question, not a convenience.
///
/// The names are the WebUI API wiki's (*Get application preferences*), and the
/// two enums carry the wiki's own words for their values.
class QbittorrentPreferences {
  const QbittorrentPreferences({
    required this.queueingEnabled,
    required this.maxActiveDownloads,
    required this.maxActiveUploads,
    required this.maxActiveTorrents,
    required this.maxRatioEnabled,
    required this.maxRatio,
    required this.maxRatioAct,
    required this.maxConnec,
    required this.maxUploads,
    required this.encryption,
  });

  final bool queueingEnabled;

  /// **Nullable on purpose**: a daemon that did not send `max_active_downloads`
  /// and one whose queue allows none are different facts, and the row has to
  /// read `—` for the first rather than claim a limit nobody set.
  final int? maxActiveDownloads;
  final int? maxActiveUploads;
  final int? maxActiveTorrents;

  /// A switch has to stand in one position, and off is the safe one to show
  /// for a setting the daemon never mentioned; the flags stay non-nullable for
  /// that reason, as the Session tab's Transmission preferences do.
  final bool maxRatioEnabled;

  final double? maxRatio;
  final QbittorrentRatioAction? maxRatioAct;

  final int? maxConnec;
  final int? maxUploads;

  final QbittorrentEncryption? encryption;

  factory QbittorrentPreferences.fromJson(Map<String, dynamic> json) {
    return QbittorrentPreferences(
      queueingEnabled: parseBool(json['queueing_enabled']),
      maxActiveDownloads: intOrNull(json['max_active_downloads']),
      maxActiveUploads: intOrNull(json['max_active_uploads']),
      maxActiveTorrents: intOrNull(json['max_active_torrents']),
      maxRatioEnabled: parseBool(json['max_ratio_enabled']),
      maxRatio: doubleOrNull(json['max_ratio']),
      maxRatioAct: QbittorrentRatioAction.fromCode(
        intOrNull(json['max_ratio_act']),
      ),
      maxConnec: intOrNull(json['max_connec']),
      maxUploads: intOrNull(json['max_uploads']),
      encryption: QbittorrentEncryption.fromCode(intOrNull(json['encryption'])),
    );
  }
}
