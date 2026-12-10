import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

class ManualImportRootFolder {
  final int id;
  final String path;
  final String? name;
  final bool accessible;
  final int? freeSpace;

  const ManualImportRootFolder({
    required this.id,
    required this.path,
    this.name,
    this.accessible = true,
    this.freeSpace,
  });

  factory ManualImportRootFolder.fromJson(Map<String, dynamic> json) {
    return ManualImportRootFolder(
      id: intOrNull(json['id']) ?? 0,
      path: stringOrNull(json['path']) ?? '',
      name: stringOrNull(json['name']),
      accessible: json['accessible'] != false,
      freeSpace: intOrNull(json['freeSpace']),
    );
  }

  String get displayName => name ?? manualImportPathName(path);
}

class ManualImportFileSystemEntry {
  final String type;
  final String name;
  final String path;
  final String? lastModified;
  final String? extension;
  final int? size;

  const ManualImportFileSystemEntry({
    required this.type,
    required this.name,
    required this.path,
    this.lastModified,
    this.extension,
    this.size,
  });

  factory ManualImportFileSystemEntry.fromJson(Map<String, dynamic> json) {
    final path = stringOrNull(json['path']) ?? '';
    return ManualImportFileSystemEntry(
      type: stringOrNull(json['type']) ?? 'folder',
      name: stringOrNull(json['name']) ?? manualImportPathName(path),
      path: path,
      lastModified: stringOrNull(json['lastModified']),
      extension: stringOrNull(json['extension']),
      size: intOrNull(json['size']),
    );
  }
}

class ManualImportFileSystemResult {
  final String? parent;
  final List<ManualImportFileSystemEntry> directories;
  final List<ManualImportFileSystemEntry> files;

  const ManualImportFileSystemResult({
    this.parent,
    this.directories = const [],
    this.files = const [],
  });

  factory ManualImportFileSystemResult.fromJson(Map<String, dynamic> json) {
    return ManualImportFileSystemResult(
      parent: stringOrNull(json['parent']),
      directories: jsonObjects(
        json['directories'],
        ManualImportFileSystemEntry.fromJson,
      ),
      files: jsonObjects(json['files'], ManualImportFileSystemEntry.fromJson),
    );
  }
}

class ManualImportRejection {
  final String reason;
  final String type;

  const ManualImportRejection({required this.reason, required this.type});

  factory ManualImportRejection.fromJson(Map<String, dynamic> json) {
    return ManualImportRejection(
      reason:
          stringOrNull(json['reason']) ??
          stringOrNull(json['message']) ??
          'Cannot import this file.',
      type: stringOrNull(json['type'])?.toLowerCase() ?? 'permanent',
    );
  }

  bool get isPermanent => type == 'permanent';
}

class ManualImportItem {
  final int id;
  final String path;
  final String? relativePath;
  final String? folderName;
  final String name;
  final int size;
  final Map<String, dynamic>? movie;
  final int? movieFileId;
  final Map<String, dynamic>? series;
  final int? seasonNumber;
  final List<Map<String, dynamic>> episodes;
  final int? episodeFileId;
  final Map<String, dynamic>? artist;
  final Map<String, dynamic>? album;
  final int? albumReleaseId;
  final List<Map<String, dynamic>> tracks;

  /// Readarr, captured in `test/fixtures/readarr/manualimport_matched.json`:
  /// the matched author and book maps, and the edition as a foreign id string
  /// at the top level, not a nested edition object.
  final Map<String, dynamic>? author;
  final Map<String, dynamic>? book;
  final String? foreignEditionId;

  /// Readarr's per-file `replaceExistingFiles`, as the scan returned it.
  final bool replaceExistingFiles;

  /// The Lidarr track file this very file already is, set by the service when a
  /// scan of a library folder matches it (see `ManualImportService`). Lidarr
  /// sends no such field on an item, so [fromJson] never reads it.
  final int? trackFileId;
  final Map<String, dynamic>? quality;
  final List<dynamic> languages;
  final String? releaseGroup;
  final String? downloadId;
  final int indexerFlags;
  final String? releaseType;
  final bool disableReleaseSwitching;
  final List<ManualImportRejection> rejections;

  const ManualImportItem({
    required this.id,
    required this.path,
    this.relativePath,
    this.folderName,
    required this.name,
    required this.size,
    this.movie,
    this.movieFileId,
    this.series,
    this.seasonNumber,
    this.episodes = const [],
    this.episodeFileId,
    this.artist,
    this.album,
    this.albumReleaseId,
    this.tracks = const [],
    this.author,
    this.book,
    this.foreignEditionId,
    this.replaceExistingFiles = false,
    this.trackFileId,
    this.quality,
    this.languages = const [],
    this.releaseGroup,
    this.downloadId,
    this.indexerFlags = 0,
    this.releaseType,
    this.disableReleaseSwitching = false,
    this.rejections = const [],
  });

