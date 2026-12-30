import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/episode_code.dart';
import 'package:cupola/features/import/data/manual_import_service.dart';
import 'package:cupola/features/import/domain/blocked_import.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_errors.dart';
import 'package:cupola/features/import/domain/manual_import_edition.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/services/domain/in_flight.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Preferences key for the folder a **connection** last scanned.
///
/// The rescue scene almost always returns to the same completed-downloads
/// folder, so Locate offers it back as a one-tap shortcut.
///
/// Keyed on the connection, not only on the service: two Radarrs are two
/// servers with two filesystems, and the shortcut keyed on `radarr` alone
/// offered the 4K box's completed-downloads path to a wizard bound to the HD
/// box: a path that may not exist there, and if it does is the wrong one.
/// An empty id keeps the historical key, so the single-connection setup that
/// wrote it keeps its shortcut.
String manualImportLastFolderKey(ServiceKey service, [String instanceId = '']) {
  final base = 'manual_import.last_folder.${service.name}';
  return instanceId.isEmpty ? base : '$base.$instanceId';
}

/// The folder a connection last scanned, and when, or null when there is none.
class ManualImportLastFolder {
  final String path;

  /// Null when the shortcut predates this field being written; the card then
  /// prints the path without a time rather than inventing one.
  final DateTime? scannedAt;

  const ManualImportLastFolder({required this.path, this.scannedAt});
}

/// The folder this connection last scanned, or null when there is none yet.
final manualImportLastFolderProvider =
    Provider.family<ManualImportLastFolder?, (ServiceKey, String)>((ref, key) {
      final (service, instanceId) = key;
      // Startup overrides the prefs provider; tests that don't override it get
      // the unimplemented throw, which for a convenience shortcut should mean
      // "no shortcut", not a crash.
      try {
        final prefs = ref.watch(sharedPreferencesProvider);
        final path = prefs.getString(
          manualImportLastFolderKey(service, instanceId),
        );
        if (path == null || path.isEmpty) return null;
        final stamp = prefs.getString(
          manualImportLastScanKey(service, instanceId),
        );
        return ManualImportLastFolder(
          path: path,
          scannedAt: stamp == null ? null : DateTime.tryParse(stamp),
        );
      } catch (_) {
        return null;
      }
    });

/// Preferences key for when that folder was last scanned.
String manualImportLastScanKey(ServiceKey service, [String instanceId = '']) {
  final base = 'manual_import.last_scan_at.${service.name}';
  return instanceId.isEmpty ? base : '$base.$instanceId';
}

const Object _noValue = Object();

final manualImportFlowProvider =
    NotifierProvider<ManualImportFlowNotifier, ManualImportFlowState>(
      ManualImportFlowNotifier.new,
    );

/// One scan's `items` split for the service and the blocked paths it was split
/// under. See `ManualImportFlowState._split`.
final class _ScanSplit {
  _ScanSplit(this.service, this.blocked, List<ManualImportItem> items)
    : inFlight = blocked.isEmpty
          ? const []
          : items
                .where((item) => blocked.contains(item.path))
                .toList(growable: false),
      ready = _readyOf(service, blocked, items),
      attention = _attentionOf(service, blocked, items),
      other = _otherOf(service, blocked, items),
      imported = items
          .where(
            (item) => item.isAlreadyImported && !blocked.contains(item.path),
          )
          .toList(growable: false);

  final ServiceKey? service;
  final Set<String> blocked;
  final List<ManualImportItem> inFlight;
  final List<ManualImportItem> ready;
  final List<ManualImportItem> attention;
  final List<ManualImportItem> other;
  final List<ManualImportItem> imported;

  static List<ManualImportItem> _readyOf(
    ServiceKey? service,
    Set<String> blocked,
    List<ManualImportItem> items,
  ) {
    if (service == null) return const [];
    return items
        .where(
          (item) =>
              item.isReadyForImportFor(service) && !blocked.contains(item.path),
        )
        .toList(growable: false);
  }

  static List<ManualImportItem> _attentionOf(
    ServiceKey? service,
    Set<String> blocked,
    List<ManualImportItem> items,
  ) {
    if (service == null) return const [];
    return items
        .where(
          (item) =>
              item.isSelectable &&
              !item.isReadyForImportFor(service) &&
              !blocked.contains(item.path) &&
              manualImportIsSupportedFile(service, item),
        )
        .toList(growable: false);
  }

  static List<ManualImportItem> _otherOf(
    ServiceKey? service,
    Set<String> blocked,
    List<ManualImportItem> items,
  ) {
    if (service == null) return const [];
    return items
        .where(
          (item) =>
              item.isSelectable &&
              !item.isReadyForImportFor(service) &&
              !blocked.contains(item.path) &&
              !manualImportIsSupportedFile(service, item),
        )
        .toList(growable: false);
  }
}

final _splitByItems = Expando<_ScanSplit>('manualImportScanSplit');

class ManualImportFlowState {
  final ServiceKey? service;

  /// The connection this flow is bound to, from the route's `?i=`.
  ///
  /// Empty means "whatever the lens was on when the flow started", which is
  /// what every link that predates the parameter carries. It is read once, at
  /// [ManualImportFlowNotifier.start], and never re-resolved: the wizard browses
  /// one server's filesystem and moves files into one server's library, so a
  /// lens that moves mid-scan must not take the files with it.
  final String instanceId;

  final int? targetId;

  /// The title named by [targetId], read from the library the flow already
  /// lists. Null until that read answers, and whenever it has no such title:
  /// the stations then keep their subtitles without the title.
  final String? targetTitle;
  final List<ManualImportRootFolder> rootFolders;

  /// The download folders of the service's queue, read after the root folders
  /// and never awaited by them: empty until the read answers, and stays empty
  /// when it fails.
  final List<String> downloadFolders;
  final ManualImportFileSystemResult? fileSystem;
  final String? currentPath;
  final String? selectedFolder;
  final List<ManualImportItem> items;
  final Set<String> selectedPaths;

  /// Unmatched files the user has ticked to assign **together**.
  ///
  /// Separate from [selectedPaths] because they answer different questions:
  /// that one is "import these", this one is "these share an identity". The
  /// distinction is what stopped bulk assignment from being a blunt
  /// instrument: one series applied to every unmatched file in the folder
  /// happily matched playlists and other shows' episodes to it.
  final Set<String> fixSelectionPaths;

  final List<ManualImportItem> submittedItems;

  /// Paths already handed to a `ManualImport` command in this session.
  ///
  /// The flow used to keep the selection intact after submitting, so leaving
  /// Track and pressing Import again re-posted the same files. While the first
  /// command was still running that queued a duplicate import; once it had
  /// finished, the files had been moved into the library and the service
  /// answered with a `FileNotFoundException` for a path it had itself consumed.
  /// Recording what was submitted is what makes the second press impossible.
  final Set<String> submittedPaths;

  final List<ManualImportQualityOption> qualityOptions;
  final List<ManualImportLanguageOption> languageOptions;
  final ManualImportCommandStatus? command;
  final bool isLoadingBrowse;
  final bool isLoadingItems;
  final bool isSubmitting;
  final ManualImportMode importMode;
  final String? error;

  /// The release each album was last re-checked against, by album key. The
  /// Review names the edition on that album's group from it.
  final Map<String, int> editionByAlbum;

  /// The album re-check in flight, or the last one that failed. Null when none
  /// is pending.
  final ManualImportEditionCheck? editionCheck;

  /// Set when this flow is the Review of a connection's blocked imports
  /// ([ManualImportFlowNotifier.startBlocked]) rather than a scan of a folder.
  final BlockedImportReview? blocked;

