import 'package:dio/dio.dart'
    show CancelToken, DioException, DioExceptionType, ListFormat, ListParam;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

final manualImportServiceProvider =
    Provider.family<ManualImportService, ServiceKey>((ref, service) {
      if (!service.supportsManualImport) {
        throw Exception('${service.title} does not support manual import');
      }

      // The seventh place settings became a client, and the only one that was
      // building an `ApiClient` by hand. Three consequences, all fixed by
      // going through the choke point: it read `urlFor`/`apiKeyFor`, so an
      // import always went to the FIRST connection whatever the lens said; it
      // watched the whole `SettingsModel`, so every save rebuilt it; and it
      // never registered `onDispose(close)`, so each of those rebuilds leaked a
      // `Dio`.
      return ManualImportService(
        client: watchApiClient(ref, service),
        service: service,
      );
    });

/// Manual import bound to one named connection, whatever the lens is pointing
/// at.
///
/// The whole wizard belongs to a *connection*, not to a screen: it browses one
/// server's filesystem, matches against one server's library and moves files
/// into it, and the lens can move while a scan is in flight. Modelled on
/// [radarrServiceForProvider], including the two parts of it that are
/// load-bearing.
///
/// An empty id resolves to [manualImportServiceProvider] rather than to a second
/// client for the same server: that is one live `Dio` instead of two, and it is
/// also what keeps a test's override of the plain provider from being silently
/// bypassed by the path that names a connection.
///
/// `read` of the lens, deliberately. Watching it would rebuild every entry of
/// this family whenever the lens moved, entries for connections that did not
/// change, and `watchApiClient` closes the outgoing client on dispose, so a
/// scan of the seedbox would have its `Dio` shut under it because the user
/// tapped a badge on another screen.
final manualImportServiceForProvider =
    Provider.family<ManualImportService, (ServiceKey, String)>((ref, key) {
      final (service, instanceId) = key;
      if (instanceId.isEmpty) {
        return ref.watch(manualImportServiceProvider(service));
      }

      final lens = ref.read(activeInstanceProvider(service))?.id ?? '';
      if (instanceId == lens) {
        return ref.watch(manualImportServiceProvider(service));
      }

      if (!service.supportsManualImport) {
        throw Exception('${service.title} does not support manual import');
      }
      return ManualImportService(
        client: watchApiClient(ref, service, instanceId: instanceId),
        service: service,
      );
    });

class ManualImportService {
  final ApiClient client;
  final ServiceKey service;

  const ManualImportService({required this.client, required this.service});

  String get _prefix => '/api/${service.apiVersion}';

  Future<List<ManualImportRootFolder>> getRootFolders() async {
    final response = await client.get('$_prefix/rootfolder');
    return jsonObjects(
      response.data,
      ManualImportRootFolder.fromJson,
    ).where((folder) => folder.path.isNotEmpty).toList(growable: false);
  }

  Future<ManualImportFileSystemResult> getFileSystem(String path) async {
    final response = await client.get(
      '$_prefix/filesystem',
      queryParameters: {
        'path': path,
        // Files too, so a folder with no subfolders can say how many it holds.
        // The folder list still shows directories only.
        'includeFiles': true,
        'allowFoldersWithoutTrailingSlashes': true,
      },
      // Listing a directory on a spun-down or network-mounted volume can stall
      // well past the client default.
      receiveTimeout: kSlowScanReceiveTimeout,
    );
    return ManualImportFileSystemResult.fromJson(stringKeyMap(response.data));
  }

  /// The folders this service's downloads land in, read from its queue: the
  /// parent of each queued output path. Never throws. A queue that cannot be
  /// read means no shortcut, never a failed Locate.
  Future<List<String>> getDownloadFolders() async {
    try {
      final response = await client.get(
        '$_prefix/queue',
        queryParameters: {'pageSize': 100},
      );
      final body = response.data is Map
          ? stringKeyMap(response.data)
          : const <String, dynamic>{};
      final outputPaths = [
        for (final record in jsonObjects(body['records'], (each) => each))
          ?stringOrNull(record['outputPath']),
      ];
      return manualImportDownloadFolders(outputPaths);
    } catch (_) {
      return const [];
    }
  }