  factory ManualImportItem.fromJson(Map<String, dynamic> json) {
    final path = stringOrNull(json['path']) ?? '';
    final rejections = jsonObjects(
      json['rejections'],
      ManualImportRejection.fromJson,
    );
    return ManualImportItem(
      id: intOrNull(json['id']) ?? path.hashCode,
      path: path,
      relativePath: stringOrNull(json['relativePath']),
      folderName: stringOrNull(json['folderName']),
      name: stringOrNull(json['name']) ?? manualImportPathName(path),
      size: intOrNull(json['size']) ?? 0,
      movie: mapOrNull(json['movie']),
      movieFileId: intOrNull(json['movieFileId']),
      series: mapOrNull(json['series']),
      seasonNumber: intOrNull(json['seasonNumber']),
      // Sonarr maps a season pack's file whose name names no episode to
      // every episode of the season, and says so: that is no reading of the
      // file, and imported as it stands it would fill the whole season.
      episodes: rejections.any(_isSeasonPackGuess)
          ? const []
          : jsonObjects(json['episodes'], (item) => item),
      episodeFileId: intOrNull(json['episodeFileId']),
      artist: mapOrNull(json['artist']),
      album: mapOrNull(json['album']),
      albumReleaseId: intOrNull(json['albumReleaseId']),
      tracks: jsonObjects(json['tracks'], (item) => item),
      author: mapOrNull(json['author']),
      book: mapOrNull(json['book']),
      foreignEditionId:
          stringOrNull(json['foreignEditionId']) ??
          stringOrNull(mapOrNull(json['book'])?['foreignEditionId']),
      replaceExistingFiles: json['replaceExistingFiles'] == true,
      quality: mapOrNull(json['quality']),
      languages: _dynamicList(json['languages']),
      releaseGroup: stringOrNull(json['releaseGroup']),
      downloadId: stringOrNull(json['downloadId']),
      indexerFlags: intOrNull(json['indexerFlags']) ?? 0,
      releaseType: stringOrNull(json['releaseType']),
      disableReleaseSwitching: json['disableReleaseSwitching'] == true,
      rejections: rejections,
    );
  }

  String get extension {
    final value = path.contains('.') ? path.split('.').last : '';
    return value.isEmpty ? 'FILE' : value.toUpperCase();
  }

  /// The file's real name on disk, extension included.
  ///
  /// Always prefer this over [name] for anything the user reads as "the file".
  /// [name] is whatever the service chose to put in its `name` field, and the
  /// \*arrs put the basename **without** the extension there, so a UI line
  /// built on [name] silently means "basename minus extension" for a real
  /// service and "basename with extension" whenever the field is absent and the
  /// [path] fallback kicks in. One label cannot mean two things.
  String get fileName => path.isEmpty ? name : manualImportPathName(path);

  /// The service already holds this very file: Radarr and Sonarr say so with
  /// the library file's id on the item, Lidarr with [trackFileId], which the
  /// service fills in from the item's tracks and their files.
  bool get isAlreadyImported {
    // Radarr/Sonarr use 0 for "no existing file" in manual import payloads.
    return (movieFileId ?? 0) > 0 ||
        (episodeFileId ?? 0) > 0 ||
        (trackFileId ?? 0) > 0;
  }

  /// The arr says this very file went in already (`Episode file already
  /// imported at 10/11/2026 09:11:21`): Sonarr lists it again while the rest
  /// of its download waits, and names no file id for it.
  bool get wasImportedFromHere =>
      rejections.any((item) => _alreadyImportedReason.hasMatch(item.reason));

  bool get hasBlockingIdentityRejection =>
      rejections.any((item) => item.isPermanent && _isIdentityRejection(item));

  bool get hasBlockingMetadataRejection =>
      rejections.any((item) => item.isPermanent && !_isIdentityRejection(item));

  /// The service says this file is a sample.
  ///
  /// A sample is fully matched, the \*arrs identify it exactly like the real
  /// rip it sits next to, so it satisfies every requirement the import payload
  /// has and arrived preselected. "Import 4 files" was really five, and the
  /// fifth was a 42 MB trailer the service would have moved into the library
  /// under the feature's name. It stays visible, keeps its match and stays
  /// tickable: this is a default, not a prohibition.
  bool get isSample =>
      rejections.any((item) => _sampleReason.hasMatch(item.reason));