  /// When [command] was first seen finished, on this device's clock: the
  /// arr's own `ended` is its server's, and a self-hosted clock that runs
  /// ten minutes off would date the import before it happened.
  final DateTime? commandEndedAt;

  const ManualImportFlowState({
    this.service,
    this.instanceId = '',
    this.targetId,
    this.targetTitle,
    this.rootFolders = const [],
    this.downloadFolders = const [],
    this.fileSystem,
    this.currentPath,
    this.selectedFolder,
    this.items = const [],
    this.selectedPaths = const {},
    this.fixSelectionPaths = const {},
    this.submittedItems = const [],
    this.submittedPaths = const {},
    this.qualityOptions = const [],
    this.languageOptions = const [],
    this.command,
    this.isLoadingBrowse = false,
    this.isLoadingItems = false,
    this.isSubmitting = false,
    this.importMode = ManualImportMode.auto,
    this.error,
    this.editionByAlbum = const {},
    this.editionCheck,
    this.blocked,
    this.commandEndedAt,
  });

  List<ManualImportItem> get selectedItems => items
      .where((item) => selectedPaths.contains(item.path))
      .toList(growable: false);

  /// Paths that must not be submitted again.
  ///
  /// A batch is spent while its command is running and once it has completed:
  /// the files are being, or have been, moved into the library. A **failed**
  /// command releases them: the file may well still be on disk, and retrying
  /// after fixing the cause is exactly what the user should be able to do.
  Set<String> get blockedPaths {
    final command = this.command;
    if (command == null || command.isFailure) return const {};
    return submittedPaths;
  }

  /// Files handed to the current command, still shown so the list stays honest
  /// about where they went.
  List<ManualImportItem> get inFlightItems => _split.inFlight;

  /// The scan split by what the service does with each file, computed once per
  /// `items` list. A selection change copies the state but keeps that list, so
  /// ticking a file does not classify every item again.
  _ScanSplit get _split {
    final blocked = blockedPaths;
    final cached = _splitByItems[items];
    if (cached != null &&
        identical(cached.service, service) &&
        identical(cached.blocked, blocked)) {
      return cached;
    }
    final split = _ScanSplit(service, blocked, items);
    _splitByItems[items] = split;
    return split;
  }

  /// Fully matched files, the only ones the import checkbox can include.
  List<ManualImportItem> get readyItems => _split.ready;

  /// Files that need an identity before they can be imported.
  ///
  /// Only files the service could actually import: a Sonarr scan of a real
  /// downloads folder also returns playlists, artwork and music, and counting
  /// those as "needs attention" makes the number unactionable: 26 items to fix
  /// when only a handful are episodes. Those land in [otherItems] instead.
  List<ManualImportItem> get attentionItems => _split.attention;

  /// Files of a kind this service does not import: kept visible, and still
  /// fixable, but out of the way.
  List<ManualImportItem> get otherItems => _split.other;

  /// The unmatched files ticked for a shared assignment.
  List<ManualImportItem> get fixSelectionItems => items
      .where((item) => fixSelectionPaths.contains(item.path))
      .toList(growable: false);

  /// Files the service already holds.
  ///
  /// The scan asks for them deliberately (`filterExistingFiles: false`), because
  /// with the service's default filter on, an already-imported file is simply
  /// absent, and "did I already take this one?" then has no answer anywhere in
  /// the app. They are listed inline with everything else, and a user who wants
  /// one taken again can tick it; see [ManualImportItem.isReimportableFor].
  List<ManualImportItem> get importedItems => _split.imported;

  /// Bytes the current selection would move.
  int get selectedBytes => selectedItems.fold(
    0,
    (total, item) => total + (item.size > 0 ? item.size : 0),
  );

  /// Already-imported files the user has ticked to send over again.
  List<ManualImportItem> get selectedReimportItems => selectedItems
      .where((item) => item.isAlreadyImported)
      .toList(growable: false);

  /// What `Select all ready files` takes: the ready files without the
  /// samples, the same set the scan preselects. A sample is ready (matched
  /// as precisely as the rip beside it) and stays tickable by hand, but
  /// "all ready files" is the batch the user means, not its trailer.
  List<ManualImportItem> get selectAllItems =>
      readyItems.where((item) => !item.isSample).toList(growable: false);

  bool get allReadySelected =>
      selectAllItems.isNotEmpty &&
      selectAllItems.every((item) => selectedPaths.contains(item.path));

  bool get canImportSelected =>
      service != null &&
      selectedItems.isNotEmpty &&
      selectedItems.every(
        (item) =>
            item.isSubmittableFor(service!) &&
            !blockedPaths.contains(item.path),
      ) &&
      !isSubmitting;

  ManualImportFlowState copyWith({
    Object? service = _noValue,
    String? instanceId,
    Object? targetId = _noValue,
    Object? targetTitle = _noValue,
    List<ManualImportRootFolder>? rootFolders,
    List<String>? downloadFolders,
    Object? fileSystem = _noValue,
    Object? currentPath = _noValue,
    Object? selectedFolder = _noValue,
    List<ManualImportItem>? items,
    Set<String>? selectedPaths,
    Set<String>? fixSelectionPaths,
    List<ManualImportItem>? submittedItems,
    Set<String>? submittedPaths,
    List<ManualImportQualityOption>? qualityOptions,
    List<ManualImportLanguageOption>? languageOptions,
    Object? command = _noValue,
    bool? isLoadingBrowse,
    bool? isLoadingItems,
    bool? isSubmitting,
    ManualImportMode? importMode,
    Object? error = _noValue,
    Object? blocked = _noValue,
    Object? commandEndedAt = _noValue,
    Map<String, int>? editionByAlbum,
    Object? editionCheck = _noValue,
  }) {
    return ManualImportFlowState(
      service: identical(service, _noValue)
          ? this.service
          : service as ServiceKey?,
      instanceId: instanceId ?? this.instanceId,
      targetId: identical(targetId, _noValue)
          ? this.targetId
          : targetId as int?,
      targetTitle: identical(targetTitle, _noValue)
          ? this.targetTitle
          : targetTitle as String?,
      rootFolders: rootFolders ?? this.rootFolders,
      downloadFolders: downloadFolders ?? this.downloadFolders,
      fileSystem: identical(fileSystem, _noValue)
          ? this.fileSystem
          : fileSystem as ManualImportFileSystemResult?,
      currentPath: identical(currentPath, _noValue)
          ? this.currentPath
          : currentPath as String?,
      selectedFolder: identical(selectedFolder, _noValue)
          ? this.selectedFolder
          : selectedFolder as String?,
      items: items ?? this.items,
      selectedPaths: selectedPaths ?? this.selectedPaths,
      fixSelectionPaths: fixSelectionPaths ?? this.fixSelectionPaths,
      submittedItems: submittedItems ?? this.submittedItems,
      submittedPaths: submittedPaths ?? this.submittedPaths,
      qualityOptions: qualityOptions ?? this.qualityOptions,
      languageOptions: languageOptions ?? this.languageOptions,
      command: identical(command, _noValue)
          ? this.command
          : command as ManualImportCommandStatus?,
      isLoadingBrowse: isLoadingBrowse ?? this.isLoadingBrowse,
      isLoadingItems: isLoadingItems ?? this.isLoadingItems,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      importMode: importMode ?? this.importMode,
      error: identical(error, _noValue) ? this.error : error as String?,
      editionByAlbum: editionByAlbum ?? this.editionByAlbum,
      editionCheck: identical(editionCheck, _noValue)
          ? this.editionCheck
          : editionCheck as ManualImportEditionCheck?,
      blocked: identical(blocked, _noValue)
          ? this.blocked
          : blocked as BlockedImportReview?,
      commandEndedAt: identical(commandEndedAt, _noValue)
          ? this.commandEndedAt
          : commandEndedAt as DateTime?,
    );
  }
}