  /// Scans [folder] for importable files.
  ///
  /// [filterExistingFiles] is the service's own switch for hiding files it has
  /// already taken into the library. Left on, a file that was imported earlier
  /// simply never comes back, which is usually what you want, and is also why
  /// "is this one already imported?" had no visible answer. Turn it off to have
  /// the service report them, flagged with the library file they belong to.
  ///
  /// [cancelToken] stops the scan for real: a cancelled request throws a
  /// `DioExceptionType.cancel`, and the Lidarr track-file lookup that follows
  /// is cancelled with it.
  Future<List<ManualImportItem>> getManualImportItems({
    required String folder,
    bool filterExistingFiles = true,
    CancelToken? cancelToken,
  }) async {
    final response = await client.get(
      '$_prefix/manualimport',
      queryParameters: {
        'folder': folder,
        'filterExistingFiles': filterExistingFiles,
        if (service == ServiceKey.lidarr) 'replaceExistingFiles': false,
      },
      cancelToken: cancelToken,
      // The server walks the folder, parses each release name and probes every
      // file with MediaInfo before it answers: minutes, not seconds.
      receiveTimeout: kSlowScanReceiveTimeout,
    );
    final items = jsonObjects(response.data, ManualImportItem.fromJson);
    if (service != ServiceKey.lidarr) return items;
    return _markLibraryTrackFiles(items, cancelToken: cancelToken);
  }

  /// Track files read per `GET trackfile` request.
  static const _trackFileIdChunk = 100;

  /// Lidarr names no library file on a scanned item, only the `trackFileId` of
  /// each of its tracks. This reads the paths of those files and marks every
  /// item that its own track already points at, by path. A file whose tracks
  /// point at a different file (a better rip beside the library copy) is a real
  /// import, an upgrade, and stays as it is.
  ///
  /// If the lookup fails, the scan still answers, and [_markInsideArtistFolder]
  /// decides from the paths the scan already carries. Offering a library file as
  /// new is the one outcome this must not produce.
  Future<List<ManualImportItem>> _markLibraryTrackFiles(
    List<ManualImportItem> items, {
    CancelToken? cancelToken,
  }) async {
    final ids = <int>{
      for (final item in items)
        for (final track in item.tracks)
          if (_trackFileIdOf(track) > 0) _trackFileIdOf(track),
    };
    if (ids.isEmpty) return items;

    final Map<int, String> pathById;
    try {
      pathById = await _trackFilePaths(
        ids.toList(growable: false),
        cancelToken: cancelToken,
      );
    } catch (error) {
      if (error is DioException && error.type == DioExceptionType.cancel) {
        rethrow;
      }
      return _markInsideArtistFolder(items);
    }

    return [
      for (final item in items)
        if (_libraryFileOf(item, pathById) case final id?)
          item.withLibraryTrackFile(id)
        else
          item,
    ];
  }

  Future<Map<int, String>> _trackFilePaths(
    List<int> ids, {
    CancelToken? cancelToken,
  }) async {
    final pages = await Future.wait([
      for (var i = 0; i < ids.length; i += _trackFileIdChunk)
        client.get(
          '$_prefix/trackfile',
          cancelToken: cancelToken,
          queryParameters: {
            'trackFileIds': ListParam<int>(
              ids.sublist(
                i,
                i + _trackFileIdChunk < ids.length
                    ? i + _trackFileIdChunk
                    : ids.length,
              ),
              ListFormat.multi,
            ),
          },
        ),
    ]);
    final paths = <int, String>{};
    for (final page in pages) {
      for (final file in jsonObjects(page.data, (each) => each)) {
        final id = intOrNull(file['id']) ?? 0;
        final path = stringOrNull(file['path']);
        if (id > 0 && path != null) paths[id] = path;
      }
    }
    return paths;
  }

