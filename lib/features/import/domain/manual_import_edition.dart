import 'package:flutter/foundation.dart';

import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';

/// One release of an album (an edition), as Lidarr lists it under the album's
/// `releases`: the Lidarr field names, read from the scan's album map.
@immutable
class ManualImportRelease {
  final int id;
  final String title;
  final String? disambiguation;
  final int trackCount;
  final int mediumCount;

  /// Lidarr's computed format, such as `2xCD, Digital Media`. See
  /// [editionFormatWords] for the words the sheet prints.
  final String? format;
  final List<String> country;
  final List<String> label;
  final bool monitored;

  const ManualImportRelease({
    required this.id,
    required this.title,
    this.disambiguation,
    this.trackCount = 0,
    this.mediumCount = 0,
    this.format,
    this.country = const [],
    this.label = const [],
    this.monitored = false,
  });

  factory ManualImportRelease.fromJson(Map<String, dynamic> json) {
    return ManualImportRelease(
      id: intOrNull(json['id']) ?? 0,
      title: stringOrNull(json['title']) ?? 'Untitled release',
      disambiguation: stringOrNull(json['disambiguation']),
      trackCount: intOrNull(json['trackCount']) ?? 0,
      mediumCount: intOrNull(json['mediumCount']) ?? 0,
      format: stringOrNull(json['format']),
      country: _namesOf(json['country']),
      label: _namesOf(json['label']),
      monitored: json['monitored'] == true,
    );
  }

  /// What the Review calls the edition: its disambiguation when Lidarr has one
  /// (`20th Anniversary Edition`), else its title.
  String get displayName {
    final note = disambiguation?.trim();
    return note == null || note.isEmpty ? title : note;
  }

  /// The title, with the disambiguation in parentheses when there is one:
  /// `Meteora (20th Anniversary Edition)`.
  String get fullTitle {
    final note = disambiguation?.trim();
    return note == null || note.isEmpty ? title : '$title ($note)';
  }

  /// Lidarr's format in the Review's words; see [editionFormatWords].
  String? get formatWords => editionFormatWords(format);

  /// The second line of a release's row: `2 CD · 89 tracks · US · Warner`.
  /// Whatever Lidarr did not send is left out, not printed as a dash.
  String get detailLine {
    return [
      ?editionFormatWords(format),
      if (trackCount == 1)
        '1 track'
      else if (trackCount > 1)
        '$trackCount tracks',
      if (country.isNotEmpty) country.first,
      if (label.isNotEmpty) label.first,
    ].join(dotSeparator);
  }

  static List<String> _namesOf(Object? value) {
    if (value is! List) return const [];
    return [
      for (final item in value)
        if (item is String && item.trim().isNotEmpty)
          item.trim()
        else if (item is Map && stringOrNull(item['name']) != null)
          stringOrNull(item['name'])!,
    ];
  }
}

/// Lidarr's format words in the Review's: `2xCD, Digital Media` reads
/// `2 CD, Digital`, `CD` reads `CD`, and a `12" Vinyl` reads `Vinyl`. Null
/// when there is nothing to say. Each part is read on its own, so a format
/// Lidarr names that this rule does not know is printed as Lidarr wrote it.
String? editionFormatWords(String? format) {
  final raw = format?.trim();
  if (raw == null || raw.isEmpty) return null;
  final words = [
    for (final part in raw.split(',')) _formatPart(part.trim()),
  ].where((word) => word.isNotEmpty).join(', ');
  return words.isEmpty ? null : words;
}

final _inchSize = RegExp(r'\d+"\s*');
final _countedMedium = RegExp(r'^(\d+)x(.+)$');

String _formatPart(String part) {
  // A 12" record is a vinyl; the size is Lidarr's detail, not the Review's.
  var word = part.replaceAll(_inchSize, '').trim();
  final counted = _countedMedium.firstMatch(word);
  if (counted != null) {
    final count = int.parse(counted.group(1)!);
    final medium = counted.group(2)!.trim();
    word = count > 1 ? '$count $medium' : medium;
  }
  return word == 'Digital Media' ? 'Digital' : word;
}

/// The Lidarr album map's own releases, parsed. Empty when the scan did not
/// carry them: the Review then offers no edition and says nothing about one.
extension ManualImportItemReleases on ManualImportItem {
  List<ManualImportRelease> get albumReleases {
    final releases = album?['releases'];
    if (releases is! List) return const [];
    return [
      for (final release in releases)
        if (release is Map) ManualImportRelease.fromJson(stringKeyMap(release)),
    ].where((release) => release.id > 0).toList(growable: false);
  }
}