class ManualImportFlowNotifier extends Notifier<ManualImportFlowState> {
  @override
  ManualImportFlowState build() => const ManualImportFlowState();

  /// Which reads the flow is waiting on, one count for the folder listing and
  /// one for the scans. Every read that writes what the screens draw takes the
  /// next number when it starts and drops its answer if a later one has taken
  /// one since.
  ///
  /// The notifier is not `autoDispose`, and a scan of a big folder can take
  /// minutes: without this, an answer that arrived after the person had chosen
  /// another folder wrote the first folder's files under the second one, ticked
  /// them, and ended the second one's spinner. Choosing a folder ends the scan
  /// of the one before it; a scan does not end the listing of the folder it
  /// reads, so the two are counted apart.
  int _browses = 0;
  int _scans = 0;

  /// The token of the Review's read in flight: cancelled by
  /// [cancelBlockedRead], or by the next [startBlocked] that replaces it.
  CancelToken? _blockedCancel;

  /// The connection's whole library, read once per flow: see
  /// [getLibraryMatches].
  Future<List<ManualImportLookupResult>>? _libraryMatches;
  (ServiceKey, String)? _libraryMatchesOf;

  /// The batch whose send had no answer and whose read back failed too: it is
  /// looked for on the service before it is sent again, among the commands
  /// newer than `after`, the last one that was there before that send.
  ({ServiceKey service, String instanceId, Set<String> paths, int after})?
  _unread;

  /// The client for the connection this flow is bound to.
  ///
  /// Every call in this notifier goes through here rather than through the
  /// plain per-service provider, which reads the lens. With two Radarrs that
  /// meant a wizard opened on the HD box browsed the HD filesystem only until
  /// the lens moved, and then posted the import to the 4K one.
  ManualImportService _api(ServiceKey service) =>
      ref.read(manualImportServiceForProvider((service, state.instanceId)));

  /// The device's clock, as Activity reads it.
  DateTime _clock() => ref.read(stallClockProvider)();

  Future<void> start(
    ServiceKey service, {
    String? instanceId,
    int? targetId,
    bool force = false,
    String? initialPath,
  }) async {
    final connection = instanceId ?? '';
    if (!force &&
        initialPath == null &&
        state.service == service &&
        // A different connection is a different server: same service, same
        // target, and every path already on screen belongs to someone else.
        state.instanceId == connection &&
        state.targetId == targetId &&
        state.rootFolders.isNotEmpty) {
      return;
    }

    // An import still running on this connection stays known: its files are on
    // disk until they are moved, and a scan would offer them again.
    final running =
        state.service == service &&
        state.instanceId == connection &&
        (state.command?.isActive ?? false);
    state = ManualImportFlowState(
      service: service,
      instanceId: connection,
      targetId: targetId,
      isLoadingBrowse: true,
      command: running ? state.command : null,
      submittedItems: running ? state.submittedItems : const [],
      submittedPaths: running ? state.submittedPaths : const {},
    );
    _libraryMatches = null;
    final read = ++_browses;
    _scans++;
    _blockedCancel?.cancel();

    try {
      final api = _api(service);
      final rootFolders = await api.getRootFolders();
      if (read != _browses) return;
      // Not awaited: the shortcut to the downloads may arrive after Locate has
      // drawn, and it must never hold Locate up or fail it.
      unawaited(_loadDownloadFolders(service, api, connection));
      // A path that came with the link (a queue row's download) is the
      // folder to scan. Without one, Locate opens the server's top folder to
      // browse and chooses nothing: `/` holds the system's folders, and a
      // primary that read `Scan "/"` would probe every file on the server.
      final defaultPath = initialPath ?? '/';
      final chosen = initialPath != null;
      state = state.copyWith(
        rootFolders: rootFolders,
        isLoadingBrowse: false,
        currentPath: defaultPath,
        selectedFolder: chosen ? defaultPath : null,
        error: null,
      );
      await selectFolder(defaultPath, choose: chosen);
      // Last, once the folder is browsed: the title read is one more request
      // to the server, and it should not queue ahead of the browse.
      if (targetId != null && targetId > 0) unawaited(_resolveTargetTitle());
    } catch (error) {
      if (read != _browses) return;
      state = state.copyWith(
        isLoadingBrowse: false,
        error: mapImportError(error, service),
      );
    }
  }

  /// Names the flow's target in [ManualImportFlowState.targetTitle], from the
  /// library read [getLibraryMatches] shares. A read that fails, or a target
  /// the library does not hold, leaves the title unknown; a later flow that
  /// took over (a different target) is never written to.
  Future<void> _resolveTargetTitle() async {
    final targetId = state.targetId;
    if (targetId == null || targetId <= 0) return;
    try {
      final matches = await getLibraryMatches();
      if (!ref.mounted || state.targetId != targetId) return;
      for (final option in matches) {
        if (option.id == targetId) {
          state = state.copyWith(targetTitle: option.title);
          return;
        }
      }
    } catch (_) {
      // The title is a label. Without it the stations read as they always did.
    }
  }

  /// Opens the Review of every download [service]'s connection finished and
  /// would not import: what Needs you's `Review 18` leads to.
  ///
  /// The downloads are the queue's, as Needs you counts them, so the Review
  /// holds what the card promised. Each one's files are read by the client's
  /// id for it (`GET /manualimport?downloadId=`), as the arr's own queue reads
  /// them, never by scanning a folder, which would sweep in whatever else the
  /// client left beside them; one that will not list its files takes nobody
  /// else's with it. The files the arr would take as they are arrive
  /// selected; the rest wait for the user.
  ///
  /// An import of this connection still running keeps its command and its
  /// files, which stay out of the Review: they are on their way already.
  Future<void> startBlocked(ServiceKey service, {String? instanceId}) async {
    final connection = instanceId ?? '';
    final previous = state;
    final running =
        previous.blocked != null &&
        previous.service == service &&
        previous.instanceId == connection &&
        (previous.command?.isActive ?? false);
    state = ManualImportFlowState(
      service: service,
      instanceId: connection,
      isLoadingItems: true,
      blocked: const BlockedImportReview(),
      command: running ? previous.command : null,
      submittedItems: running ? previous.submittedItems : const [],
      submittedPaths: running ? previous.submittedPaths : const {},
    );
    _libraryMatches = null;
    final read = ++_scans;
    _blockedCancel?.cancel();
    final cancel = _blockedCancel = CancelToken();

    try {
      final inFlight = await ref.read(servicesInFlightProvider.future);
      if (read != _scans) return;
      final lens = ref.read(activeInstanceProvider(service))?.id ?? '';
      final downloads = blockedDownloadsOf(
        inFlight.faults,
        service,
        connection: connection,
        lens: lens,
      );
      state = state.copyWith(
        blocked: BlockedImportReview(readTotal: downloads.length),
      );
      final api = _api(service);
      final reads = await Future.wait([
        for (final download in downloads)
          api
              .getDownloadImportItems(
                downloadId: download.downloadId,
                cancelToken: cancel,
              )
              .then<List<ManualImportItem>?>(
                (items) {
                  _blockedReadFinished(read);
                  return items;
                },
                onError: (Object _) {
                  _blockedReadFinished(read);
                  return null;
                },
              ),
      ]);
      if (read != _scans) return;
      final spent = state.submittedPaths;
      final seen = <String>{};
      final items = [
        for (final read in reads)
          for (final item in read ?? const <ManualImportItem>[])
            if (!spent.contains(item.path) && seen.add(item.path)) item,
      ];
      final split = splitBlockedImport(service, items);
      final replacing = await _replacedQualities(service, api, [
        ...split.clear,
        ...split.needYou,
      ]);
      if (read != _scans) return;
      state = state.copyWith(
        items: [...split.clear, ...split.needYou],
        selectedPaths: {for (final item in split.clear) item.path},
        blocked: BlockedImportReview(
          downloads: downloads,
          needYouPaths: [for (final item in split.needYou) item.path],
          needYouKinds: {
            for (final item in split.needYou)
              item.path: needYouKindOf(service, item),
          },
          leftOut: split.leftOut,
          wentIn: split.wentIn,
          unread: reads.where((read) => read == null).length,
          replacing: replacing,
          readTotal: downloads.length,
          readDone: state.blocked?.readDone ?? 0,
        ),
        isLoadingItems: false,
      );
    } catch (error) {
      if (read != _scans) return;
      state = state.copyWith(
        isLoadingItems: false,
        error: mapImportError(error, service),
      );
    }
  }