  bool hasMatchFor(ServiceKey service) {
    return switch (service) {
      ServiceKey.radarr => movie != null,
      ServiceKey.sonarr => series != null && episodes.isNotEmpty,
      ServiceKey.lidarr => artist != null && album != null && tracks.isNotEmpty,
      ServiceKey.readarr => author != null && book != null,
      _ => false,
    };
  }

  /// The movie, series or artist id the service matched this file to, or null
  /// when it matched none.
  int? matchedTitleId(ServiceKey service) {
    final id = switch (service) {
      ServiceKey.radarr => intOrNull(movie?['id']),
      ServiceKey.sonarr => intOrNull(series?['id']),
      ServiceKey.lidarr => intOrNull(artist?['id']),
      ServiceKey.readarr => intOrNull(author?['id']),
      _ => null,
    };
    return id == null || id <= 0 ? null : id;
  }

  /// Whether the service matched this file to a title other than [targetId].
  bool isMatchedToOtherTitle(ServiceKey service, int targetId) {
    final id = matchedTitleId(service);
    return id != null && id != targetId;
  }

  bool get isSelectable => !isAlreadyImported;

  bool isReadyForImportFor(ServiceKey service) {
    return isSelectable && !hasBlockingRequirementsFor(service);
  }

  /// Whether this file, already in the library, can be handed over again.
  ///
  /// The deliberate exception to [isSelectable]. Review lists imported files
  /// inline, the answer to "did I already take this one?", and a file the
  /// service already holds is still a file the user may want it to take again:
  /// a better rip of an episode that is already on disk is exactly the scene
  /// manual import exists for. It still needs a complete identity, which is
  /// what [hasBlockingRequirementsFor] checks; an imported file whose payload
  /// carries no match cannot be sent anywhere.
  bool isReimportableFor(ServiceKey service) {
    return isAlreadyImported && !hasBlockingRequirementsFor(service);
  }

  /// Whether this file may enter the import selection at all: freshly matched
  /// or deliberately sent again.
  bool isSubmittableFor(ServiceKey service) {
    return isReadyForImportFor(service) || isReimportableFor(service);
  }

  bool hasBlockingRequirementsFor(ServiceKey service) {
    if (!hasMatchFor(service)) return true;

    return switch (service) {
      ServiceKey.radarr => (intOrNull(movie?['id']) ?? 0) <= 0,
      ServiceKey.sonarr =>
        (intOrNull(series?['id']) ?? 0) <= 0 ||
            episodes
                .map((item) => intOrNull(item['id']))
                .whereType<int>()
                .where((id) => id > 0)
                .isEmpty,
      ServiceKey.lidarr =>
        (intOrNull(artist?['id']) ?? 0) <= 0 ||
            (intOrNull(album?['id']) ?? 0) <= 0 ||
            tracks
                .map((item) => intOrNull(item['id']))
                .whereType<int>()
                .where((id) => id > 0)
                .isEmpty,
      ServiceKey.readarr =>
        (intOrNull(author?['id']) ?? 0) <= 0 ||
            (intOrNull(book?['id']) ?? 0) <= 0,
      _ => true,
    };
  }

