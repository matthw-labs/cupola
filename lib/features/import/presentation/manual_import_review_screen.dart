import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/domain/manual_import_status.dart';
import 'package:cupola/features/import/presentation/manual_import_adjust_sheet.dart';
import 'package:cupola/features/import/presentation/manual_import_edition_rows.dart';
import 'package:cupola/features/import/presentation/manual_import_fix_sheet.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/import/presentation/manual_import_review_facets.dart';
import 'package:cupola/features/import/presentation/manual_import_review_rows.dart';
import 'package:cupola/features/import/presentation/manual_import_routes.dart';
import 'package:cupola/features/import/presentation/manual_import_widgets.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Above this many ready files, groups arrive collapsed.
///
/// A three-file rescue should show its contents immediately; a four-hundred
/// file backlog should show its *shape* (the list of shows), and let the user
/// open the one they came for.
const _autoCollapseThreshold = 20;

/// Above this many scanned files, the filter field appears.
///
/// A three-file rescue does not need a search box above it; anything that runs
/// past a screenful does, and by the time a real downloads folder is involved
/// the filter is the primary way in.
const _filterThreshold = 6;

/// The part of the scan that is actually on screen.
///
/// Every count under a section header describes *this*, never the whole scan.
/// The two used to be mixed on one screen: "Showing 64 of 1970 files" above a
/// section reading "59 of 123 selected", and the fraction that named neither
/// the visible list nor a selection the user could see was the one number
/// nobody could reconcile.
class _VisibleFiles {
  final List<ManualImportItem> attention;
  final List<ManualImportItem> ready;
  final List<ManualImportItem> other;
  final List<ManualImportItem> imported;

  /// The text filter alone, without the facet chips: the sections that are
  /// deliberately outside the facet row (a batch in flight) still use it.
  final bool Function(ManualImportItem) matchesQuery;

  _VisibleFiles({
    required this.attention,
    required this.ready,
    required this.other,
    required this.imported,
    required this.matchesQuery,
  });

  int get length =>
      attention.length + ready.length + other.length + imported.length;

  /// Built once per view: `offScreenSelectedCount` asks for it on every call.
  late final Set<String> _paths = {
    for (final item in attention) item.path,
    for (final item in ready) item.path,
    for (final item in other) item.path,
    for (final item in imported) item.path,
  };

  /// How many ticked files the current view is hiding.
  ///
  /// Not a rounding error: the scan preselects every ready file, so filtering
  /// down to one series and clearing it leaves a full selection of files the
  /// user cannot see, and the import button would spend it silently.
  int offScreenSelectedCount(ManualImportFlowState state) {
    final shown = _paths;
    return state.selectedItems
        .where((item) => !shown.contains(item.path))
        .length;
  }

  /// Ticked files of [items] that are on screen.
  int selectedAmong(ManualImportFlowState state, List<ManualImportItem> items) {
    return items
        .where((item) => state.selectedPaths.contains(item.path))
        .length;
  }
}

/// Station 2 (Review): the scanned files, grouped by what they need and by what
/// they matched to.
///
/// Selection and matching live on one list. A file is either matched (checkbox,
/// included in the import), already in the library (checkbox too; ticking it
/// asks for a replacement), in need of a match (tap to fix), or of a kind this
/// service does not import. The old flow split selection and matching across two
/// screens, so you selected blind and discovered the match problems a screen
/// later.
///
/// The counts across the top are the screen's one control for *what is on it*.
/// Show/hide used to be spread over three places: an app-bar toggle for the
/// imported files, a collapsing header for the unmatched ones, a second one for
/// the unimportable ones, and none of them said what they were hiding. Now the
/// four counts are four filters, and the row beneath them says how much of the
/// scan is currently on screen.
class ManualImportReviewScreen extends ConsumerStatefulWidget {
  final ServiceKey service;
  final int? targetId;

  /// The connection the route named (`?i=`), or null when it named none.
  ///
  /// Only load-bearing on a deep link straight to Review: the flow is normally
  /// already bound by Locate, and [ManualImportFlowNotifier.start] leaves a
  /// matching binding alone.
  final String? instanceId;

  /// The folder the route named (`?path=`), or null when it named none.
  ///
  /// Like [instanceId], only load-bearing on a link straight to Review: a
  /// hand-written one, or an old `/import/folder?path=` the router rewrites
  /// here with its query. Without it the station scanned whatever folder the
  /// flow last held, or `/`, which the arr refuses.
  final String? initialPath;

  const ManualImportReviewScreen({
    super.key,
    required this.service,
    this.targetId,
    this.instanceId,
    this.initialPath,
  });

  @override
  ConsumerState<ManualImportReviewScreen> createState() =>
      _ManualImportReviewScreenState();
}