  /// One download's read of the Review has answered or failed.
  void _blockedReadFinished(int read) {
    if (read != _scans) return;
    final review = state.blocked ?? const BlockedImportReview();
    state = state.copyWith(
      blocked: BlockedImportReview(
        readTotal: review.readTotal,
        readDone: review.readDone + 1,
      ),
    );
  }

  /// Stops the Review's read: its requests are cancelled and whatever they
  /// answer is dropped, so no error is shown. Does nothing when no read of
  /// the Review is running.
  void cancelBlockedRead() {
    if (!state.isLoadingItems || state.blocked == null) return;
    _scans++;
    _blockedCancel?.cancel();
    state = state.copyWith(isLoadingItems: false);
  }

  /// By path, the quality of the library file each of [items] replaces:
  /// Sonarr's from the series' episode files, one read per series; Radarr's
  /// from the movie's own file. A read that fails says nothing, and the
  /// Review only loses the words `each replaces a 720p file`.
  Future<Map<String, String>> _replacedQualities(
    ServiceKey service,
    ManualImportService api,
    List<ManualImportItem> items,
  ) async {
    final replacing = <String, String>{};
    switch (service) {
      case ServiceKey.sonarr:
        final seriesIds = {
          for (final item in items)
            if ((intOrNull(item.series?['id']) ?? 0) > 0)
              intOrNull(item.series!['id'])!,
        };
        final qualities = <int, String>{};
        await Future.wait([
          for (final id in seriesIds)
            api
                .getEpisodeFileQualities(id)
                .then(qualities.addAll, onError: (Object _) {}),
        ]);
        for (final item in items) {
          for (final episode in item.episodes) {
            final name = qualities[intOrNull(episode['episodeFileId']) ?? 0];
            if (name != null) {
              replacing[item.path] = name;
              break;
            }
          }
        }
      case ServiceKey.radarr:
        for (final item in items) {
          final file = mapOrNull(item.movie?['movieFile']);
          final name = stringOrNull(
            mapOrNull(mapOrNull(file?['quality'])?['quality'])?['name'],
          );
          if (name != null) replacing[item.path] = name;
        }
      case _:
        break;
    }
    return replacing;
  }

  /// Places a file Sonarr could not on [season] and [episode] of the series
  /// it was grabbed for, and adds it to the import. The words of what stood
  /// in the way, or null once it is placed.
  Future<String?> placeEpisode(
    ManualImportItem item, {
    required int season,
    required int episode,
  }) async {
    final service = state.service;
    final series = item.series;
    final seriesId = intOrNull(series?['id']) ?? 0;
    if (service != ServiceKey.sonarr || series == null || seriesId <= 0) {
      return "This file isn't from a series.";
    }
    try {
      final episodes = await getEpisodes(
        seriesId: seriesId,
        seasonNumber: season,
      );
      final match = episodes
          .where(
            (each) =>
                each.seasonNumber == season && each.episodeNumber == episode,
          )
          .firstOrNull;
      if (match == null) {
        return '${seasonChipLabel(season)} has no '
            '${formatEpisodeOrdinal(episode)}.';
      }
      final resolved = await applyFixAssignment(
        item,
        ManualImportFixAssignment(
          match: ManualImportLookupResult.fromJson(service!, series),
          episode: match,
          episodes: [match],
        ),
      );
      return resolved == null ? state.error : null;
    } catch (error) {
      return mapImportError(error, ServiceKey.sonarr);
    }
  }

  Future<void> _loadDownloadFolders(
    ServiceKey service,
    ManualImportService api,
    String connection,
  ) async {
    final folders = await api.getDownloadFolders();
    // The notifier may have been disposed while the queue was read, and a
    // different service or connection may have taken over.
    if (!ref.mounted) return;
    if (state.service != service || state.instanceId != connection) return;
    state = state.copyWith(downloadFolders: folders);
  }

  /// Opens [path] in Locate and, unless [choose] is false, makes it the folder
  /// to scan.
  Future<void> selectFolder(String path, {bool choose = true}) async {
    final service = state.service;
    if (service == null || path.isEmpty) return;

    // Choosing a folder ends any scan of the one before it: what that scan
    // finds belongs to a folder that is no longer the selected one.
    final read = ++_browses;
    _scans++;
    _blockedCancel?.cancel();
    state = state.copyWith(
      currentPath: path,
      selectedFolder: choose ? path : null,
      fileSystem: null,
      isLoadingBrowse: true,
      isLoadingItems: false,
      error: null,
    );

    try {
      final api = _api(service);
      final fileSystem = await api.getFileSystem(path);
      if (read != _browses) return;
      state = state.copyWith(fileSystem: fileSystem, isLoadingBrowse: false);
    } catch (error) {
      if (read != _browses) return;
      state = state.copyWith(
        isLoadingBrowse: false,
        error: mapImportError(error, service),
      );
    }
  }

  Future<void> loadSelectedFolderItems() async {
    final items = await _refreshSelectedFolderItems(clearItems: true);
    if (items == null) return;
    if (items.isNotEmpty || state.error == null) _persistLastFolder();
    await _applyTargetPreselection();
  }

