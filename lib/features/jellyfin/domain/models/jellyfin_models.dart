/// The three Jellyfin payloads that are *not* `BaseItemDto`, kept as their own
/// DTOs before they are reduced to the shared Stream models.
///
/// `PublicSystemInfo`, `UserDto` and `VirtualFolderInfo` each carry fields the
/// Stream contract has no room for but the app still reasons about: the server
/// name, whether a user is disabled, a library's physical locations, so they get
/// a thin typed layer instead of being read out of raw maps at the call site.
/// Everything else on the wire is a `BaseItemDto` and goes straight through
/// `jellyfin_item_mapper.dart`.
///
/// Constructors are pure and take a decoded map, so they remain safe to run
/// inside `Isolate.run` alongside the item mappers.
library;

import 'package:flutter/foundation.dart';

import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/jellyfin/domain/models/jellyfin_units.dart';
import 'package:cupola/features/stream/domain/models/stream_library.dart';
import 'package:cupola/features/stream/domain/stream_server_client.dart';

/// Which of the two credential kinds the slot holds, as far as the elevated
/// reads are concerned: the Users, Devices, Tasks and Libraries tabs, and
/// the Overview's libraries.
enum JellyfinCredentialKind {
  /// An API key: Administrator by construction, with no user behind it.
  apiKey,

  /// A user token whose policy is `IsAdministrator`.
  administrator,

  /// A user token without it: plays and browses, and cannot read the elevated
  /// endpoints.
  user,

  /// `/Users/Me` did not answer. Nothing is withheld on a guess.
  unknown;

  /// Whether the elevated reads are known to be out of reach.
  bool get lacksAdministrator => this == JellyfinCredentialKind.user;
}

/// `GET /System/Info/Public`: the one endpoint that takes no credential.
///
/// Answering this proves the box is up and the base URL points at a Jellyfin,
/// which is what lets the app tell "server down" apart from "token rejected"
/// instead of surfacing both as one timeout.
@immutable
class JellyfinPublicSystemInfo {
  const JellyfinPublicSystemInfo({
    required this.version,
    required this.serverName,
    required this.id,
  });

  /// e.g. `10.11.11`. Null when the field is absent, which in practice means the
  /// address answered but is not a Jellyfin.
  final String? version;
  final String? serverName;
  final String? id;

  factory JellyfinPublicSystemInfo.fromJson(Map<String, dynamic> json) {
    return JellyfinPublicSystemInfo(
      version: stringOrNull(json['Version']),
      serverName: stringOrNull(json['ServerName']),
      id: stringOrNull(json['Id']),
    );
  }

  /// Whether this response actually came from a Jellyfin server.
  ///
  /// A reverse proxy landing page happily returns 200 with a body that decodes
  /// to something; without this check the version probe would report success on
  /// an address that has no Jellyfin behind it at all.
  bool get isJellyfin => version != null;
}

/// `GET /Users`: one household member.
///
/// This endpoint is the *only* way to obtain a user id for this integration: an
/// API key authenticates as Administrator with an **empty** `UserId` claim, so
/// every user-scoped query (resume points, next-up, unplayed) has to be told
/// explicitly whose watch state to read.
@immutable
class JellyfinUserDto {
  const JellyfinUserDto({
    required this.id,
    required this.name,
    required this.isAdministrator,
    required this.isDisabled,
    required this.lastActivityAt,
  });

  final String id;
  final String name;
  final bool isAdministrator;
  final bool isDisabled;

  /// `LastActivityDate`, already parsed. Null when the user has never signed in.
  final DateTime? lastActivityAt;

  factory JellyfinUserDto.fromJson(Map<String, dynamic> json) {
    final policy = json['Policy'];
    final policyMap = policy is Map
        ? policy.cast<String, dynamic>()
        : const <String, dynamic>{};
    return JellyfinUserDto(
      id: json['Id']?.toString() ?? '',
      name: json['Name']?.toString() ?? '',
      isAdministrator: policyMap['IsAdministrator'] == true,
      isDisabled: policyMap['IsDisabled'] == true,
      lastActivityAt: _parseDate(json['LastActivityDate']),
    );
  }

  StreamViewer toStreamViewer() => StreamViewer(id: id, name: name);
}

/// `GET /Library/VirtualFolders`: one library.
@immutable
class JellyfinVirtualFolder {
  const JellyfinVirtualFolder({
    required this.itemId,
    required this.name,
    required this.collectionType,
    required this.locations,
    required this.refreshProgress,
    required this.refreshStatus,
  });