  /// Fallback when the trackfile lookup fails: an item inside its artist's
  /// folder whose every matched track already has a file is the library
  /// itself. Compared with a trailing slash, so `/Music/Linkin Park 2` is not
  /// taken for a file of `/Music/Linkin Park`.
  List<ManualImportItem> _markInsideArtistFolder(List<ManualImportItem> items) {
    return [
      for (final item in items)
        if (_artistFolderFileOf(item) case final id?)
          item.withLibraryTrackFile(id)
        else
          item,
    ];
  }

  static int _trackFileIdOf(Map<String, dynamic> track) =>
      intOrNull(track['trackFileId']) ?? 0;

  /// The track file one of [item]'s own tracks points at, when its path is that
  /// file's path.
  static int? _libraryFileOf(ManualImportItem item, Map<int, String> pathById) {
    for (final track in item.tracks) {
      final id = _trackFileIdOf(track);
      if (id <= 0) continue;
      if (pathById[id] == item.path) return id;
    }
    return null;
  }

  static int? _artistFolderFileOf(ManualImportItem item) {
    final folder = stringOrNull(item.artist?['path']);
    if (folder == null || folder.isEmpty || item.tracks.isEmpty) return null;
    final root = folder.endsWith('/') ? folder : '$folder/';
    if (!item.path.startsWith(root)) return null;
    final first = _trackFileIdOf(item.tracks.first);
    if (first <= 0) return null;
    final complete = item.tracks.every((track) => _trackFileIdOf(track) > 0);
    return complete ? first : null;
  }

  /// The files of one download the arr finished, as it would import them:
  /// read by the client's id for the download alone, under the title the arr
  /// tracks it by. Never a scan of a folder, which would sweep in whatever
  /// else the client left beside it. Never with the title's id either: with
  /// it Sonarr walks the series' folder to leave out the files already
  /// there, and a series with nothing on disk yet, the usual first download
  /// of a new one, answers 500.
  Future<List<ManualImportItem>> getDownloadImportItems({
    required String downloadId,
    CancelToken? cancelToken,
  }) async {
    final response = await client.get(
      '$_prefix/manualimport',
      queryParameters: {
        'downloadId': downloadId,
        'filterExistingFiles': true,
        if (service == ServiceKey.lidarr) 'replaceExistingFiles': false,
      },
      cancelToken: cancelToken,
      receiveTimeout: kSlowScanReceiveTimeout,
    );
    return jsonObjects(response.data, ManualImportItem.fromJson);
  }

  /// The quality of each of a series' episode files, by the file's id: what
  /// an import into that series replaces (`HDTV-720p`).
  Future<Map<int, String>> getEpisodeFileQualities(int seriesId) async {
    final response = await client.get(
      '$_prefix/episodefile',
      queryParameters: {'seriesId': seriesId},
    );
    final qualities = <int, String>{};
    for (final file in jsonObjects(response.data, (each) => each)) {
      final id = intOrNull(file['id']) ?? 0;
      final name = stringOrNull(
        mapOrNull(mapOrNull(file['quality'])?['quality'])?['name'],
      );
      if (id > 0 && name != null) qualities[id] = name;
    }
    return qualities;
  }

  Future<List<ManualImportLookupResult>> lookup(String term) async {
    final normalized = term.trim();
    if (normalized.isEmpty) return const [];

    final response = await client.get(
      '$_prefix/${_lookupEndpoint()}',
      queryParameters: {'term': normalized},
    );
    return jsonObjects(
      response.data,
      (item) => ManualImportLookupResult.fromJson(service, item),
    ).where((item) => item.id > 0).toList(growable: false);
  }