  /// Remembers the scanned folder, and when, so Locate can offer it back next
  /// time with a "2 h ago" that says whether it is still the right one.
  void _persistLastFolder() {
    final service = state.service;
    final folder = state.selectedFolder;
    if (service == null || folder == null || folder.isEmpty || folder == '/') {
      return;
    }
    final connection = state.instanceId;
    // Best-effort convenience: tests run without a prefs override, and a
    // missing shortcut must never fail a scan that succeeded.
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      prefs.setString(manualImportLastFolderKey(service, connection), folder);
      prefs.setString(
        manualImportLastScanKey(service, connection),
        DateTime.now().toUtc().toIso8601String(),
      );
      ref.invalidate(manualImportLastFolderProvider((service, connection)));
    } catch (_) {}
  }

  /// When the flow was launched from a specific movie/series/artist
  /// ([ManualImportFlowState.targetId]), pre-assign that title as the match for
  /// files the server could not identify, so the user doesn't have to re-match
  /// what they already came from. Movies resolve fully; for series/artists this
  /// only fills in files whose season+episode / album+track the server already
  /// parsed. Anything ambiguous is left untouched for the Fix sheet.
  ///
  /// Crucially this reuses the exact same guarded path as the manual bulk-fix
  /// ([applyBulkFixAssignments] + [libraryGuardError]) and only applies an
  /// assignment that is already valid, so it can never produce a broken import
  /// payload; the pre-filled matches remain fully editable before confirming.
  ///
  /// Three things keep the guess from becoming a decision.
  ///
  /// It only ever touches files the service could import at all
  /// ([manualImportIsSupportedFile]): Radarr's guard is satisfied by a
  /// `movieId` alone, so without that filter a scan of a shared downloads folder
  /// wrote the launch target into every unmatched row it returned: samples,
  /// subtitles, artwork, NFOs.
  ///
  /// It only touches files whose *name* says they are the target
  /// ([manualImportFileNamesTitle]). [targetId] survives every
  /// [selectFolder]/scan for the rest of the flow, and nothing about the launch
  /// pins it to a folder: the entry points that carry a target carry no path,
  /// so "any video file in whatever folder is on screen" meant a scan of the
  /// whole downloads root labelled every unidentified rip in it with the movie
  /// the user happened to come from.
  ///
  /// And it does **not** select what it assigns: a guess the user never reviewed
  /// must not arrive pre-ticked in the batch that "Confirm import" sends.
  Future<void> _applyTargetPreselection() async {
    final service = state.service;
    final targetId = state.targetId;
    if (service == null || targetId == null || targetId <= 0) return;

    final importable = state.items
        .where(
          (item) =>
              item.isSelectable &&
              !item.hasMatchFor(service) &&
              manualImportIsSupportedFile(service, item),
        )
        .toList(growable: false);
    if (importable.isEmpty) return;

    ManualImportLookupResult? target;
    try {
      final matches = await getLibraryMatches();
      for (final option in matches) {
        if (option.id == targetId) {
          target = option;
          break;
        }
      }
    } catch (_) {
      return; // Best-effort: fall back to fully manual matching.
    }
    final match = target;
    if (match == null) return;

    final unmatched = importable
        .where((item) => manualImportFileNamesTitle(match.title, item))
        .toList(growable: false);
    if (unmatched.isEmpty) return;

    final assignments = <ManualImportItem, ManualImportFixAssignment>{};
    for (final item in unmatched) {
      final parsed = _assignmentForItem(service, item);
      final candidate = ManualImportFixAssignment(
        match: match,
        episode: parsed.episode,
        episodes: parsed.episodes,
        album: parsed.album,
        track: parsed.track,
        tracks: parsed.tracks,
        book: parsed.book,
        keepsRelease: parsed.keepsRelease,
      );
      if (libraryGuardError(service, candidate) == null) {
        assignments[item] = candidate;
      }
    }

    if (assignments.isNotEmpty) {
      await applyBulkFixAssignments(assignments, select: false);
    }
  }

  /// The token of the folder scan in flight: cancelled by [cancelScan], or by
  /// the next scan that replaces it.
  CancelToken? _scanCancel;

  /// The files as the last scan gave them, by path: one that differs now was
  /// changed here since, by hand or by the app's own match.
  Map<String, ManualImportItem> _asScanned = const {};

  /// Null when a later read took over before this one answered: nothing was
  /// written, and the caller has nothing more to do for it.
  Future<List<ManualImportItem>?> _refreshSelectedFolderItems({
    bool preserveSelection = false,
    bool clearItems = false,
    bool preserveCommand = false,
  }) async {
    final service = state.service;
    final folder = state.selectedFolder;
    if (service == null || folder == null || folder.isEmpty) return const [];

    final previousSelected = state.selectedPaths;
    // A fresh scan of a folder starts a new session and drops any command; a
    // refresh *of the same* scan must keep it, or the files it is importing
    // would come back selectable mid-flight.
    // So must a new scan while the import still runs, for the same reason.
    final keepsCommand = preserveCommand || (state.command?.isActive ?? false);
    final Object? commandArg = keepsCommand ? _noValue : null;
    // An edition chosen on the last scan does not carry into a new one, and a
    // re-check still running answers for files that are no longer there.
    if (!preserveCommand) {
      _editionReads++;
      _editionCancel?.cancel();
      _editionCancel = null;
    }

    state = state.copyWith(
      isLoadingItems: true,
      editionByAlbum: preserveCommand ? null : const {},
      editionCheck: preserveCommand ? _noValue : null,
      items: clearItems ? const [] : null,
      selectedPaths: preserveSelection ? null : const {},
      fixSelectionPaths: const {},
      command: commandArg,
      submittedPaths: keepsCommand ? null : const {},
      error: null,
    );
    final read = ++_scans;
    _scanCancel?.cancel();
    final cancel = _scanCancel = CancelToken();

    try {
      final api = _api(service);
      final scanned = await api.getManualImportItems(
        folder: folder,
        // Always: the files the service already holds are part of the review,
        // not noise. Left filtered, an already-imported file simply vanishes
        // from the scan, which is how "is this one already in the library?"
        // came to have no answer, and how a folder that looked half-empty was
        // actually reporting a successful earlier import.
        filterExistingFiles: false,
        cancelToken: cancel,
      );
      if (read != _scans) return null;
      if (keepsCommand && !preserveCommand) {
        // Nobody watches the import from here: whether it ended decides which
        // of these files can go again.
        await _readCommand(api);
        if (read != _scans) return null;
      }
      final blocked = keepsCommand ? state.blockedPaths : const <String>{};
      // Coming back from Track, a match made by hand stays: the scan only says
      // which files are still there.
      final edited = {
        if (preserveCommand)
          for (final item in state.items)
            if (!identical(item, _asScanned[item.path])) item.path: item,
      };
      _asScanned = {for (final item in scanned) item.path: item};
      final items = edited.isEmpty
          ? scanned
          : [for (final item in scanned) edited[item.path] ?? item];
      // Only files that are actually importable are preselected. Selecting the
      // unmatched ones too is how the old flow ended up with a confirm button
      // that one bad file could hold hostage, and an already-imported file is
      // never preselected either, because sending one again is a decision the
      // user makes, not a default.
      //
      // Nor is a sample. It is matched as precisely as the rip beside it, so it
      // passed every readiness test and arrived ticked: "Import 4 files" was
      // five, and the fifth was a 42 MB trailer about to be moved into the
      // library under the feature's name. The row stays visible and tickable:
      // this removes a default, not a capability.
      //
      // With a target, a file the service matched to another title is not a
      // default either: the flow was opened from one title, and ticking another
      // title's file would import it there under the user's nose. It stays
      // visible and tickable, as a sample does.
      final targetId = state.targetId;
      final readyPaths = items
          .where(
            (item) =>
                item.isReadyForImportFor(service) &&
                !item.isSample &&
                !blocked.contains(item.path) &&
                (targetId == null ||
                    !item.isMatchedToOtherTitle(service, targetId)),
          )
          .map((item) => item.path)
          .toSet();
      // A preserved selection may legitimately hold a ticked re-import, so the
      // surviving set is everything submittable rather than everything ready.
      final selectedPaths = preserveSelection
          ? previousSelected.intersection(
              items
                  .where(
                    (item) =>
                        item.isSubmittableFor(service) &&
                        !blocked.contains(item.path),
                  )
                  .map((item) => item.path)
                  .toSet(),
            )
          : readyPaths;
      state = state.copyWith(
        items: items,
        selectedPaths: selectedPaths,
        isLoadingItems: false,
      );
      return items;
    } catch (error) {
      if (read != _scans) return null;
      state = state.copyWith(
        isLoadingItems: false,
        error: mapImportError(error, service),
      );
      return const [];
    }
  }

  /// Stops the folder scan the user is waiting on. Its request is cancelled
  /// and whatever it would have answered is dropped: no error is left behind,
  /// and the screen goes back to the folder it was reading. Does nothing when
  /// no scan is running.
  void cancelScan() {
    if (!state.isLoadingItems) return;
    _scans++;
    _scanCancel?.cancel();
    _scanCancel = null;
    state = state.copyWith(isLoadingItems: false);
  }

  /// The token of the album re-check in flight. [_editionReads] tells a
  /// finished re-check from one that was cancelled or overtaken.
  CancelToken? _editionCancel;
  int _editionReads = 0;

  /// Re-checks the files of one album against [release]: Lidarr answers each
  /// file again, matched to that edition, and nothing is imported. The files
  /// the answer names are replaced by it; the matched ones are ticked, as the
  /// scan ticks ready files. A failure leaves the files as they were and says
  /// so in [ManualImportFlowState.editionCheck].
  Future<void> checkAlbumEdition(
    String albumKey,
    ManualImportRelease release,
  ) async {
    final service = state.service;
    if (service == null || service != ServiceKey.lidarr) return;
    if (state.editionCheck?.isRunning ?? false) return;
    final instanceId = state.instanceId;

    final blocked = state.blockedPaths;
    final files = [
      for (final item in state.items)
        if (manualImportAlbumKey(item) == albumKey &&
            !item.isAlreadyImported &&
            !blocked.contains(item.path))
          item,
    ];
    if (files.isEmpty) return;
    final paths = {for (final file in files) file.path};

    final read = ++_editionReads;
    final cancel = _editionCancel = CancelToken();
    state = state.copyWith(
      editionCheck: ManualImportEditionCheck.running(
        albumKey: albumKey,
        release: release,
        fileCount: files.length,
      ),
    );
    try {
      final answers = await _api(service).recheckAlbumRelease(
        files,
        albumReleaseId: release.id,
        cancelToken: cancel,
      );
      if (read != _editionReads) return;
      // A flow switch while Lidarr answered belongs to another flow now:
      // its items must not take this answer.
      if (state.service != service || state.instanceId != instanceId) return;
      _editionCancel = null;
      // The files may have been handed to an import while this check ran:
      // they are spent, and the answer must not tick them again.
      final blockedNow = state.blockedPaths;
      final items = manualImportReplaceRechecked(
        items: state.items,
        answers: answers,
        paths: paths,
        albumReleaseId: release.id,
      );
      final matched = {
        for (final item in items)
          if (paths.contains(item.path) &&
              item.isReadyForImportFor(service) &&
              !item.isSample &&
              !blockedNow.contains(item.path))
            item.path,
      };
      state = state.copyWith(
        items: items,
        selectedPaths: {
          ...state.selectedPaths.where(
            (path) => !paths.contains(path) && !blockedNow.contains(path),
          ),
          ...matched,
        },
        editionByAlbum: {...state.editionByAlbum, albumKey: release.id},
        editionCheck: null,
      );
    } catch (error) {
      if (read != _editionReads) return;
      if (state.service != service || state.instanceId != instanceId) return;
      _editionCancel = null;
      state = state.copyWith(
        editionCheck: ManualImportEditionCheck.failed(
          albumKey: albumKey,
          release: release,
          fileCount: files.length,
          error: error,
          message: mapImportError(error, service),
        ),
      );
    }
  }

  /// Stops an album re-check in flight. The files stay as they were, and no
  /// error is left behind. Does nothing when no re-check is running.
  void cancelAlbumEdition() {
    if (!(state.editionCheck?.isRunning ?? false)) return;
    _editionReads++;
    _editionCancel?.cancel();
    _editionCancel = null;
    state = state.copyWith(editionCheck: null);
  }

  void toggleItem(ManualImportItem item, bool selected) {
    final service = state.service;
    // A matched file, or an already-imported one the user is deliberately
    // sending again. An unmatched file gets here through the fix flow, which
    // selects it once it becomes valid. A file already handed to a command in
    // this session is never selectable again.
    if (service == null ||
        !item.isSubmittableFor(service) ||
        state.blockedPaths.contains(item.path)) {
      return;
    }
    final next = {...state.selectedPaths};
    if (selected) {
      next.add(item.path);
    } else {
      next.remove(item.path);
    }
    state = state.copyWith(selectedPaths: next);
  }

  void toggleAllReady() {
    if (state.allReadySelected) {
      state = state.copyWith(selectedPaths: const {});
      return;
    }

    state = state.copyWith(
      selectedPaths: state.selectAllItems.map((item) => item.path).toSet(),
    );
  }

  /// Replaces the selection with exactly [items].
  ///
  /// The payoff of the filter: narrow to one series, take those and nothing
  /// else. Without it a filtered view still imports whatever was selected off
  /// screen, which is the one thing a user who filtered did not ask for.
  ///
  /// Samples stay out, as in every default, unless they are all there is.
  void selectOnly(List<ManualImportItem> items) {
    final service = state.service;
    if (service == null) return;
    state = state.copyWith(
      selectedPaths: importableOf(items)
          .where((item) => item.isReadyForImportFor(service))
          .map((item) => item.path)
          .toSet(),
    );
  }

  /// Selects or clears a whole group of ready files at once.
  ///
  /// The gesture the grouped list exists for: one tap to take every episode of
  /// one series, rather than forty taps down a flat list of four hundred.
  void setGroupSelected(List<ManualImportItem> group, bool selected) {
    final service = state.service;
    if (service == null) return;
    final paths = group
        .where((item) => item.isReadyForImportFor(service))
        .map((item) => item.path)
        .toSet();
    if (paths.isEmpty) return;

    final next = {...state.selectedPaths};
    if (selected) {
      next.addAll(paths);
    } else {
      next.removeAll(paths);
    }
    state = state.copyWith(selectedPaths: next);
  }

  /// Ticks an unmatched file into the shared-assignment selection.
  void toggleFixSelection(ManualImportItem item, bool selected) {
    final next = {...state.fixSelectionPaths};
    if (selected) {
      next.add(item.path);
    } else {
      next.remove(item.path);
    }
    state = state.copyWith(fixSelectionPaths: next);
  }

  void clearFixSelection() {
    if (state.fixSelectionPaths.isEmpty) return;
    state = state.copyWith(fixSelectionPaths: const {});
  }

  Future<List<ManualImportLookupResult>> lookup(String term) async {
    final service = state.service;
    if (service == null) return const [];
    return _api(service).lookup(term);
  }

  /// The bound connection's library, the list the Fix sheet opens on.
  ///
  /// It is the whole of `GET /movie`, `/series` or `/artist`, megabytes on a
  /// large library, and every sheet asked for it again: thirty files fixed by
  /// hand were thirty downloads, plus one for the preselection. Read once per
  /// flow instead, and shared while in flight; [start] and [startBlocked] drop
  /// it, so a new flow sees a title added meanwhile. A read that fails is not
  /// kept, so the next sheet asks again.
  Future<List<ManualImportLookupResult>> getLibraryMatches() {
    final service = state.service;
    if (service == null) return Future.value(const []);
    final of = (service, state.instanceId);
    final held = _libraryMatches;
    if (held != null && _libraryMatchesOf == of) return held;

    final read = _api(service).getLibraryMatches();
    _libraryMatches = read;
    _libraryMatchesOf = of;
    unawaited(
      read.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_libraryMatches, read)) _libraryMatches = null;
        },
      ),
    );
    return read;
  }

  Future<List<ManualImportQualityOption>> getQualityOptions() async {
    final service = state.service;
    if (service == null) return const [];
    if (state.qualityOptions.isNotEmpty) return state.qualityOptions;

    try {
      final options = await _api(service).getQualityOptions();
      state = state.copyWith(qualityOptions: options);
      return options;
    } catch (error) {
      state = state.copyWith(error: mapImportError(error, service));
      return const [];
    }
  }

  Future<List<ManualImportLanguageOption>> getLanguageOptions() async {
    final service = state.service;
    if (service == null) return const [];
    if (state.languageOptions.isNotEmpty) return state.languageOptions;

    try {
      final options = await _api(service).getLanguageOptions();
      state = state.copyWith(languageOptions: options);
      return options;
    } catch (error) {
      state = state.copyWith(error: mapImportError(error, service));
      return const [];
    }
  }

  void setImportMode(ManualImportMode importMode) {
    state = state.copyWith(importMode: importMode);
  }

  /// Applies a fix assignment to a single item locally, with no API call.
  ///
  /// The actual import is triggered separately via [confirmImport], which
  /// POSTs the `ManualImport` command for all currently selected items.
  /// This method only updates the in-memory item so that
  /// `isReadyForImportFor(service)` returns true and the item can be added
  /// to the selection.
  Future<ManualImportItem?> applyFixAssignment(
    ManualImportItem item,
    ManualImportFixAssignment assignment,
  ) async {
    final service = state.service;
    if (service == null) return null;

    final guardError = libraryGuardError(service, assignment);
    if (guardError != null) {
      state = state.copyWith(error: guardError);
      return null;
    }

    final resolved = item.resolvedWithAssignment(service, assignment);
    state = state.copyWith(
      items: [
        // Matched on the path alone. The id used to be an alternative here, but
        // it is not an identity: `ManualImportItem.fromJson` falls back to
        // `path.hashCode` when the server sends none, so the clause was
        // redundant for every conforming payload while leaving one service that
        // returns a constant id able to splatter one resolved item over every
        // row in the scan. The path is what the import command sends, so the
        // path is what selects the row it belongs to.
        for (final existing in state.items)
          if (existing.path == item.path) resolved else existing,
      ],
      // Auto-select the now-ready item so "Confirm import" picks it up.
      selectedPaths: {...state.selectedPaths, resolved.path},
      error: null,
    );
    return resolved;
  }

  Future<ManualImportItem?> updateItemMetadata(
    ManualImportItem item, {
    ManualImportQualityOption? quality,
    List<ManualImportLanguageOption>? languages,
  }) async {
    final service = state.service;
    if (service == null) return null;
    if (!item.hasMatchFor(service)) return item;

    final qualityOverride = quality?.toQualityModel(
      currentQuality: item.quality,
    );
    final languageOverride = languages
        ?.map((item) => item.toLanguageResource())
        .toList(growable: false);
    final draft = item.withMetadataOverrides(
      quality: qualityOverride,
      languages: languageOverride,
    );

    final assignment = _assignmentForItem(service, draft);

    return applyFixAssignment(draft, assignment);
  }

  /// Applies fix assignments to a batch of items locally, with no API call.
  ///
  /// Mirrors [applyFixAssignment] for the bulk fix flow. The actual import
  /// is triggered separately via [confirmImport].
  ///
  /// [select] adds the now-ready files to the import selection, which is right
  /// when the user just assigned them by hand and wrong when the app guessed on
  /// their behalf. See [_applyTargetPreselection].
  Future<List<ManualImportItem>> applyBulkFixAssignments(
    Map<ManualImportItem, ManualImportFixAssignment> assignments, {
    bool select = true,
  }) async {
    final service = state.service;
    if (service == null || assignments.isEmpty) return const [];

    // Library guard: fail fast, don't update state for invalid assignments.
    for (final entry in assignments.entries) {
      final guardError = libraryGuardError(service, entry.value);
      if (guardError != null) {
        state = state.copyWith(error: guardError);
        return const [];
      }
    }

    final updatedByPath = <String, ManualImportItem>{};
    for (final entry in assignments.entries) {
      final resolved = entry.key.resolvedWithAssignment(service, entry.value);
      updatedByPath[entry.key.path] = resolved;
    }
    state = state.copyWith(
      items: [
        for (final existing in state.items)
          updatedByPath[existing.path] ?? existing,
      ],
      // Auto-select the now-ready items so "Confirm import" picks them up.
      selectedPaths: select
          ? {...state.selectedPaths, ...updatedByPath.keys}
          : state.selectedPaths,
      // They are no longer unmatched, so the shared-assignment tick is spent.
      fixSelectionPaths: state.fixSelectionPaths.difference(
        updatedByPath.keys.toSet(),
      ),
      error: null,
    );
    final refreshed = state.items
        .where((item) => updatedByPath.containsKey(item.path))
        .toList(growable: false);
    return refreshed;
  }

  Future<List<ManualImportEpisode>> getEpisodes({
    required int seriesId,
    int? seasonNumber,
  }) async {
    final service = state.service;
    if (service != ServiceKey.sonarr) return const [];
    return _api(
      service!,
    ).getEpisodes(seriesId: seriesId, seasonNumber: seasonNumber);
  }

  Future<List<ManualImportAlbum>> getAlbums(int artistId) async {
    final service = state.service;
    if (service != ServiceKey.lidarr) return const [];
    return _api(service!).getAlbums(artistId);
  }

  Future<List<ManualImportTrack>> getTracks(int albumId) async {
    final service = state.service;
    if (service != ServiceKey.lidarr) return const [];
    return _api(service!).getTracks(albumId: albumId);
  }

  Future<List<ManualImportBook>> getBooks(int authorId) async {
    final service = state.service;
    if (service != ServiceKey.readarr) return const [];
    return _api(service!).getBooks(authorId);
  }

  /// Posts the selected files as one `ManualImport` command.
  ///
  /// Returns the existing command, without posting, when there is nothing new
  /// to send, so navigating back into Track is always safe and pressing the
  /// button twice can never queue the same files twice.
  Future<ManualImportCommandStatus?> confirmImport() async {
    final service = state.service;
    if (service == null) return null;

    // Everything already handed over: this is a navigation, not a submission.
    final files = state.selectedItems
        .where((item) => !state.blockedPaths.contains(item.path))
        .toList(growable: false);
    if (files.isEmpty) return state.command;
    if (!state.canImportSelected) return null;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      final command = await _startCommand(service, files);
      final submitted = files.map((item) => item.path).toSet();
      state = state.copyWith(
        command: command,
        commandEndedAt: command.isActive ? null : _clock(),
        submittedItems: files,
        // The batch is spent: drop it from the selection and record it, so the
        // Review screen behind Track offers no way to send it again.
        submittedPaths: {...state.submittedPaths, ...submitted},
        selectedPaths: state.selectedPaths.difference(submitted),
        isSubmitting: false,
      );
      return command;
    } catch (error) {
      state = state.copyWith(
        isSubmitting: false,
        error: mapImportSendError(error, service),
      );
      return null;
    }
  }

  /// Hands [files] to the service, once. A send whose outcome is unknown may
  /// have started the import, so the service's own commands are read before
  /// anything says it failed; when that read fails too, the next attempt reads
  /// them before it sends.
  Future<ManualImportCommandStatus> _startCommand(
    ServiceKey service,
    List<ManualImportItem> files,
  ) async {
    final api = _api(service);
    final batch = (
      service: service,
      instanceId: state.instanceId,
      paths: {for (final file in files) file.path},
    );
    var known = state.command?.id ?? 0;

    if (_unread case final unread?
        when unread.service == batch.service &&
            unread.instanceId == batch.instanceId &&
            setEquals(unread.paths, batch.paths)) {
      final landed = await api.findManualImport(
        batch.paths,
        after: unread.after,
      );
      _unread = null;
      if (landed != null) return landed;
    }

    // The same files may have been imported minutes ago, from here or from the
    // service's own page: that import is not this one, should the answer get
    // lost. One still running is, since the service hands it back.
    try {
      final before = await api.findManualImport(batch.paths, after: known);
      if (before != null && !before.isActive) known = before.id;
    } on Object {
      // The send says what is wrong, if anything is.
    }

    try {
      return await api.startManualImport(
        files,
        importMode: state.importMode,
        // Only when the batch genuinely contains a file the service already
        // holds: this flag lets Lidarr overwrite what is in the library, and it
        // has no business being on for an ordinary import.
        replaceExistingFiles: files.any((item) => item.isAlreadyImported),
      );
    } catch (error) {
      if (!writeMayHaveLanded(error)) rethrow;
      ManualImportCommandStatus? landed;
      try {
        landed = await api.findManualImport(batch.paths, after: known);
      } on Object {
        // What went wrong is the send: this read is only why it stays unknown.
        _unread = (
          service: batch.service,
          instanceId: batch.instanceId,
          paths: batch.paths,
          after: known,
        );
      }
      if (landed == null) rethrow;
      return landed;
    }
  }

  /// Re-posts the batch a failed command left behind.
  ///
  /// The failed leaf of Track is the one place this is reachable, and it is
  /// also the only command state in which [ManualImportFlowState.blockedPaths]
  /// releases those paths: a failed import leaves the files where they were, so
  /// retrying after fixing the cause (a full disk, a permission, a service
  /// restart) is exactly what should happen next.
  ///
  /// It re-posts [ManualImportFlowState.submittedItems] rather than the
  /// selection, because confirming spent the selection; making the user walk
  /// back to Review and re-tick the same files would be asking them to re-decide
  /// something they already decided.
  Future<ManualImportCommandStatus?> retryImport() async {
    final service = state.service;
    final command = state.command;
    final files = state.submittedItems;
    if (service == null || command == null || !command.isFailure) return null;
    if (files.isEmpty || state.isSubmitting) return null;

    state = state.copyWith(isSubmitting: true, error: null);
    try {
      final next = await _startCommand(service, files);
      state = state.copyWith(
        command: next,
        commandEndedAt: next.isActive ? null : _clock(),
        isSubmitting: false,
      );
      return next;
    } catch (error) {
      state = state.copyWith(
        isSubmitting: false,
        error: mapImportSendError(error, service),
      );
      return null;
    }
  }

  /// Re-reads the folder when the user comes back from Track.
  ///
  /// The service is the authority on what is still on disk: files it imported
  /// are gone, files it failed on are still there. Keeping the command and the
  /// submitted set through the refresh is what stops a still-present file from
  /// quietly becoming selectable again while its import is in flight.
  Future<void> refreshAfterImport() async {
    if (state.command == null || state.isLoadingItems) return;
    await _refreshSelectedFolderItems(
      preserveSelection: true,
      preserveCommand: true,
    );
  }

  /// Reads the running command once, with nobody waiting on it: a read that
  /// fails leaves it as it was.
  Future<void> _readCommand(ManualImportService api) async {
    final command = state.command;
    if (command == null || !command.isActive) return;
    try {
      final next = await api.getCommand(command.id);
      if (!ref.mounted || state.command?.id != command.id) return;
      state = state.copyWith(
        command: next,
        commandEndedAt: next.isActive ? null : _clock(),
      );
    } catch (_) {
      // Still running, as far as anyone knows.
    }
  }

  Future<void> pollCommand() async {
    final service = state.service;
    final command = state.command;
    if (service == null || command == null || !command.isActive) return;

    try {
      final api = _api(service);
      final next = await api.getCommand(command.id);
      state = state.copyWith(
        command: next,
        commandEndedAt: next.isActive ? null : _clock(),
      );
    } catch (error) {
      state = state.copyWith(error: mapImportError(error, service));
    }
  }
}