  /// `ItemId`: the `CollectionFolder`'s own id.
  ///
  /// Not `Id` and not the folder's name: this is the value `/Items?parentId=`
  /// scopes on and the `{itemId}` that `POST /Items/{itemId}/Refresh` rescans, so
  /// it is the only one of the three that is useful downstream.
  final String itemId;

  final String name;

  /// `movies`, `tvshows`, `music`, `musicvideos`, `boxsets`, `books`, `photos`,
  /// `homevideos`, `playlists`, `livetv` or `folders`. Absent on a mixed-content
  /// library, which is exactly why the kind falls back to `other`.
  final String? collectionType;

  /// Physical paths behind the library. Not shown anywhere yet, but it is the
  /// only field that distinguishes two libraries with the same name.
  final List<String> locations;

  /// 0–100 while a scan is running on this library. Absent when idle.
  final double? refreshProgress;

  /// e.g. `Idle`, `Queued`, `Active`. Absent on older servers, which is why
  /// [isRefreshing] can fall back to the progress figure.
  final String? refreshStatus;

  factory JellyfinVirtualFolder.fromJson(Map<String, dynamic> json) {
    final locations = json['Locations'];
    final progress = json['RefreshProgress'];
    return JellyfinVirtualFolder(
      itemId: json['ItemId']?.toString() ?? '',
      name: json['Name']?.toString() ?? '',
      collectionType: stringOrNull(json['CollectionType'])?.toLowerCase(),
      locations: locations is List
          ? locations.map((value) => value.toString()).toList(growable: false)
          : const [],
      refreshProgress: progress is num
          ? progress.toDouble()
          : double.tryParse(progress?.toString() ?? ''),
      refreshStatus: stringOrNull(json['RefreshStatus']),
    );
  }

  /// Statuses that mean "no scan is running".
  ///
  /// Matched case-insensitively and by exclusion: the set of terminal statuses
  /// is small and stable, whereas the set of in-progress ones has grown across
  /// releases, so treating an unknown status as "refreshing" fails in the
  /// direction that merely shows a spinner one refresh too long.
  static const _idleStatuses = {
    'idle',
    'complete',
    'completed',
    'cancelled',
    'canceled',
    'failed',
  };

  bool get isRefreshing {
    final status = refreshStatus;
    if (status != null && status.isNotEmpty) {
      return !_idleStatuses.contains(status.toLowerCase());
    }
    // No status field: a progress figure only appears while a scan is live, but
    // a completed scan can leave 100 behind for a moment.
    final progress = refreshProgress;
    return progress != null && progress >= 0 && progress < 100;
  }

  StreamLibraryKind get kind {
    switch (collectionType) {
      case 'movies':
        return StreamLibraryKind.movies;
      case 'tvshows':
        return StreamLibraryKind.shows;
      case 'music':
        return StreamLibraryKind.music;
      case 'photos':
      case 'homevideos':
        return StreamLibraryKind.photos;
      // `musicvideos`, `boxsets`, `books`, `playlists`, `livetv`, `folders` and
      // mixed-content libraries (no CollectionType at all) have no glyph of
      // their own and no useful item vocabulary.
      default:
        return StreamLibraryKind.other;
    }
  }

  StreamLibrary toStreamLibrary() => StreamLibrary(
    id: itemId,
    name: name,
    kind: kind,
    // `VirtualFolderInfo` carries no item count, and deriving one would cost an
    // extra `/Items?limit=1` round trip per library on every dashboard refresh
    // just to read `TotalRecordCount`.
    itemCount: null,
    // **Always null on Jellyfin, and not an oversight.** There is no per-library
    // last-scan timestamp anywhere in the API: scanning is a single global
    // scheduled task ("Scan Media Library") and a library exposes only live
    // progress, never a completion time. `StreamLibrary.lastScannedAt` is
    // nullable precisely because Plex has this and Jellyfin does not.
    lastScannedAt: null,
    isRefreshing: isRefreshing,
  );
}

/// Jellyfin timestamps are ISO-8601 with a `Z` or an offset; anything else is
/// treated as absent rather than throwing inside a list mapper.
DateTime? _parseDate(Object? raw) {
  final value = stringOrNull(raw);
  if (value == null) return null;
  return DateTime.tryParse(value);
}