  ManualImportItem resolvedWithAssignment(
    ServiceKey service,
    ManualImportFixAssignment assignment,
  ) {
    var movie = this.movie;
    var series = this.series;
    var resolvedSeasonNumber = seasonNumber;
    var episodes = this.episodes;
    var artist = this.artist;
    var album = this.album;
    var resolvedAlbumReleaseId = albumReleaseId;
    var tracks = this.tracks;
    var resolvedAuthor = author;
    var resolvedBook = book;
    var resolvedForeignEditionId = foreignEditionId;

    switch (service) {
      case ServiceKey.radarr:
        movie = assignment.match.raw;
        break;
      case ServiceKey.sonarr:
        series = assignment.match.raw;
        resolvedSeasonNumber = assignment.episode?.seasonNumber ?? seasonNumber;
        episodes = assignment.episodes.isNotEmpty
            ? assignment.episodes
                  .map((item) => item.raw)
                  .toList(growable: false)
            : assignment.episode == null
            ? episodes
            : [assignment.episode!.raw];
        break;
      case ServiceKey.lidarr:
        artist = assignment.match.raw;
        final chosenAlbum = assignment.album?.raw;
        album = chosenAlbum ?? album;
        // Neither Lidarr's album nor its track carries `albumReleaseId`: the
        // release lives in the album's `releases`, and `/track?albumId=` lists
        // the tracks of the monitored one. The scan's id only holds while the
        // album is still the one the scan matched.
        resolvedAlbumReleaseId = chosenAlbum == null
            ? albumReleaseId
            : _monitoredReleaseIdOf(chosenAlbum) ??
                  (intOrNull(chosenAlbum['id']) == intOrNull(this.album?['id'])
                      ? albumReleaseId
                      : null);
        tracks = assignment.tracks.isNotEmpty
            ? assignment.tracks.map((item) => item.raw).toList(growable: false)
            : assignment.track == null
            ? tracks
            : [assignment.track!.raw];
        break;
      case ServiceKey.readarr:
        resolvedAuthor = assignment.match.raw;
        final chosenBook = assignment.book?.raw;
        if (chosenBook != null) {
          resolvedBook = chosenBook;
          resolvedForeignEditionId =
              assignment.book!.foreignEditionId ??
              stringOrNull(chosenBook['foreignEditionId']);
        } else if (intOrNull(resolvedBook?['authorId']) !=
            intOrNull(assignment.match.raw['id'])) {
          resolvedBook = null;
          resolvedForeignEditionId = null;
        }
        break;
      case _:
        break;
    }

    final resolved = ManualImportItem(
      id: id,
      path: path,
      relativePath: relativePath,
      folderName: folderName,
      name: name,
      size: size,
      movie: movie,
      movieFileId: movieFileId,
      series: series,
      seasonNumber: resolvedSeasonNumber,
      episodes: episodes,
      episodeFileId: episodeFileId,
      artist: artist,
      album: album,
      albumReleaseId: resolvedAlbumReleaseId,
      tracks: tracks,
      author: resolvedAuthor,
      book: resolvedBook,
      foreignEditionId: resolvedForeignEditionId,
      replaceExistingFiles: replaceExistingFiles,
      trackFileId: trackFileId,
      quality: quality,
      languages: languages,
      releaseGroup: releaseGroup,
      downloadId: downloadId,
      indexerFlags: indexerFlags,
      releaseType: releaseType,
      disableReleaseSwitching: disableReleaseSwitching,
      rejections: rejections,
    );

    if (!resolved.hasMatchFor(service)) {
      return resolved;
    }

    return ManualImportItem(
      id: resolved.id,
      path: resolved.path,
      relativePath: resolved.relativePath,
      folderName: resolved.folderName,
      name: resolved.name,
      size: resolved.size,
      movie: resolved.movie,
      movieFileId: resolved.movieFileId,
      series: resolved.series,
      seasonNumber: resolved.seasonNumber,
      episodes: resolved.episodes,
      episodeFileId: resolved.episodeFileId,
      artist: resolved.artist,
      album: resolved.album,
      albumReleaseId: resolved.albumReleaseId,
      tracks: resolved.tracks,
      author: resolved.author,
      book: resolved.book,
      foreignEditionId: resolved.foreignEditionId,
      replaceExistingFiles: resolved.replaceExistingFiles,
      trackFileId: resolved.trackFileId,
      quality: resolved.quality,
      languages: resolved.languages,
      releaseGroup: resolved.releaseGroup,
      downloadId: resolved.downloadId,
      indexerFlags: resolved.indexerFlags,
      releaseType: resolved.releaseType,
      disableReleaseSwitching: resolved.disableReleaseSwitching,
      rejections: _removeIdentityRejections(resolved.rejections),
    );
  }

  String get firstRejectionReason => rejections.isEmpty
      ? 'No matching media was found for this file.'
      : rejections.first.reason;

  String get mediaTitle {
    return stringOrNull(movie?['title']) ??
        stringOrNull(series?['title']) ??
        stringOrNull(album?['title']) ??
        stringOrNull(book?['title']) ??
        stringOrNull(artist?['artistName']) ??
        stringOrNull(artist?['title']) ??
        stringOrNull(author?['authorName']) ??
        'Unmatched';
  }

  String get qualityLabel {
    return _extractQualityName(quality) ?? 'Unknown';
  }

  int? get qualityId {
    final qualityMap = mapOrNull(quality?['quality']);
    final nestedQualityMap = mapOrNull(qualityMap?['quality']);
    return intOrNull(nestedQualityMap?['id']) ??
        intOrNull(qualityMap?['id']) ??
        intOrNull(quality?['id']);
  }

  String get languageLabel {
    if (languages.isEmpty) return 'Original';
    return languages
        .map((item) => (mapOrNull(item)?['name'] ?? item).toString())
        .where((item) => item.trim().isNotEmpty)
        .join(', ');
  }

  List<int> get languageIds {
    return languages
        .map((item) => intOrNull(mapOrNull(item)?['id'] ?? item))
        .whereType<int>()
        .toList(growable: false);
  }