ManualImportFixAssignment _assignmentForItem(
  ServiceKey service,
  ManualImportItem item,
) {
  final matchPayload = switch (service) {
    ServiceKey.radarr => item.movie ?? const <String, dynamic>{},
    ServiceKey.sonarr => item.series ?? const <String, dynamic>{},
    ServiceKey.lidarr => item.artist ?? const <String, dynamic>{},
    ServiceKey.readarr => item.author ?? const <String, dynamic>{},
    _ => const <String, dynamic>{},
  };
  final episodes = service == ServiceKey.sonarr
      ? item.episodes
            .map(ManualImportEpisode.fromJson)
            .where((item) => item.id > 0)
            .toList(growable: false)
      : const <ManualImportEpisode>[];
  final episode = service == ServiceKey.sonarr && item.episodes.isNotEmpty
      ? ManualImportEpisode.fromJson(item.episodes.first)
      : null;
  final tracks = service == ServiceKey.lidarr
      ? item.tracks
            .map(ManualImportTrack.fromJson)
            .where((item) => item.id > 0)
            .toList(growable: false)
      : const <ManualImportTrack>[];
  final track = service == ServiceKey.lidarr && item.tracks.isNotEmpty
      ? ManualImportTrack.fromJson(item.tracks.first)
      : null;

  return ManualImportFixAssignment(
    match: ManualImportLookupResult.fromJson(service, matchPayload),
    episode: episode,
    episodes: episodes,
    album: service == ServiceKey.lidarr && item.album != null
        ? ManualImportAlbum.fromJson(item.album!)
        : null,
    track: track,
    tracks: tracks,
    keepsRelease: true,
    book: service == ServiceKey.readarr && item.book != null
        ? ManualImportBook.fromJson(item.book!)
        : null,
  );
}