class _ManualImportReviewScreenState
    extends ConsumerState<ManualImportReviewScreen> {
  final _filterController = TextEditingController();

  /// Group titles the user has explicitly opened or closed, overriding the
  /// density default.
  final _expanded = <String>{};
  final _collapsed = <String>{};

  String _query = '';

  /// Facets the user has switched off in the count row.
  ///
  /// "Other" starts hidden: files this service cannot import are the one class
  /// that is never actionable, and a real downloads folder holds dozens of them.
  /// Everything else starts visible, including the files already in the
  /// library, because the whole job of the Review step is to show what the scan
  /// found, and a file silently missing from the list is how "I already imported
  /// that" became an unanswerable question.
  final _hidden = <ManualImportFacet>{ManualImportFacet.other};

  /// The last [_visibleFiles] result and what it was built from. See there.
  _VisibleFiles? _viewMemo;
  (
    List<ManualImportItem>,
    List<ManualImportItem>,
    List<ManualImportItem>,
    List<ManualImportItem>,
  )?
  _viewMemoSources;
  String? _viewMemoQuery;
  Set<ManualImportFacet> _viewMemoHidden = const {};

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final notifier = ref.read(manualImportFlowProvider.notifier);
      final state = ref.read(manualImportFlowProvider);
      final path = widget.initialPath;
      if (state.service != widget.service ||
          // A flow bound to another connection is a scan of another server's
          // disk: it has to be restarted, not continued.
          state.instanceId != (widget.instanceId ?? '') ||
          state.selectedFolder == null ||
          (path != null && path != state.selectedFolder)) {
        await notifier.start(
          widget.service,
          instanceId: widget.instanceId,
          targetId: widget.targetId,
          initialPath: path,
        );
      }
      // Reached with no folder chosen (an old link, a flow that started
      // over): Locate chooses one. Scanning the server's top folder instead
      // would probe every file on it.
      if (ref.read(manualImportFlowProvider).selectedFolder == null) {
        if (mounted) {
          context.pushReplacement(
            manualImportLocation(
              manualImportBrowsePath,
              widget.service,
              targetId: widget.targetId,
              instanceId: widget.instanceId,
            ),
          );
        }
        return;
      }
      await notifier.loadSelectedFolderItems();
    });
  }

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  bool _isGroupExpanded(String title, {required bool defaultExpanded}) {
    // A filter narrows the list to what the user asked for, so hiding it behind
    // a closed group would defeat the search.
    if (_query.trim().isNotEmpty) return true;
    if (_expanded.contains(title)) return true;
    if (_collapsed.contains(title)) return false;
    return defaultExpanded;
  }

  void _toggleGroup(String title, {required bool nowExpanded}) {
    setState(() {
      if (nowExpanded) {
        _expanded.add(title);
        _collapsed.remove(title);
      } else {
        _collapsed.add(title);
        _expanded.remove(title);
      }
    });
  }

  bool _shows(ManualImportFacet facet) => !_hidden.contains(facet);

  void _toggleFacet(ManualImportFacet facet) {
    setState(() {
      if (!_hidden.remove(facet)) _hidden.add(facet);
    });
  }

  void _setAllGroups(List<String> titles, {required bool expanded}) {
    setState(() {
      _expanded.clear();
      _collapsed.clear();
      if (expanded) {
        _expanded.addAll(titles);
      } else {
        _collapsed.addAll(titles);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(manualImportFlowProvider);
    final folder = state.selectedFolder;
    final folderName = folder == null ? '…' : manualImportPathName(folder);
    final view = _visibleFiles(state);
    // Once per build: the footer and the section header both print it.
    final offScreen = view.offScreenSelectedCount(state);

    final scanned = state.items.length;

    return ManualImportFrame(
      service: widget.service,
      // The same title as Locate and Track; the station bar is what says this
      // is station 2.
      title: manualImportTitle,
      // The canvas prints the size of the scan here and the folder on its own
      // line in the body. The desktop board spells it out: "5 files parsed and
      // probed on the server", and the phone board prints "5 files"; this is
      // one string at every width, so it is the short form, which is the only
      // one that survives a 375pt app bar with two actions in it. The long
      // sentence's real content, that the server parses and probes every file,
      // is on Locate above the button that starts the scan.
      subtitle: manualImportStationSubtitle(
        state,
        widget.service,
        scanned == 0
            ? folderName
            : '$scanned ${scanned == 1 ? 'file' : 'files'}',
      ),
      actions: [
        IconButton(
          tooltip: state.allReadySelected
              ? 'Clear selection'
              : 'Select all ready files',
          icon: Icon(
            state.allReadySelected
                ? Symbols.deselect_rounded
                : Symbols.select_all_rounded,
          ),
          onPressed: state.selectAllItems.isEmpty || state.isLoadingItems
              ? null
              : () => ref
                    .read(manualImportFlowProvider.notifier)
                    .toggleAllReady(),
        ),
        // No "show what I already imported" toggle here any more: the scan
        // always reports those files and the count row filters them, so the one
        // control that changes what is on the list lives next to the list.
        IconButton(
          tooltip: 'Rescan folder',
          icon: const Icon(Symbols.refresh_rounded),
          onPressed: state.isLoadingItems
              ? null
              : () => ref
                    .read(manualImportFlowProvider.notifier)
                    .loadSelectedFolderItems(),
        ),
      ],
      // Not drawn while the scan has not answered: the mode, the selection and
      // the button all describe files the screen does not have yet.
      bottomBar: state.isLoadingItems
          ? null
          : ManualImportReviewFooter(
              service: widget.service,
              targetId: widget.targetId,
              // The import button spends the whole selection, not the part of
              // it on screen, so a filtered view has to say how much of that it
              // is hiding.
              offScreenSelectedCount: offScreen,
            ),
      child: _buildBody(state, view, offScreen),
    );
  }

  Widget _buildBody(
    ManualImportFlowState state,
    _VisibleFiles view,
    int offScreen,
  ) {
    final service = widget.service;

    if (state.isLoadingItems) {
      return _ScanningState(
        service: service,
        state: state,
        onCancel: _cancelScan,
      );
    }

    if (state.error != null && state.items.isEmpty) {
      return AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Symbols.cloud_off_rounded,
          title: 'Scan failed',
          message: state.error,
          accentColor: service.accent,
          action: FilledButton.tonalIcon(
            onPressed: () => ref
                .read(manualImportFlowProvider.notifier)
                .loadSelectedFolderItems(),
            icon: const Icon(
              Symbols.refresh_rounded,
              size: DesignTokens.sizeIcon,
            ),
            label: const Text('Scan again'),
          ),
        ),
      );
    }

    if (state.items.isEmpty) {
      return AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Symbols.movie_filter_rounded,
          title: 'No importable files',
          message:
              '${service.title} found nothing to import in this folder. '
              'Try another folder.',
          accentColor: service.accent,
          action: FilledButton.tonalIcon(
            onPressed: () => context.pop(),
            icon: const Icon(
              Symbols.folder_open_rounded,
              size: DesignTokens.sizeIcon,
            ),
            label: const Text('Choose another folder'),
          ),
        ),
      );
    }

    final rows = _buildRows(state, view, offScreen);

    return ListView.builder(
      // Lazy: a real downloads folder is hundreds of files, and building every
      // row up front is what made this list feel heavy to scroll.
      padding: const EdgeInsets.only(bottom: AppSpacing.x2l),
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index],
    );
  }

  /// Everything that survives both filters: the chip row and the text field.
  ///
  /// Computed once per build and handed to both the list and the footer, so the
  /// counts under the section headers and the warning above the import button
  /// can never disagree about what "in view" means.
  ///
  /// Memoised on the four classified lists (identical while the scan and the
  /// service and the blocked paths are), the text filter and the chips. A
  /// selection change touches none of them, so ticking a file reuses the view.
  _VisibleFiles _visibleFiles(ManualImportFlowState state) {
    final attention = state.attentionItems;
    final ready = state.readyItems;
    final other = state.otherItems;
    final imported = state.importedItems;
    final query = _query;
    final memo = _viewMemo;
    final sources = _viewMemoSources;
    if (memo != null &&
        sources != null &&
        identical(sources.$1, attention) &&
        identical(sources.$2, ready) &&
        identical(sources.$3, other) &&
        identical(sources.$4, imported) &&
        _viewMemoQuery == query &&
        _viewMemoHidden.length == _hidden.length &&
        _viewMemoHidden.containsAll(_hidden)) {
      return memo;
    }

    final service = widget.service;

    bool matches(ManualImportItem item) =>
        manualImportMatchesQuery(service, item, query);

    /// A hidden facet contributes nothing at all, which is what keeps its
    /// section header from appearing above no rows.
    List<ManualImportItem> visible(
      List<ManualImportItem> items,
      ManualImportFacet facet,
    ) => _shows(facet)
        ? items.where(matches).toList(growable: false)
        : const <ManualImportItem>[];

    final view = _VisibleFiles(
      attention: visible(attention, ManualImportFacet.attention),
      ready: visible(ready, ManualImportFacet.ready),
      other: visible(other, ManualImportFacet.other),
      imported: visible(imported, ManualImportFacet.imported),
      matchesQuery: matches,
    );
    _viewMemo = view;
    _viewMemoQuery = query;
    _viewMemoHidden = {..._hidden};
    // The memo keys on the classified lists it was built from.
    _viewMemoSources = (attention, ready, other, imported);
    return view;
  }

  /// Flattens the whole screen into a single row list so the list can stay lazy
  /// while still carrying headers, group headers and per-file rows.
  List<Widget> _buildRows(
    ManualImportFlowState state,
    _VisibleFiles view,
    int offScreen,
  ) {
    final service = widget.service;
    final query = _query;

    final matches = view.matchesQuery;
    final attention = view.attention;
    final ready = view.ready;
    final other = view.other;
    final imported = view.imported;

    final rows = <Widget>[
      ImportStationBar(service: service, activeIndex: 1),
      // The folder is the one fact the whole screen is about and it used to
      // live only in the app-bar subtitle, where the file count now is, so a
      // scan of the wrong folder looked exactly like a scan of the right one
      // until you read a two-line title.
      _ScannedFolderLine(
        service: service,
        folder: state.selectedFolder,
        onChange: () => context.pop(),
      ),
      ManualImportFacetBar(
        counts: {
          ManualImportFacet.ready: state.readyItems.length,
          ManualImportFacet.attention: state.attentionItems.length,
          ManualImportFacet.imported: state.importedItems.length,
          ManualImportFacet.other: state.otherItems.length,
        },
        hidden: _hidden,
        onToggle: _toggleFacet,
      ),
    ];

    if (state.items.length > _filterThreshold) {
      rows.add(
        _FilterField(
          controller: _filterController,
          service: service,
          total: state.items.length,
          onChanged: (value) => setState(() => _query = value),
        ),
      );
    }

    if (state.error != null) {
      rows.add(_InlineError(error: state.error!));
    }

    final visibleCount =
        attention.length + ready.length + other.length + imported.length;
    // The classified total, not `state.items.length`: files already handed to a
    // command are neither filterable nor countable by facet, and they get their
    // own section below, so counting them here would make the fraction lie.
    final totalCount =
        state.readyItems.length +
        state.attentionItems.length +
        state.otherItems.length +
        state.importedItems.length;

    final takes = importableOf(ready);
    if (visibleCount > 0 && visibleCount < totalCount) {
      rows.add(
        _FilterStatus(
          visibleCount: visibleCount,
          totalCount: totalCount,
          // Offered only when it would actually change the selection, so it
          // never reads as a no-op button.
          onSelectOnly:
              takes.isEmpty ||
                  (state.selectedPaths.length == takes.length &&
                      takes.every(
                        (item) => state.selectedPaths.contains(item.path),
                      ))
              ? null
              : () => ref
                    .read(manualImportFlowProvider.notifier)
                    .selectOnly(takes),
          readyCount: takes.length,
        ),
      );
    }

    // Where the last batch went. Shown above everything else because it is the
    // answer to "did my import happen?", and because these rows are the reason
    // the files are missing from the lists below. Deliberately outside the
    // filter: a batch in flight is not a facet the user can switch off.
    final inFlight = state.inFlightItems.where(matches).toList(growable: false);
    final command = state.command;
    if (inFlight.isNotEmpty && command != null) {
      rows.addAll(_inFlightRows(command, inFlight));
    } else if (command != null && state.submittedItems.isNotEmpty) {
      // A finished import has moved its files out of the folder, so there are
      // no rows left to show, but the batch still happened, and the only way
      // back to its result would otherwise be gone with them.
      rows.add(
        _LastImportBanner(
          service: service,
          command: command,
          fileCount: state.submittedItems.length,
          onView: () => _openTrack(),
        ),
      );
    }

    // Nothing left to show, for one of two different reasons, and the recovery
    // differs, so the two are never collapsed into one "no results".
    if (visibleCount == 0 && totalCount > 0) {
      final searching = query.trim().isNotEmpty;
      rows.add(
        AppEmptyState.compact(
          icon: searching
              ? Symbols.search_off_rounded
              : Symbols.filter_alt_off_rounded,
          title: searching
              ? 'No files match "${query.trim()}"'
              : 'Every file is filtered out',
          message: searching
              ? 'Clear the filter to see all $totalCount files.'
              : 'The counts above are switched off. Tap one to bring those '
                    'files back.',
          accentColor: service.accent,
          action: searching
              ? null
              : FilledButton.tonalIcon(
                  onPressed: () => setState(_hidden.clear),
                  icon: const Icon(
                    Symbols.visibility_rounded,
                    size: DesignTokens.sizeIcon,
                  ),
                  label: Text('Show all $totalCount files'),
                ),
        ),
      );
      return rows;
    }

    // An album's edition block sits above its first row, in "Needs you" when
    // it has a file there (the refused ones are), else in its matched group.
    final albumFiles = _albumFilesOf(state);
    final editionAlbums = <String>{};
    if (attention.isNotEmpty) {
      rows.addAll(_attentionRows(state, attention, albumFiles, editionAlbums));
    }
    final scopeLine = manualImportTargetScopeLine(state, service);
    if (scopeLine != null) {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            0,
            AppSpacing.gutter,
            AppSpacing.m,
          ),
          child: RowNote.info(text: scopeLine),
        ),
      );
    }
    if (ready.isNotEmpty || imported.isNotEmpty) {
      rows.addAll(
        _matchedRows(
          state,
          view,
          ready: ready,
          imported: imported,
          offScreenSelected: offScreen,
          albumFiles: albumFiles,
          editionAlbums: editionAlbums,
        ),
      );
    }
    if (other.isNotEmpty) {
      rows.add(
        SectionHeader(
          title: 'Other files',
          subtitle: _fileCount(
            other.length,
            'is not a kind ${service.title} imports',
            'are not a kind ${service.title} imports',
          ),
          showChevron: false,
        ),
      );
      for (final item in other) {
        rows.add(OtherFileRow(service: service, item: item));
      }
    }

    return rows;
  }

  List<Widget> _attentionRows(
    ManualImportFlowState state,
    List<ManualImportItem> attention,
    Map<String, List<ManualImportItem>> albumFiles,
    Set<String> editionAlbums,
  ) {
    final service = widget.service;
    final picked = state.fixSelectionItems
        .where((item) => attention.contains(item))
        .toList(growable: false);
    // Radarr needs only a movie id, so one identity legitimately covers several
    // files. Sonarr and Lidarr need per-file episodes and tracks, which is what
    // the bulk sheet maps, and what makes assigning "everything at once"
    // meaningless there unless the user picked the files.
    final canAssignTogether = picked.length >= 2;

    // No collapse of its own any more. A folder can hold hundreds of unmatched
    // files and scrolling past all of them is not a review, but that is exactly
    // what the "need a match" chip does now, with the count still on screen.
    // Two controls for one job is how a section came to be hideable in a place
    // that never said what it was hiding.
    return [
      SectionHeader.action(
        title: 'Needs you',
        subtitle: _fileCount(attention.length, 'needs a match', 'need a match'),
        trailing: canAssignTogether
            ? TextButton.icon(
                onPressed: () => showManualImportBulkFixSheet(
                  context: context,
                  service: service,
                  items: picked,
                ),
                icon: const Icon(
                  Symbols.auto_fix_high_rounded,
                  size: DesignTokens.sizeIconS,
                ),
                label: Text('Assign ${picked.length}'),
              )
            : const SizedBox.shrink(),
      ),
      if (picked.length == 1)
        _AssignHint(
          onClear: () =>
              ref.read(manualImportFlowProvider.notifier).clearFixSelection(),
        ),
      for (final item in attention) ...[
        ?_editionBlockFor(state, item, albumFiles, editionAlbums),
        AttentionFileRow(
          service: service,
          item: item,
          picked: state.fixSelectionPaths.contains(item.path),
          onPickedChanged: (value) => ref
              .read(manualImportFlowProvider.notifier)
              .toggleFixSelection(item, value),
          onFix: () => showManualImportFixSheet(
            context: context,
            service: service,
            item: item,
          ),
        ),
      ],
    ];
  }

  /// Lidarr's files by album, the ones the scan holds that can still be handed
  /// over, whatever the filter shows: an edition line names the whole album,
  /// not the rows the filter lets through.
  Map<String, List<ManualImportItem>> _albumFilesOf(
    ManualImportFlowState state,
  ) {
    final albumFiles = <String, List<ManualImportItem>>{};
    if (widget.service != ServiceKey.lidarr) return albumFiles;
    final blocked = state.blockedPaths;
    for (final item in state.items) {
      final key = manualImportAlbumKey(item);
      if (key == null ||
          item.isAlreadyImported ||
          blocked.contains(item.path)) {
        continue;
      }
      albumFiles.putIfAbsent(key, () => []).add(item);
    }
    return albumFiles;
  }

  /// The edition block of [item]'s album, the first time the album is drawn;
  /// null for every later file of it, and for every service but Lidarr.
  Widget? _editionBlockFor(
    ManualImportFlowState state,
    ManualImportItem item,
    Map<String, List<ManualImportItem>> albumFiles,
    Set<String> editionAlbums,
  ) {
    if (widget.service != ServiceKey.lidarr) return null;
    final key = manualImportAlbumKey(item);
    if (key == null || !editionAlbums.add(key)) return null;
    final check = state.editionCheck;
    return ManualImportEditionRows(
      service: widget.service,
      instanceId: state.instanceId.isEmpty ? null : state.instanceId,
      albumFiles: albumFiles[key] ?? const [],
      selectedPaths: state.selectedPaths,
      check: check?.albumKey == key ? check : null,
      chosenId: state.editionByAlbum[key],
      onCheck: (release) => ref
          .read(manualImportFlowProvider.notifier)
          .checkAlbumEdition(key, release),
      onCancelCheck: () =>
          ref.read(manualImportFlowProvider.notifier).cancelAlbumEdition(),
    );
  }

  /// Opens Track, then re-reads the folder on the way back.
  /// Stops the scan and goes back to Locate on the same folder. Nothing it
  /// would have answered reaches the screen, and no error is shown.
  void _cancelScan() {
    final notifier = ref.read(manualImportFlowProvider.notifier);
    final folder = ref.read(manualImportFlowProvider).selectedFolder;
    notifier.cancelScan();
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.pushReplacement(
      manualImportLocation(
        manualImportBrowsePath,
        widget.service,
        targetId: widget.targetId,
        folderPath: folder,
        instanceId: widget.instanceId,
      ),
    );
  }

  Future<void> _openTrack() async {
    await context.push(
      manualImportLocation(
        manualImportProgressPath,
        widget.service,
        targetId: widget.targetId,
      ),
    );
    if (!mounted) return;
    await ref.read(manualImportFlowProvider.notifier).refreshAfterImport();
  }

  /// The batch already handed to the service, and where to watch it.
  List<Widget> _inFlightRows(
    ManualImportCommandStatus command,
    List<ManualImportItem> inFlight,
  ) {
    final running = command.isActive;
    return [
      SectionHeader.action(
        title: running ? 'Importing now' : 'Sent to import',
        subtitle: _fileCount(
          inFlight.length,
          running
              ? 'is with ${widget.service.title}'
              : 'was sent to ${widget.service.title}',
          running
              ? 'are with ${widget.service.title}'
              : 'were sent to ${widget.service.title}',
        ),
        trailing: TextButton(
          // Same contract as the import button: coming back re-reads the
          // folder, so what the service did lands in the list.
          onPressed: _openTrack,
          child: const Text('View progress'),
        ),
      ),
      for (final item in inFlight)
        InFlightFileRow(service: widget.service, item: item, command: command),
    ];
  }

  /// Every file the service recognised, grouped by what it matched to.
  ///
  /// Ready files and already-imported ones share these groups on purpose. The
  /// imported ones used to sit in a collapsed section at the bottom of the
  /// screen, which answered "is it in the library?" only for someone who already
  /// suspected it was: the useful place for "S01E05 is already imported" is
  /// between S01E04 and S01E06, in the same group, in broadcast order, where
  /// the gap it explains actually is.
  List<Widget> _matchedRows(
    ManualImportFlowState state,
    _VisibleFiles view, {
    required List<ManualImportItem> ready,
    required List<ManualImportItem> imported,
    required int offScreenSelected,
    required Map<String, List<ManualImportItem>> albumFiles,
    required Set<String> editionAlbums,
  }) {
    final service = widget.service;

    // Group by matched media, alphabetically, each group in broadcast order.
    final groups = <String, List<ManualImportItem>>{};
    for (final item in [...ready, ...imported]) {
      groups
          .putIfAbsent(manualImportGroupTitle(service, item), () => [])
          .add(item);
    }
    final titles = groups.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    for (final title in titles) {
      groups[title]!.sort((a, b) => compareManualImportOrder(service, a, b));
    }

    final total = ready.length + imported.length;
    final multiDiscAlbums = manualImportMultiDiscAlbums(service, [
      ...ready,
      ...imported,
    ]);
    bool multiDiscOf(ManualImportItem item) {
      final key = manualImportAlbumKey(item);
      return key != null && multiDiscAlbums.contains(key);
    }

    final defaultExpanded =
        total <= _autoCollapseThreshold || titles.length == 1;
    final anyCollapsed = titles.any(
      (title) => !_isGroupExpanded(title, defaultExpanded: defaultExpanded),
    );

    // Deliberately the counts of what is *under this header*, not of the whole
    // scan. The header sits directly on top of these rows, so a fraction taken
    // from anywhere else is a fraction the user cannot check by counting.
    final readyTotal = ready.length;
    final importedTotal = imported.length;
    final reimportCount = view.selectedAmong(state, imported);
    final selectedReady = view.selectedAmong(state, ready);

    final rows = <Widget>[
      SectionHeader.action(
        title: 'Matched files',
        subtitle: [
          if (readyTotal > 0) '$selectedReady of $readyTotal selected',
          if (importedTotal > 0)
            reimportCount == 0
                ? '$importedTotal already in the library'
                : '$reimportCount of $importedTotal being re-imported',
          // Whatever the view is hiding is still going in the import, so it is
          // named here rather than left to be discovered on the Track screen.
          if (offScreenSelected > 0) '$offScreenSelected selected out of view',
        ].join(dotSeparator),
        trailing: titles.length > 1
            ? TextButton(
                onPressed: () => _setAllGroups(titles, expanded: anyCollapsed),
                child: Text(anyCollapsed ? 'Expand all' : 'Collapse all'),
              )
            : const SizedBox.shrink(),
      ),
    ];

    for (final title in titles) {
      final group = groups[title]!;
      // A single file needs no header: its own checkbox already is the group's,
      // and a header per row would double the chrome of a movie library where
      // every group is one file.
      final hasHeader = group.length > 1;
      // The group's select-all reaches its importable files only; an imported
      // file joins the batch by its own tick, never by a sweep.
      final groupReady = group
          .where((item) => !item.isAlreadyImported)
          .toList(growable: false);
      final selectedCount = groupReady
          .where((item) => state.selectedPaths.contains(item.path))
          .length;
      // Nor does a sample, as with Select all ready files: it is counted with
      // the group and ticked by hand.
      final groupSweep = groupReady
          .where((item) => !item.isSample)
          .toList(growable: false);
      final sweepSelected = groupSweep
          .where((item) => state.selectedPaths.contains(item.path))
          .length;
      final expanded =
          !hasHeader ||
          _isGroupExpanded(title, defaultExpanded: defaultExpanded);

      if (hasHeader) {
        rows.add(
          ReadyGroupHeader(
            service: service,
            title: title,
            total: groupReady.length,
            importedCount: group.length - groupReady.length,
            selectedCount: selectedCount,
            sweepTotal: groupSweep.length,
            sweepSelected: sweepSelected,
            expanded: expanded,
            onToggleExpanded: () => _toggleGroup(title, nowExpanded: !expanded),
            onSelectionChanged: (selected) => ref
                .read(manualImportFlowProvider.notifier)
                .setGroupSelected(groupSweep, selected),
          ),
        );
      }

      if (!expanded) continue;

      for (final item in group) {
        final edition = _editionBlockFor(
          state,
          item,
          albumFiles,
          editionAlbums,
        );
        if (edition != null) rows.add(edition);
        final selected = state.selectedPaths.contains(item.path);
        void toggle(bool value) =>
            ref.read(manualImportFlowProvider.notifier).toggleItem(item, value);
        void openOptions() =>
            showManualImportAdjustSheet(context, ref, service, item);

        rows.add(
          item.isAlreadyImported
              ? MatchedFileRow.imported(
                  service: service,
                  item: item,
                  groupTitle: title,
                  underGroupHeader: hasHeader,
                  selected: selected,
                  multiDisc: multiDiscOf(item),
                  // An imported file whose payload no longer carries a usable
                  // identity cannot be sent anywhere, so it keeps the row and
                  // loses the tick rather than offering an import that would
                  // fail at the service.
                  onSelectedChanged: item.isReimportableFor(service)
                      ? toggle
                      : null,
                  onOpenOptions: openOptions,
                )
              : MatchedFileRow.ready(
                  service: service,
                  item: item,
                  groupTitle: title,
                  underGroupHeader: hasHeader,
                  selected: selected,
                  multiDisc: multiDiscOf(item),
                  onSelectedChanged: toggle,
                  onOpenOptions: openOptions,
                ),
        );
      }
    }

    return rows;
  }

  String _fileCount(int count, String singular, String plural) =>
      count == 1 ? '$count file $singular' : '$count files $plural';
}