  ManualImportItem withMetadataOverrides({
    Map<String, dynamic>? quality,
    List<dynamic>? languages,
  }) {
    return ManualImportItem(
      id: id,
      path: path,
      relativePath: relativePath,
      folderName: folderName,
      name: name,
      size: size,
      movie: movie,
      movieFileId: movieFileId,
      series: series,
      seasonNumber: seasonNumber,
      episodes: episodes,
      episodeFileId: episodeFileId,
      artist: artist,
      album: album,
      albumReleaseId: albumReleaseId,
      tracks: tracks,
      author: author,
      book: book,
      foreignEditionId: foreignEditionId,
      replaceExistingFiles: replaceExistingFiles,
      trackFileId: trackFileId,
      quality: quality ?? this.quality,
      languages: languages ?? this.languages,
      releaseGroup: releaseGroup,
      downloadId: downloadId,
      indexerFlags: indexerFlags,
      releaseType: releaseType,
      disableReleaseSwitching: disableReleaseSwitching,
      rejections: rejections,
    );
  }

  /// This file, marked as the Lidarr track file it already is. Returns a copy
  /// with [trackFileId] set and every other field untouched.
  ManualImportItem withLibraryTrackFile(int trackFileId) {
    return ManualImportItem(
      id: id,
      path: path,
      relativePath: relativePath,
      folderName: folderName,
      name: name,
      size: size,
      movie: movie,
      movieFileId: movieFileId,
      series: series,
      seasonNumber: seasonNumber,
      episodes: episodes,
      episodeFileId: episodeFileId,
      artist: artist,
      album: album,
      albumReleaseId: albumReleaseId,
      tracks: tracks,
      author: author,
      book: book,
      foreignEditionId: foreignEditionId,
      replaceExistingFiles: replaceExistingFiles,
      trackFileId: trackFileId,
      quality: quality,
      languages: languages,
      releaseGroup: releaseGroup,
      downloadId: downloadId,
      indexerFlags: indexerFlags,
      releaseType: releaseType,
      disableReleaseSwitching: disableReleaseSwitching,
      rejections: rejections,
    );
  }

  /// This file as a copy with the given album map, release or release switch.
  /// Every other field is kept.
  ManualImportItem copyWith({
    Map<String, dynamic>? album,
    int? albumReleaseId,
    bool? disableReleaseSwitching,
  }) {
    return ManualImportItem(
      id: id,
      path: path,
      relativePath: relativePath,
      folderName: folderName,
      name: name,
      size: size,
      movie: movie,
      movieFileId: movieFileId,
      series: series,
      seasonNumber: seasonNumber,
      episodes: episodes,
      episodeFileId: episodeFileId,
      artist: artist,
      album: album ?? this.album,
      albumReleaseId: albumReleaseId ?? this.albumReleaseId,
      tracks: tracks,
      author: author,
      book: book,
      foreignEditionId: foreignEditionId,
      replaceExistingFiles: replaceExistingFiles,
      trackFileId: trackFileId,
      quality: quality,
      languages: languages,
      releaseGroup: releaseGroup,
      downloadId: downloadId,
      indexerFlags: indexerFlags,
      releaseType: releaseType,
      disableReleaseSwitching:
          disableReleaseSwitching ?? this.disableReleaseSwitching,
      rejections: rejections,
    );
  }

  /// This file, compared with [albumReleaseId] from now on: the release, and the
  /// switch that keeps Lidarr to it when the file is imported.
  ManualImportItem withAlbumRelease(int albumReleaseId) =>
      copyWith(albumReleaseId: albumReleaseId, disableReleaseSwitching: true);

  /// The body of one entry of `POST /api/v1/manualimport`, the call Lidarr's
  /// own Review makes when a file's release changes (facts 2.1). Every field is
  /// the item's as the scan returned it. `trackIds` goes empty, so Lidarr
  /// matches the tracks of the release named.
  Map<String, dynamic> toRecheckJson(int albumReleaseId) {
    final body = <String, dynamic>{
      'id': id,
      'path': path,
      'artistId': intOrNull(artist?['id']),
      'albumId': intOrNull(album?['id']),
      'albumReleaseId': albumReleaseId,
      'trackIds': const <int>[],
      'quality': quality,
      'releaseGroup': releaseGroup,
      'indexerFlags': indexerFlags,
      'downloadId': downloadId,
      'additionalFile': false,
      'replaceExistingFiles': false,
      'disableReleaseSwitching': true,
    };
    body.removeWhere((_, value) => value == null);
    return body;
  }