/// [items] without their samples, or as they are when there is nothing else.
List<ManualImportItem> importableOf(List<ManualImportItem> items) {
  final whole = [
    for (final item in items)
      if (!item.isSample) item,
  ];
  return whole.isEmpty ? items : whole;
}

/// The downloads [service]'s connection finished and would not import, from
/// the queue's faults: the ones Needs you counts on that connection's card.
/// An empty id on either side is the lens, as a link that names none is.
List<BlockedDownload> blockedDownloadsOf(
  Iterable<ServiceQueueItem> faults,
  ServiceKey service, {
  required String connection,
  required String lens,
}) {
  String resolved(String id) => id.isEmpty ? lens : id;
  final seen = <String>{};
  return [
    for (final item in faults)
      if (item.fault == InFlightFault.needsImport &&
          item.service == service &&
          resolved(item.instanceId) == resolved(connection))
        if (item.downloadId case final downloadId?
            when downloadId.isNotEmpty && seen.add(downloadId))
          BlockedDownload(
            downloadId: downloadId,
            title: item.title,
            mediaId: item.mediaId,
            message: item.warning,
          ),
  ];
}

/// A station's subtitle: the service, then the flow's target title when it is
/// known (`Radarr · for The Lion King · 1 file`), then the station's own [tail].
/// Without a known title the subtitle is the service and the tail, as before.
String manualImportStationSubtitle(
  ManualImportFlowState state,
  ServiceKey service,
  String tail,
) {
  final title = state.targetId == null ? null : state.targetTitle;
  final target = title == null ? '' : 'for $title\u00A0· ';
  return '${service.title}\u00A0· $target$tail';
}