/// Narrows a large scan to the files the user came for.
class _FilterField extends StatelessWidget {
  final TextEditingController controller;
  final ServiceKey service;
  final int total;
  final ValueChanged<String> onChanged;

  const _FilterField({
    required this.controller,
    required this.service,
    required this.total,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.l,
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Filter $total files',
          prefixIcon: Icon(
            Symbols.search_rounded,
            size: DesignTokens.sizeIcon,
            color: colorScheme.onSurfaceVariant,
          ),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear filter',
                    icon: const Icon(
                      Symbols.close_rounded,
                      size: DesignTokens.sizeIcon,
                    ),
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

/// The outcome of the last batch, once its files have left the folder.
class _LastImportBanner extends StatelessWidget {
  final ServiceKey service;
  final ManualImportCommandStatus command;
  final int fileCount;
  final VoidCallback onView;

  const _LastImportBanner({
    required this.service,
    required this.command,
    required this.fileCount,
    required this.onView,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = manualImportCommandStatus(command);
    final tone = statusToneColor(theme.colorScheme, info.tone);
    final files = fileCount == 1 ? '1 file' : '$fileCount files';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.l,
      ),
      child: AppCard.filled(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.l,
          vertical: AppSpacing.m,
        ),
        backgroundColor: tone.withValues(alpha: 0.08),
        onTap: onView,
        semanticLabel: 'Last import: ${info.label}, $files',
        semanticHint: 'opens the import progress',
        excludeChildSemantics: true,
        child: Row(
          children: [
            Icon(
              command.isActive
                  ? Symbols.drive_file_move_rounded
                  : command.isFailure
                  ? Symbols.error_rounded
                  : Symbols.check_circle_rounded,
              size: DesignTokens.sizeIcon,
              color: tone,
            ),
            const SizedBox(width: AppSpacing.m),
            Expanded(
              child: Text(
                command.isActive
                    ? '$files handed to ${service.title}'
                    : command.isFailure
                    ? 'Last import failed\u00A0· $files'
                    : 'Imported $files',
                // Carries the handed-off file count, which climbs while the
                // command runs.
                style: theme.textTheme.bodySmall!
                    .weight(FontWeight.w600)
                    .tabular,
              ),
            ),
            Text(
              'View progress',
              style: theme.textTheme.labelMedium!
                  .weight(FontWeight.w600)
                  .copyWith(color: theme.colorScheme.primary),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a filter is hiding, and the shortcut to act on only what is left.
///
/// Without this the counts and the import button above and below a filtered
/// list describe the whole scan while the list describes a slice of it: true,
/// but easy to misread as "these are the files I am importing".
class _FilterStatus extends StatelessWidget {
  final int visibleCount;
  final int totalCount;
  final int readyCount;
  final VoidCallback? onSelectOnly;

  const _FilterStatus({
    required this.visibleCount,
    required this.totalCount,
    required this.readyCount,
    required this.onSelectOnly,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.l,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Showing $visibleCount of $totalCount files',
              // Both counts move as facet chips are toggled.
              style: theme.textTheme.bodySmall!.tabular.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (onSelectOnly != null && readyCount > 0)
            TextButton(
              onPressed: onSelectOnly,
              child: Text(
                readyCount == 1
                    ? 'Import only this'
                    : 'Import only these $readyCount',
              ),
            ),
        ],
      ),
    );
  }
}

/// Explains what a single tick is waiting for.
class _AssignHint extends StatelessWidget {
  final VoidCallback onClear;

  const _AssignHint({required this.onClear});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.l,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Tick another file of the same title to assign them together.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(onPressed: onClear, child: const Text('Clear')),
        ],
      ),
    );
  }
}

/// The scan is server-side and genuinely slow (minutes on big folders), so
/// the wait gets a legible shape: the message up front, skeleton rows below.
class _ScanningState extends StatelessWidget {
  final ServiceKey service;
  final ManualImportFlowState state;
  final VoidCallback onCancel;

  const _ScanningState({
    required this.service,
    required this.state,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final folder = state.selectedFolder;
    final folderName = folder == null
        ? 'this folder'
        : manualImportPathName(folder);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        ImportStationBar(service: service, activeIndex: 1),
        ImportReadingWait(
          sentence: manualImportScanSentence(folderName),
          note: manualImportScanNote(service),
          onCancel: onCancel,
        ),
        const SizedBox(height: AppSpacing.gutter),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: ExcludeSemantics(
            child: Column(
              children: [
                for (var index = 0; index < 6; index++) ...[
                  ShimmerPlaceholder.card(height: 72),
                  const SizedBox(height: AppSpacing.m),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The folder this scan came from, and the way back to choosing another.
class _ScannedFolderLine extends StatelessWidget {
  final ServiceKey service;
  final String? folder;
  final VoidCallback onChange;

  const _ScannedFolderLine({
    required this.service,
    required this.folder,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final path = folder;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.m,
        AppSpacing.m,
      ),
      // The same clamp, and the same reason, as the station bar directly above
      // it: a path and the action that changes it are one line of chrome that
      // cannot reflow, and at 2× the button alone was 70pt wider than the row.
      // The two strips now grow together instead of one shearing off the other.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: TextScaleMetrics.singleLineChromeMaxScaleFactor,
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Symbols.folder_rounded,
                size: DesignTokens.sizeIconXxs,
                color: ServiceTheme.onTint(
                  service.accent,
                  surface: colorScheme.surface,
                  tintAlpha: 0,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.m),
            Expanded(
              child: Text(
                // The scan cannot exist without a folder, but the screen can be
                // built for a moment before `start` has resolved one.
                path ?? '—',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium!
                    .weight(FontWeight.w600)
                    .copyWith(color: colorScheme.onSurfaceVariant),
              ),
            ),
            TextButton(
              onPressed: onChange,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                foregroundColor: ServiceTheme.onTint(
                  service.accent,
                  surface: colorScheme.surface,
                  tintAlpha: 0,
                ),
                textStyle: theme.textTheme.labelMedium!.weight(FontWeight.w600),
              ),
              child: const Text('Choose another folder'),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  final String error;

  const _InlineError({required this.error});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = statusToneColor(theme.colorScheme, StatusTone.error);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.l,
      ),
      child: AppCard.filled(
        backgroundColor: tone.withValues(alpha: 0.1),
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Semantics(
          container: true,
          liveRegion: true,
          child: Row(
            children: [
              Icon(
                Symbols.error_rounded,
                size: DesignTokens.sizeIconXs,
                color: tone,
              ),
              const SizedBox(width: AppSpacing.m),
              Expanded(
                child: Text(
                  error,
                  style: theme.textTheme.bodySmall!.weight(FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The blue line above the matched files when the flow was opened from a title
/// and the service matched some files to another one: those arrive unticked.
/// Null when there is no target, or when no file is for another title.
String? manualImportTargetScopeLine(
  ManualImportFlowState state,
  ServiceKey service,
) {
  final targetId = state.targetId;
  if (targetId == null || targetId <= 0) return null;
  final others = state.readyItems
      .where((item) => item.isMatchedToOtherTitle(service, targetId))
      .length;
  if (others == 0) return null;
  final onTarget = state.items
      .where((item) => item.matchedTitleId(service) == targetId)
      .length;
  if (onTarget > 0) {
    return others == 1
        ? '1 file is for another title, so we left it unticked.'
        : '$others files are for other titles, so we left them unticked.';
  }
  // Until the title is read the line still says what is true, without it.
  final subject = state.targetTitle ?? 'this title';
  return '${service.title} matched none of these files to $subject. '
      'A file you tick goes to the title on its row.';
}