  Future<List<ManualImportLookupResult>> getLibraryMatches() async {
    final response = await client.get(
      '$_prefix/${_libraryEndpoint()}',
      // The whole library in one payload; large collections are slow to serialise.
      receiveTimeout: kSlowScanReceiveTimeout,
    );
    return jsonObjects(
      response.data,
      (item) => ManualImportLookupResult.fromJson(service, item),
    ).where((item) => item.id > 0).toList(growable: false);
  }

  Future<List<ManualImportEpisode>> getEpisodes({
    required int seriesId,
    int? seasonNumber,
  }) async {
    final response = await client.get(
      '$_prefix/episode',
      queryParameters: {'seriesId': seriesId, 'seasonNumber': ?seasonNumber},
    );
    return jsonObjects(
      response.data,
      ManualImportEpisode.fromJson,
    ).where((item) => item.id > 0).toList(growable: false);
  }

  Future<List<ManualImportAlbum>> getAlbums(int artistId) async {
    final response = await client.get(
      '$_prefix/album',
      queryParameters: {'artistId': artistId},
    );
    return jsonObjects(
      response.data,
      ManualImportAlbum.fromJson,
    ).where((item) => item.id > 0).toList(growable: false);
  }

  Future<List<ManualImportTrack>> getTracks({required int albumId}) async {
    final response = await client.get(
      '$_prefix/track',
      queryParameters: {'albumId': albumId},
    );
    return jsonObjects(
      response.data,
      ManualImportTrack.fromJson,
    ).where((item) => item.id > 0).toList(growable: false);
  }

  Future<List<ManualImportQualityOption>> getQualityOptions() async {
    final response = await client.get('$_prefix/qualitydefinition');
    return jsonObjects(
      response.data,
      ManualImportQualityOption.fromJson,
    ).where((item) => item.id > 0).toList(growable: false);
  }

  Future<List<ManualImportLanguageOption>> getLanguageOptions() async {
    final response = await client.get('$_prefix/language');
    return jsonObjects(
      response.data,
      ManualImportLanguageOption.fromJson,
    ).where((item) => item.id > 0).toList(growable: false);
  }

  /// Hands [files] to the service as one `ManualImport` command.
  ///
  /// [replaceExistingFiles] is Lidarr's own switch for "this batch may overwrite
  /// tracks I already have", and it is the flag a deliberate re-import needs:
  /// without it Lidarr keeps what it holds and the command quietly does nothing.
  /// Radarr and Sonarr decide per file instead: Sonarr from the `episodeFileId`
  /// carried in the file body, Radarr from its own import decision, so the flag
  /// stays out of their payloads.
  Future<ManualImportCommandStatus> startManualImport(
    List<ManualImportItem> files, {
    required ManualImportMode importMode,
    bool replaceExistingFiles = false,
  }) async {
    final response = await client.post(
      '$_prefix/command',
      data: {
        'name': 'ManualImport',
        'importMode': importMode.apiValue,
        if (service == ServiceKey.lidarr)
          'replaceExistingFiles': replaceExistingFiles,
        'files': files
            .map((item) => item.toCommandFileJson(service))
            .toList(growable: false),
      },
    );
    return ManualImportCommandStatus.fromJson(stringKeyMap(response.data));
  }

  Future<ManualImportCommandStatus> getCommand(int commandId) async {
    final response = await client.get('$_prefix/command/$commandId');
    return ManualImportCommandStatus.fromJson(stringKeyMap(response.data));
  }

  String _lookupEndpoint() {
    return switch (service) {
      ServiceKey.radarr => 'movie/lookup',
      ServiceKey.sonarr => 'series/lookup',
      ServiceKey.lidarr => 'artist/lookup',
      _ => throw ArgumentError('${service.title} does not support lookup'),
    };
  }

  String _libraryEndpoint() {
    return switch (service) {
      ServiceKey.radarr => 'movie',
      ServiceKey.sonarr => 'series',
      ServiceKey.lidarr => 'artist',
      _ => throw ArgumentError('${service.title} does not support lookup'),
    };
  }
}