  Map<String, dynamic> toCommandFileJson(
    ServiceKey service, {
    bool replaceExistingFiles = false,
  }) {
    final base = <String, dynamic>{
      'path': path,
      'quality': quality,
      'releaseGroup': releaseGroup,
      'indexerFlags': indexerFlags,
      'downloadId': downloadId,
    };

    switch (service) {
      case ServiceKey.radarr:
        return _withoutNulls({
          ...base,
          'folderName': folderName,
          'movieId': intOrNull(movie?['id']),
          'languages': languages,
        });
      case ServiceKey.sonarr:
        return _withoutNulls({
          ...base,
          'folderName': folderName,
          'seriesId': intOrNull(series?['id']),
          'episodeIds': episodes
              .map((item) => intOrNull(item['id']))
              .whereType<int>()
              .toList(),
          'episodeFileId': episodeFileId,
          'languages': languages,
          'releaseType': releaseType,
        });
      case ServiceKey.lidarr:
        return _withoutNulls({
          ...base,
          'languages':
              null, // Lidarr ignores languages in the command file body.
          'artistId': intOrNull(artist?['id']),
          'albumId': intOrNull(album?['id']),
          'albumReleaseId': albumReleaseId,
          'trackIds': tracks
              .map((item) => intOrNull(item['id']))
              .whereType<int>()
              .toList(),
          'disableReleaseSwitching': disableReleaseSwitching,
        });
      case ServiceKey.readarr:
        // The captured command file, verbatim in shape: no release group, no
        // download id, no languages. The edition travels as the foreign id.
        return _withoutNulls({
          'path': path,
          'authorId': intOrNull(author?['id']),
          'bookId': intOrNull(book?['id']),
          'foreignEditionId':
              foreignEditionId ?? stringOrNull(book?['foreignEditionId']),
          'quality': quality,
          'indexerFlags': indexerFlags,
          'disableReleaseSwitching': disableReleaseSwitching,
          'replaceExistingFiles':
              this.replaceExistingFiles || replaceExistingFiles,
        });
      case _:
        throw ArgumentError('${service.title} does not support manual import');
    }
  }
}

class ManualImportLookupResult {
  final int id;
  final String title;
  final String? subtitle;
  final Map<String, dynamic> raw;

  const ManualImportLookupResult({
    required this.id,
    required this.title,
    this.subtitle,
    required this.raw,
  });

  factory ManualImportLookupResult.fromJson(
    ServiceKey service,
    Map<String, dynamic> json,
  ) {
    final title = switch (service) {
      ServiceKey.radarr || ServiceKey.sonarr => stringOrNull(json['title']),
      ServiceKey.lidarr =>
        stringOrNull(json['artistName']) ?? stringOrNull(json['title']),
      ServiceKey.readarr =>
        stringOrNull(json['authorName']) ?? stringOrNull(json['title']),
      _ => stringOrNull(json['title']),
    };
    final subtitle = switch (service) {
      ServiceKey.radarr || ServiceKey.sonarr => stringOrNull(json['year']),
      ServiceKey.lidarr =>
        stringOrNull(json['disambiguation']) ??
            stringOrNull(json['artistType']),
      _ => null,
    };

    return ManualImportLookupResult(
      id: intOrNull(json['id']) ?? 0,
      title: title ?? 'Unknown',
      subtitle: subtitle,
      raw: json,
    );
  }
}

class ManualImportEpisode {
  final int id;
  final int episodeNumber;
  final int seasonNumber;
  final String title;
  final Map<String, dynamic> raw;

  const ManualImportEpisode({
    required this.id,
    required this.episodeNumber,
    required this.seasonNumber,
    required this.title,
    required this.raw,
  });

  factory ManualImportEpisode.fromJson(Map<String, dynamic> json) {
    return ManualImportEpisode(
      id: intOrNull(json['id']) ?? 0,
      episodeNumber: intOrNull(json['episodeNumber']) ?? 0,
      seasonNumber: intOrNull(json['seasonNumber']) ?? 0,
      title: stringOrNull(json['title']) ?? 'Episode',
      raw: json,
    );
  }

  String get label => formatEpisodeCode(seasonNumber, episodeNumber);
}

class ManualImportAlbum {
  final int id;
  final String title;
  final int? year;
  final Map<String, dynamic> raw;

  const ManualImportAlbum({
    required this.id,
    required this.title,
    this.year,
    required this.raw,
  });

  factory ManualImportAlbum.fromJson(Map<String, dynamic> json) {
    return ManualImportAlbum(
      id: intOrNull(json['id']) ?? 0,
      title: stringOrNull(json['title']) ?? 'Album',
      year:
          intOrNull(json['year']) ??
          intOrNull(mapOrNull(json['releaseDate'])?['year']),
      raw: json,
    );
  }
}

class ManualImportTrack {
  final int id;
  final String title;
  final int? trackNumber;
  final Map<String, dynamic> raw;

  const ManualImportTrack({
    required this.id,
    required this.title,
    this.trackNumber,
    required this.raw,
  });