/// Whether Lidarr refused the file: it carries a permanent rejection. A sample
/// is not refused, it is a file the arr matched and only warns about; a file
/// already in the library is not one to refuse either. Identity rejections do
/// count: a file compared with a release that holds none of its tracks is
/// refused as unknown, and it has no track to be ready with.
bool manualImportRefusedByLidarr(ManualImportItem item) {
  return !item.isAlreadyImported &&
      !item.isSample &&
      item.rejections.any((rejection) => rejection.isPermanent);
}

/// What the Review offers an album whose files Lidarr refused: the release it
/// compared them with, and every release the album has.
@immutable
class ManualImportEditionOffer {
  final ManualImportRelease compared;
  final List<ManualImportRelease> releases;

  /// The album group's file count: `89` in `The download has 89 files`.
  final int fileCount;

  const ManualImportEditionOffer({
    required this.compared,
    required this.releases,
    required this.fileCount,
  });
}

/// The offer for one album's files, or null.
///
/// Offered only when all of [albumFiles] are one album, the album has more
/// than one release, Lidarr's compared release is among them, and the files
/// outnumber that release's tracks: the case where another edition may fit
/// the download better. The caller decides which files are refused.
ManualImportEditionOffer? manualImportEditionOffer(
  List<ManualImportItem> albumFiles,
) {
  if (albumFiles.isEmpty) return null;
  final key = manualImportAlbumKey(albumFiles.first);
  if (key == null) return null;
  if (albumFiles.any((item) => manualImportAlbumKey(item) != key)) return null;

  final first = albumFiles.first;
  final releases = first.albumReleases;
  if (releases.length < 2) return null;
  final comparedId = first.albumReleaseId;
  if (comparedId == null) return null;
  final compared = releases.where((release) => release.id == comparedId);
  if (compared.isEmpty) return null;
  final release = compared.first;
  if (albumFiles.length <= release.trackCount) return null;

  return ManualImportEditionOffer(
    compared: release,
    releases: releases,
    fileCount: albumFiles.length,
  );
}

/// The release the sheet starts on: the one that has as many tracks as the
/// download has files, when exactly one does; else the one Lidarr compared
/// with. Null when there is no release to start on.
ManualImportRelease? manualImportEditionPreselect({
  required List<ManualImportRelease> releases,
  required int? comparedId,
  required int fileCount,
}) {
  final matching = releases
      .where((release) => release.trackCount == fileCount)
      .toList(growable: false);
  if (matching.length == 1) return matching.single;
  for (final release in releases) {
    if (release.id == comparedId) return release;
  }
  return null;
}

/// The Review's items after a re-check: each file of [paths] is replaced by
/// the answer for it, matched by id and falling back to path. Files outside
/// [paths] stay as they were, and so does a file the answer does not name.
List<ManualImportItem> manualImportReplaceRechecked({
  required List<ManualImportItem> items,
  required List<ManualImportItem> answers,
  required Set<String> paths,
  required int albumReleaseId,
}) {
  ManualImportItem? answerFor(ManualImportItem item) {
    for (final answer in answers) {
      if (answer.id > 0 && answer.id == item.id) return answer;
    }
    for (final answer in answers) {
      if (answer.path == item.path) return answer;
    }
    return null;
  }

  ManualImportItem replaced(ManualImportItem item) {
    if (!paths.contains(item.path)) return item;
    final answer = answerFor(item);
    if (answer == null) return item;
    return _keepingReleases(answer, item).withAlbumRelease(albumReleaseId);
  }

  return [for (final item in items) replaced(item)];
}

/// The answer, with the album's releases kept when the answer does not carry
/// them. The edition the Review names is read from them, so a reply without
/// them would lose the edition the user just chose.
ManualImportItem _keepingReleases(
  ManualImportItem answer,
  ManualImportItem item,
) {
  final album = answer.album ?? item.album;
  final releases = item.album?['releases'];
  if (album == null || album['releases'] is List || releases is! List) {
    return answer.copyWith(album: album);
  }
  return answer.copyWith(album: {...album, 'releases': releases});
}

/// A re-check of one album against one release, in flight or failed. Nothing
/// was imported: the state only says the Review is waiting or has to be asked
/// again.
@immutable
class ManualImportEditionCheck {
  final String albumKey;
  final ManualImportRelease release;
  final int fileCount;

  /// Null while the request is in flight.
  final Object? error;
  final String? message;

  const ManualImportEditionCheck.running({
    required this.albumKey,
    required this.release,
    required this.fileCount,
  }) : error = null,
       message = null;

  const ManualImportEditionCheck.failed({
    required this.albumKey,
    required this.release,
    required this.fileCount,
    required this.error,
    required this.message,
  });

  bool get isRunning => error == null;
}