/// Top-level entry points for `Isolate.run`: a closure would capture the
/// enclosing service and fail to send.
List<JellyfinUserDto> jellyfinUsersFromJson(Object? raw) =>
    jsonObjects(raw, JellyfinUserDto.fromJson);

List<JellyfinVirtualFolder> jellyfinVirtualFoldersFromJson(Object? raw) =>
    jsonObjects(raw, JellyfinVirtualFolder.fromJson);

@immutable
class JellyfinDevice {
  const JellyfinDevice({
    required this.id,
    required this.name,
    required this.appName,
    required this.appVersion,
    required this.lastUserName,
    required this.lastActivityAt,
  });

  final String id;
  final String name;
  final String appName;
  final String appVersion;
  final String lastUserName;
  final DateTime? lastActivityAt;

  factory JellyfinDevice.fromJson(Map<String, dynamic> json) => JellyfinDevice(
    id: json['Id']?.toString() ?? '',
    name: json['Name']?.toString() ?? '',
    appName: json['AppName']?.toString() ?? '',
    appVersion: json['AppVersion']?.toString() ?? '',
    lastUserName: json['LastUserName']?.toString() ?? '',
    lastActivityAt: _parseDate(json['DateLastActivity']),
  );
}

@immutable
class JellyfinScheduledTask {
  const JellyfinScheduledTask({
    required this.id,
    required this.name,
    required this.state,
    required this.progress,
    required this.lastStatus,
    required this.lastStartedAt,
    required this.lastEndedAt,
    required this.errorMessage,
  });

  final String id;
  final String name;
  final String state;
  final double? progress;
  final String lastStatus;
  final DateTime? lastStartedAt;
  final DateTime? lastEndedAt;
  final String errorMessage;

  bool get isRunning => state.toLowerCase() == 'running';
  bool get failed => lastStatus.toLowerCase() == 'failed';

  factory JellyfinScheduledTask.fromJson(Map<String, dynamic> json) {
    final last = json['LastExecutionResult'];
    final result = last is Map
        ? last.cast<String, dynamic>()
        : const <String, dynamic>{};
    final rawProgress = json['CurrentProgressPercentage'];
    return JellyfinScheduledTask(
      id: json['Id']?.toString() ?? '',
      name: json['Name']?.toString() ?? '',
      state: json['State']?.toString() ?? '',
      progress: rawProgress is num
          ? rawProgress.toDouble()
          : double.tryParse(rawProgress?.toString() ?? ''),
      lastStatus: result['Status']?.toString() ?? '',
      lastStartedAt: _parseDate(result['StartTimeUtc']),
      lastEndedAt: _parseDate(result['EndTimeUtc']),
      errorMessage: result['ErrorMessage']?.toString() ?? '',
    );
  }
}

/// The device rows, already out of their `Items` envelope.
///
/// Shaped like every other mapper in this file (rows in, models out), so it
/// stays pure and top-level-safe for `Isolate.run`. `JellyfinClient.getDevices`
/// strips the envelope before calling it, and did so already: unwrapping in
/// both places left one response shape with two owners.
List<JellyfinDevice> jellyfinDevicesFromJson(Object? raw) =>
    jsonObjects(raw, JellyfinDevice.fromJson);

List<JellyfinScheduledTask> jellyfinTasksFromJson(Object? raw) =>
    jsonObjects(raw, JellyfinScheduledTask.fromJson);

/// One row of `GET /System/ActivityLog/Entries`: something the server recorded,
/// with when it happened and how serious it was.
///
/// The MediaBrowser family's own model: Jellyfin and Emby answer the same
/// `{Items, TotalRecordCount}` envelope with these five fields (the demo world
/// serves it for both, `lib/demo/world/fakes/media_fakes.dart`). [name] is the
/// whole sentence the server wrote, already naming who and what, so the tab
/// prints it as it came rather than re-composing a sentence from parts.
@immutable
class JellyfinActivityEntry {
  const JellyfinActivityEntry({
    required this.id,
    required this.name,
    required this.type,
    required this.at,
    required this.severity,
  });

  final String id;
  final String name;

  /// The server's word for what happened (`VideoPlayback`, `ItemAdded`, ...).
  /// Read for the row's icon, never printed: it is not a user's vocabulary.
  final String type;

  /// `Date`, already parsed. Null when the server sent none.
  final DateTime? at;

  /// `Information`, `Warning` or `Error`.
  final String severity;