  factory ManualImportTrack.fromJson(Map<String, dynamic> json) {
    return ManualImportTrack(
      id: intOrNull(json['id']) ?? 0,
      title: stringOrNull(json['title']) ?? 'Track',
      trackNumber:
          intOrNull(json['trackNumber']) ??
          intOrNull(json['absoluteTrackNumber']),
      raw: json,
    );
  }

  String get label => trackNumber == null ? title : '$trackNumber. $title';
}

/// One book of an author, as `GET /api/v1/book?authorId=` lists it: its
/// `foreignEditionId` is the edition the ManualImport command sends.
class ManualImportBook {
  final int id;
  final String title;
  final int? year;
  final String? foreignEditionId;
  final Map<String, dynamic> raw;

  const ManualImportBook({
    required this.id,
    required this.title,
    this.year,
    this.foreignEditionId,
    required this.raw,
  });

  factory ManualImportBook.fromJson(Map<String, dynamic> json) {
    return ManualImportBook(
      id: intOrNull(json['id']) ?? 0,
      title: stringOrNull(json['title']) ?? 'Book',
      year:
          intOrNull(json['year']) ??
          DateTime.tryParse(stringOrNull(json['releaseDate']) ?? '')?.year,
      foreignEditionId: stringOrNull(json['foreignEditionId']),
      raw: json,
    );
  }
}

class ManualImportFixAssignment {
  final ManualImportLookupResult match;
  final ManualImportEpisode? episode;
  final ManualImportAlbum? album;
  final ManualImportTrack? track;
  final ManualImportBook? book;
  final List<ManualImportEpisode> episodes;
  final List<ManualImportTrack> tracks;

  const ManualImportFixAssignment({
    required this.match,
    this.episode,
    this.album,
    this.track,
    this.book,
    this.episodes = const [],
    this.tracks = const [],
  });
}

class ManualImportQualityOption {
  final int id;
  final String name;
  final Map<String, dynamic> raw;

  const ManualImportQualityOption({
    required this.id,
    required this.name,
    required this.raw,
  });

  factory ManualImportQualityOption.fromJson(Map<String, dynamic> json) {
    final quality = mapOrNull(json['quality']);
    return ManualImportQualityOption(
      id: intOrNull(quality?['id']) ?? intOrNull(json['id']) ?? 0,
      name:
          stringOrNull(quality?['name']) ??
          stringOrNull(json['title']) ??
          stringOrNull(json['name']) ??
          'Unknown',
      raw: json,
    );
  }

  Map<String, dynamic> toQualityModel({Map<String, dynamic>? currentQuality}) {
    final quality = mapOrNull(raw['quality']);
    final source = quality == null ? raw : {...raw, 'quality': quality};
    return _withoutNulls({
      'quality': {
        'id': intOrNull(mapOrNull(source['quality'])?['id']) ?? id,
        'name': stringOrNull(mapOrNull(source['quality'])?['name']) ?? name,
      },
      'revision':
          mapOrNull(currentQuality?['revision']) ??
          mapOrNull(source['revision']) ??
          const {'version': 1, 'real': 0, 'isRepack': false},
    });
  }
}

class ManualImportLanguageOption {
  final int id;
  final String name;
  final Map<String, dynamic> raw;

  const ManualImportLanguageOption({
    required this.id,
    required this.name,
    required this.raw,
  });

  factory ManualImportLanguageOption.fromJson(Map<String, dynamic> json) {
    return ManualImportLanguageOption(
      id: intOrNull(json['id']) ?? 0,
      name: stringOrNull(json['name']) ?? 'Unknown',
      raw: json,
    );
  }

  Map<String, dynamic> toLanguageResource() {
    return _withoutNulls({'id': id, 'name': name, ...raw});
  }
}

enum ManualImportMode {
  auto,
  move,
  copy;

  String get apiValue => name;

  String get label => switch (this) {
    ManualImportMode.auto => 'Auto',
    ManualImportMode.move => 'Move',
    ManualImportMode.copy => 'Copy',
  };

  String get subtitle => switch (this) {
    ManualImportMode.auto =>
      'Move, or copy while the download client still needs the files',
    ManualImportMode.move => 'Move the files into the library',
    ManualImportMode.copy =>
      'Leave the files here and copy them into the library',
  };
}

class ManualImportCommandStatus {
  final int id;
  final String name;
  final String status;
  final String? message;
  final String? queued;
  final String? started;
  final String? ended;
  final String? duration;
  final String? exception;

  const ManualImportCommandStatus({
    required this.id,
    required this.name,
    required this.status,
    this.message,
    this.queued,
    this.started,
    this.ended,
    this.duration,
    this.exception,
  });

  factory ManualImportCommandStatus.fromJson(Map<String, dynamic> json) {
    return ManualImportCommandStatus(
      id: intOrNull(json['id']) ?? 0,
      name:
          stringOrNull(json['name']) ??
          stringOrNull(json['commandName']) ??
          'ManualImport',
      status: stringOrNull(json['status'])?.toLowerCase() ?? 'queued',
      message: stringOrNull(json['message']),
      queued: stringOrNull(json['queued']),
      started: stringOrNull(json['started']),
      ended: stringOrNull(json['ended']),
      duration: stringOrNull(json['duration']),
      exception: stringOrNull(json['exception']),
    );
  }

  bool get isActive => status == 'queued' || status == 'started';

  bool get isCompleted => status == 'completed';

  bool get isFailure =>
      status == 'failed' ||
      status == 'aborted' ||
      status == 'cancelled' ||
      status == 'orphaned';
}

String manualImportPathName(String path) {
  final normalized = path.replaceAll('\\', '/');
  final parts = normalized.split('/').where((part) => part.isNotEmpty).toList();
  if (parts.isEmpty) return normalized.isEmpty ? 'Root' : normalized;
  return parts.last;
}

List<dynamic> _dynamicList(dynamic value) {
  return value is List ? value : const [];
}

Map<String, dynamic> _withoutNulls(Map<String, dynamic> value) {
  return Map.fromEntries(
    value.entries.where((entry) {
      final entryValue = entry.value;
      return entryValue != null &&
          (entryValue is! List || entryValue.isNotEmpty);
    }),
  );
}

List<ManualImportRejection> _removeIdentityRejections(
  List<ManualImportRejection> rejections,
) {
  return rejections
      .where((rejection) {
        return !_isIdentityRejection(rejection);
      })
      .toList(growable: false);
}

/// The word on its own, not a substring: `resampled` and `oversampling` are
/// audio facts a Lidarr rejection can legitimately state, and neither of them
/// makes the file a sample.
final _sampleReason = RegExp(r'\bsamples?\b', caseSensitive: false);

final _alreadyImportedReason = RegExp(
  r'\bfile already imported\b',
  caseSensitive: false,
);

bool _isIdentityRejection(ManualImportRejection rejection) {
  if (!rejection.isPermanent) return false;
  final reason = rejection.reason.toLowerCase();
  return reason.contains('no matching') ||
      reason.contains('could not find a match') ||
      reason.contains('series is unknown') ||
      reason.contains('movie is unknown') ||
      reason.contains('artist is unknown') ||
      reason.contains('author is unknown') ||
      reason.contains('book is unknown') ||
      reason.contains('album is unknown') ||
      reason.contains('episode is unknown') ||
      reason.contains('track is unknown') ||
      reason.contains('unable to determine series') ||
      reason.contains('unable to determine movie') ||
      reason.contains('unable to determine artist') ||
      reason.contains('unable to determine author') ||
      reason.contains('unable to determine book') ||
      reason.contains('find similar') ||
      reason.contains('unable to determine album') ||
      reason.contains('unable to determine episode') ||
      reason.contains('unable to determine track') ||
      // Sonarr 4 and Radarr 5, live: a release whose name names no title.
      reason.startsWith('unknown series') ||
      reason.startsWith('unknown movie') ||
      reason.startsWith('unknown artist') ||
      reason.startsWith('unknown author') ||
      reason.startsWith('unknown book') ||
      _isSeasonPackGuess(rejection);
}

/// Sonarr 4, live: the file of a season pack whose name names no episode,
/// which it maps to every episode of the season.
bool _isSeasonPackGuess(ManualImportRejection rejection) =>
    rejection.reason.toLowerCase().contains('contains all episodes in seasons');

String? _extractQualityName(Map<String, dynamic>? quality) {
  final directQuality = mapOrNull(quality?['quality']);
  final nestedQuality = mapOrNull(directQuality?['quality']);
  return stringOrNull(nestedQuality?['name']) ??
      stringOrNull(directQuality?['name']) ??
      stringOrNull(quality?['title']) ??
      stringOrNull(quality?['name']);
}

/// The id of the release Lidarr monitors for [album], or its only release.
///
/// Null when the album lists several releases and monitors none: the import
/// would then name a release the tracks may not belong to, and Lidarr's own
/// choice is the honest one.
int? _monitoredReleaseIdOf(Map<String, dynamic> album) {
  final releases = album['releases'];
  if (releases is! List) return null;
  final maps = releases.whereType<Map>().toList(growable: false);
  for (final release in maps) {
    if (release['monitored'] == true) return intOrNull(release['id']);
  }
  return maps.length == 1 ? intOrNull(maps.single['id']) : null;
}