  bool get isWarning => severity.toLowerCase() == 'warning';
  bool get isError => severity.toLowerCase() == 'error';

  factory JellyfinActivityEntry.fromJson(Map<String, dynamic> json) =>
      JellyfinActivityEntry(
        id: json['Id']?.toString() ?? '',
        name: json['Name']?.toString() ?? '',
        type: json['Type']?.toString() ?? '',
        at: _parseDate(json['Date']),
        severity: json['Severity']?.toString() ?? '',
      );
}

/// The activity rows, already out of their `Items` envelope.
List<JellyfinActivityEntry> jellyfinActivityEntriesFromJson(Object? raw) =>
    jsonObjects(raw, JellyfinActivityEntry.fromJson);

/// One answer of the activity log, with the server's own count kept beside
/// the rows: the answer is one page of a longer log, so a row count read
/// from it alone would claim the log ends where the page does.
@immutable
class JellyfinActivityLogPage {
  const JellyfinActivityLogPage({required this.entries, this.totalCount});

  final List<JellyfinActivityEntry> entries;

  /// `TotalRecordCount`, or null when the answer carried none.
  final int? totalCount;
}

/// `GET /System/Info`: what the box says about itself.
///
/// The authenticated twin of `System/Info/Public`, and the same read the
/// credential probe already makes for its `Version` and throws away. It names
/// the server, its operating system, its version, and whether it is holding an
/// update, which is the one figure no other screen in the app can answer.
///
/// Emby answers the same fields (`test/fixtures/emby/system_info.json` is a
/// real 4.10.2 answer); Jellyfin's are the public fixture's plus
/// `HasUpdateAvailable` (the demo world serves that answer). A field the server
/// omitted stays null and is drawn as an em dash, never as a zero or a "No".
@immutable
class JellyfinServerFacts {
  const JellyfinServerFacts({
    required this.serverName,
    required this.operatingSystem,
    required this.version,
    required this.hasUpdateAvailable,
  });

  final String? serverName;
  final String? operatingSystem;
  final String? version;

  /// `HasUpdateAvailable`, or null when the server did not say.
  final bool? hasUpdateAvailable;

  factory JellyfinServerFacts.fromJson(Map<String, dynamic> json) {
    final update = json['HasUpdateAvailable'];
    return JellyfinServerFacts(
      serverName: _text(json['ServerName']),
      operatingSystem: _text(json['OperatingSystem']),
      version: _text(json['Version']),
      hasUpdateAvailable: update is bool ? update : null,
    );
  }

  static String? _text(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }
}

/// One playlist, from `GET /Items?includeItemTypes=Playlist`
/// (Jellyfin's OpenAPI: `paths./Items.get`, whose `includeItemTypes` accepts
/// `Playlist`; the answer is the same `BaseItemDtoQueryResult` every item query
/// returns).
///
/// Only the fields the list draws are kept: `ChildCount` is how many entries it
/// holds, `RunTimeTicks` their total run time, and `MediaType` (`Video`,
/// `Audio`, `Photo`, `Book`) the word for what it holds. There is no update
/// date in this answer, so the row says none rather than borrowing one.
@immutable
class JellyfinPlaylist {
  const JellyfinPlaylist({
    required this.id,
    required this.title,
    required this.itemCount,
    required this.durationMs,
    required this.mediaType,
  });

  final String id;
  final String title;

  /// `ChildCount`, or null when the server did not say.
  final int? itemCount;

  /// `RunTimeTicks` in milliseconds, or null when absent or zero.
  final int? durationMs;

  /// `MediaType` lowered (`video`, `audio`, ...), or null when absent or
  /// `Unknown`.
  final String? mediaType;

  factory JellyfinPlaylist.fromJson(Map<String, dynamic> json) {
    final media = json['MediaType']?.toString().trim().toLowerCase();
    return JellyfinPlaylist(
      id: json['Id']?.toString() ?? '',
      title: json['Name']?.toString() ?? '',
      itemCount: jellyfinInt(json['ChildCount']),
      durationMs: jellyfinMillisecondsFromTicks(
        json['RunTimeTicks'],
        zeroAsNull: true,
      ),
      mediaType: media == null || media.isEmpty || media == 'unknown'
          ? null
          : media,
    );
  }
}

/// The playlist rows, already out of their `Items` envelope.
List<JellyfinPlaylist> jellyfinPlaylistsFromJson(Object? raw) =>
    jsonObjects(raw, JellyfinPlaylist.fromJson);
