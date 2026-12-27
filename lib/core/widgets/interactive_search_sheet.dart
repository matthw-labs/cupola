import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/field_border.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/grab_error_utils.dart';
import 'package:cupola/core/utils/release_utils.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/release_list_widgets.dart';

// Re-export ReleaseSortType for backwards compatibility
export 'package:cupola/core/utils/release_utils.dart' show ReleaseSortType;

/// Signals that a grab callback deliberately did **not** grab.
///
/// The sheet infers "the release was grabbed" from "the callback returned
/// without throwing", and closes under a green *Download started* on that
/// inference. It is right for a callback that only ever grabs, and wrong for one
/// that may decide not to: the release-search sheet asks *"Search again for this
/// release?"* once the service has dropped the release list, and both of that
/// prompt's non-grab outcomes (cancelling it, or accepting and starting a fresh
/// search) return normally. Cancelling used to close the sheet and claim a
/// download had started.
///
/// It rides the error channel because that is where "no grab happened" already
/// lives: the callback's return type is `Future<void>`, so a throw is the only
/// thing it can say. Unlike a real failure it is silent: the row stops
/// spinning, the sheet stays open, and no snackbar is shown, because a caller
/// that abandons a grab has just shown the user why.
class ReleaseGrabAbandoned implements Exception {
  const ReleaseGrabAbandoned();

  @override
  String toString() => 'ReleaseGrabAbandoned';
}

/// A reusable bottom sheet for displaying and selecting releases (Interactive Search).
class InteractiveSearchSheet extends StatefulWidget {
  final List<dynamic> releases;
  final String title;

  /// Grabs the release. Returning normally means it was grabbed: the sheet
  /// closes and reports a started download on exactly that. A callback that can
  /// decide *not* to grab must say so by throwing [ReleaseGrabAbandoned];
  /// anything else it throws is reported as a failure.
  final Future<void> Function(String guid, int indexerId) onGrabRelease;

  final ScrollController scrollController;

  /// How long the list can still be grabbed from, said at the end of the
  /// count line: `29 min`. Null where the service keeps no such window.
  final String? grabWindow;

  /// The \*Arr that searched, named where the sheet says what it would take:
  /// `Radarr would take none of these`.
  final String? serviceName;

  const InteractiveSearchSheet({
    super.key,
    required this.releases,
    required this.title,
    required this.onGrabRelease,
    required this.scrollController,
    this.grabWindow,
    this.serviceName,
  });

  @override
  State<InteractiveSearchSheet> createState() => _InteractiveSearchSheetState();
}

/// Everything [filterAndSortReleases] reads besides the release list itself,
/// used to decide whether a rebuild can reuse the previous result.
typedef _ReleaseFilterKey = ({
  ReleaseSortType sortType,
  bool sortAscending,
  bool approvedOnly,
  String? indexer,
  ReleaseProtocol? protocol,
  String? rejection,
  String query,
});

class _InteractiveSearchSheetState extends State<InteractiveSearchSheet> {
  final TextEditingController _searchController = TextEditingController();

  ReleaseSortType _sortType = ReleaseSortType.score;
  bool _sortAscending = false;
  bool _approvedOnly = false;
  String? _selectedIndexer;
  ReleaseProtocol? _selectedProtocol;

  /// The kind of refusal the list is narrowed to ([releaseRejectionKey]).
  String? _rejectionKey;
  String _query = '';

  /// GUID of the release currently being grabbed, if any.
  String? _grabbingGuid;

  /// Facets that depend on [InteractiveSearchSheet.releases] alone.
  ///
  /// The filter field is undebounced, so every keystroke rebuilds this sheet,
  /// and a Prowlarr fan-out routinely returns a couple of thousand releases.
  /// None of these three can change while the list does not, so they are
  /// derived once per list rather than three more O(n) passes per character.
  late List<ReleaseProtocol> _protocols;
  late Set<String> _indexers;
  late int _approvedCount;
  late List<ReleaseRejectionGroup> _rejectionGroups;

  /// Memoised [filterAndSortReleases] result and the inputs it was computed
  /// from. A rebuild that changed none of them (a grab starting or finishing)
  /// reuses it instead of re-filtering and re-sorting the whole list.
  _ReleaseFilterKey? _filterKey;
  List<dynamic>? _filtered;

  @override
  void initState() {
    super.initState();
    _deriveReleaseFacets();
  }

  @override
  void didUpdateWidget(InteractiveSearchSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.releases, widget.releases)) {
      _deriveReleaseFacets();
      _filtered = null;
      _filterKey = null;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _deriveReleaseFacets() {
    _protocols = extractAvailableProtocols(widget.releases);
    _indexers = extractAvailableIndexers(widget.releases);
    _approvedCount = countApprovedReleases(widget.releases);
    _rejectionGroups = groupRejectionReasons(widget.releases);
  }

  /// Whether the reasons lead the list: only when the \*Arr would take none
  /// of it, the one case where every row would say the same kind of no.
  bool get _showsRejections =>
      _approvedCount == 0 && _rejectionGroups.isNotEmpty;

  bool get _hasActiveFilters =>
      _approvedOnly ||
      _selectedIndexer != null ||
      _selectedProtocol != null ||
      _rejectionKey != null ||
      _query.trim().isNotEmpty;

  /// Returns filtered and sorted releases using the pure function.
  List<dynamic> get _filteredAndSortedReleases {
    final key = (
      sortType: _sortType,
      sortAscending: _sortAscending,
      approvedOnly: _approvedOnly,
      indexer: _selectedIndexer,
      protocol: _selectedProtocol,
      rejection: _rejectionKey,
      query: _query,
    );
    final cached = _filtered;
    if (cached != null && key == _filterKey) return cached;

    final result = filterAndSortReleases(
      widget.releases,
      sortType: _sortType,
      sortAscending: _sortAscending,
      hideRejected: _approvedOnly,
      selectedIndexer: _selectedIndexer,
      selectedProtocol: _selectedProtocol,
      rejectionKey: _rejectionKey,
      query: _query,
    );
    _filterKey = key;
    _filtered = result;
    return result;
  }

  void _clearFilters() {
    HapticFeedback.selectionClick();
    _searchController.clear();
    setState(() {
      _approvedOnly = false;
      _selectedIndexer = null;
      _selectedProtocol = null;
      _rejectionKey = null;
      _query = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredAndSortedReleases;

    return Column(
      children: [
        _ReleaseToolbar(
          searchController: _searchController,
          onQueryChanged: (value) => setState(() => _query = value),
          sortType: _sortType,
          sortAscending: _sortAscending,
          onSortChanged: (type) => setState(() {
            // Re-selecting the active sort flips its direction: one gesture
            // for both "sort by" and "which way".
            if (type == _sortType) {
              _sortAscending = !_sortAscending;
            } else {
              _sortType = type;
              _sortAscending = false;
            }
          }),
          onDirectionToggled: () =>
              setState(() => _sortAscending = !_sortAscending),
          approvedOnly: _approvedOnly,
          onApprovedOnlyChanged: (value) =>
              setState(() => _approvedOnly = value),
          protocols: _protocols,
          selectedProtocol: _selectedProtocol,
          onProtocolChanged: (protocol) =>
              setState(() => _selectedProtocol = protocol),
          indexers: _indexers,
          selectedIndexer: _selectedIndexer,
          onIndexerChanged: (indexer) =>
              setState(() => _selectedIndexer = indexer),
          shownCount: filtered.length,
          totalCount: widget.releases.length,
          approvedCount: _approvedCount,
          grabWindow: widget.grabWindow,
          hasActiveFilters: _hasActiveFilters,
          onClearFilters: _clearFilters,
        ),
        Expanded(
          child: filtered.isEmpty
              ? _EmptyReleases(
                  hasActiveFilters: _hasActiveFilters,
                  onClearFilters: _clearFilters,
                  scrollController: widget.scrollController,
                )
              : ListView.builder(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.only(
                    top: AppSpacing.m,
                    bottom: AppSpacing.x2l,
                  ),
                  itemCount: filtered.length + (_showsRejections ? 1 : 0),
                  itemBuilder: (context, at) {
                    if (_showsRejections && at == 0) {
                      return _RejectionSummary(
                        service: widget.serviceName,
                        groups: _rejectionGroups,
                        selected: _rejectionKey,
                        onSelected: (key) {
                          HapticFeedback.selectionClick();
                          setState(() => _rejectionKey = key);
                        },
                      );
                    }
                    final index = _showsRejections ? at - 1 : at;
                    final release = filtered[index];
                    final isGrabbing =
                        _grabbingGuid != null &&
                        _grabbingGuid == release['guid'];
                    return ReleaseListItem(
                      // guid is indexer-supplied and not guaranteed unique;
                      // two identical ones threw "Duplicate keys found" and
                      // blanked the list. Pairing it with the index keeps keys
                      // unique and stops a guid-less row inheriting another's
                      // expanded state when a filter shifts the indices.
                      key: ValueKey('${release['guid'] ?? ''}#$index'),
                      release: release,
                      isGrabbing: isGrabbing,
                      showProtocol: _protocols.length > 1,
                      // One grab at a time: only the busy row used to show a
                      // spinner, so a second tap elsewhere overwrote
                      // `_grabbingGuid`, the first row's spinner vanished while
                      // its request was still in flight, and whichever finished
                      // first popped the sheet.
                      onGrab: _grabbingGuid != null
                          ? null
                          : () => _handleGrab(context, release),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Grabs one release.
  ///
  /// [rowContext] is the list row's element, and it is deliberately *not* what
  /// the outcome is reported through. The toolbar stays live during a grab, so
  /// a filter or query that empties the list mid-flight swaps the `ListView`
  /// for `_EmptyReleases` and deactivates that row, while the request, and the
  /// sheet, carry on. Reporting through it meant a **successful** grab silently
  /// skipped both the pop and the confirmation and simply re-armed every button:
  /// the download had started, nothing on screen said so, and tapping the same
  /// row again grabbed it twice. So the row's context is used only for the
  /// confirmation dialog it belongs to; everything after the await goes through
  /// the sheet's own, which is alive exactly while [mounted] is true.
  Future<void> _handleGrab(BuildContext rowContext, dynamic release) async {
    final guid = release['guid'] as String?;
    final indexerId = release['indexerId'] as int?;
    final releaseTitle = release['title'] as String? ?? 'Release';

    if (guid == null || indexerId == null) {
      if (mounted) {
        SnackBarHelper.error(context, 'Invalid release data');
      }
      return;
    }

    final rejections = releaseRejectionReasons(release);
    final result = await showAppConfirmDialog(
      context: rowContext,
      title: rejections.isEmpty ? 'Grab release' : 'Grab rejected release',
      message: rejections.isEmpty
          ? 'Download "$releaseTitle"?'
          : 'This release was rejected:\n\n'
                '${rejections.map((r) => '• $r').join('\n')}\n\n'
                'Download "$releaseTitle" anyway?',
      confirmLabel: 'Download release',
      enterConfirms: true,
      cancelLabel: 'Cancel',
    );

    if (!result.confirmed || !mounted) return;

    HapticFeedback.mediumImpact();
    setState(() => _grabbingGuid = guid);

    try {
      await widget.onGrabRelease(guid, indexerId);
      if (!mounted) return;
      // The one snackbar in the app that stays on `ScaffoldMessenger` rather
      // than going through `SnackBarHelper`: it is shown *after* the pop that
      // takes this element out of the tree, so the messenger is resolved while
      // `context` is still valid and the helper's own `Theme.of(context)` would
      // not be. It is the theme's toast, like every other: a grab starting is
      // not a state with a tone, and the primary ink it used to be painted in
      // is the toast's own label colour in the dark room: white on white.
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('Download started')));
    } on ReleaseGrabAbandoned {
      // No grab, and the caller has already said why. Re-arm the list and stay.
      if (mounted) setState(() => _grabbingGuid = null);
    } catch (e) {
      if (!mounted) return;
      // Re-armed rather than popped: the sheet is where the user retries, and
      // the failure has to be reported even when the row it started from is
      // gone: the busy state is the State's, not the row's.
      setState(() => _grabbingGuid = null);
      SnackBarHelper.error(
        context,
        translateGrabError(e),
        cause: e,
        duration: const Duration(seconds: 5),
      );
    }
  }
}

/// Pinned search + sort + filter controls above the release list.
class _ReleaseToolbar extends StatelessWidget {
  final TextEditingController searchController;
  final ValueChanged<String> onQueryChanged;
  final ReleaseSortType sortType;
  final bool sortAscending;
  final ValueChanged<ReleaseSortType> onSortChanged;
  final VoidCallback onDirectionToggled;
  final bool approvedOnly;
  final ValueChanged<bool> onApprovedOnlyChanged;
  final List<ReleaseProtocol> protocols;
  final ReleaseProtocol? selectedProtocol;
  final ValueChanged<ReleaseProtocol?> onProtocolChanged;
  final Set<String> indexers;
  final String? selectedIndexer;
  final ValueChanged<String?> onIndexerChanged;
  final int shownCount;
  final int totalCount;
  final int approvedCount;
  final String? grabWindow;
  final bool hasActiveFilters;
  final VoidCallback onClearFilters;

  const _ReleaseToolbar({
    required this.searchController,
    required this.onQueryChanged,
    required this.sortType,
    required this.sortAscending,
    required this.onSortChanged,
    required this.onDirectionToggled,
    required this.approvedOnly,
    required this.onApprovedOnlyChanged,
    required this.protocols,
    required this.selectedProtocol,
    required this.onProtocolChanged,
    required this.indexers,
    required this.selectedIndexer,
    required this.onIndexerChanged,
    required this.shownCount,
    required this.totalCount,
    required this.approvedCount,
    required this.grabWindow,
    required this.hasActiveFilters,
    required this.onClearFilters,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: TextField(
            controller: searchController,
            onChanged: onQueryChanged,
            textInputAction: TextInputAction.search,
            style: theme.textTheme.bodyMedium,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Filter releases',
              prefixIcon: const Icon(
                Symbols.search_rounded,
                size: DesignTokens.sizeIcon,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 40,
              ),
              suffixIcon: searchController.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(
                        Symbols.close_rounded,
                        size: DesignTokens.sizeIcon,
                      ),
                      tooltip: 'Clear filter',
                      onPressed: () {
                        searchController.clear();
                        onQueryChanged('');
                      },
                    ),
              filled: true,
              fillColor: colorScheme.surfaceContainerHigh,
              contentPadding: const EdgeInsets.symmetric(
                vertical: AppSpacing.l,
              ),
              border: FieldBorder(
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.borderRadiusControl,
                ),
                borderSide: BorderSide.none,
              ),
              enabledBorder: FieldBorder(
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.borderRadiusControl,
                ),
                borderSide: BorderSide.none,
              ),
              focusedBorder: FieldBorder(
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.borderRadiusControl,
                ),
                borderSide: BorderSide(color: colorScheme.primary),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        _FilterChipRow(
          children: [
            _SortChip(
              sortType: sortType,
              ascending: sortAscending,
              onSelected: onSortChanged,
              onDirectionToggled: onDirectionToggled,
            ),
            const SizedBox(width: AppSpacing.m),
            FilterChip(
              label: const Text('Approved only'),
              selected: approvedOnly,
              showCheckmark: false,
              avatar: Icon(
                approvedOnly
                    ? Symbols.verified_rounded
                    : Symbols.filter_alt_rounded,
                fill: approvedOnly ? 1 : 0,
                size: DesignTokens.sizeIconS,
              ),
              onSelected: (value) {
                HapticFeedback.selectionClick();
                onApprovedOnlyChanged(value);
              },
            ),
            if (protocols.length > 1)
              for (final protocol in protocols) ...[
                const SizedBox(width: AppSpacing.m),
                FilterChip(
                  label: Text(protocol.label),
                  selected: selectedProtocol == protocol,
                  showCheckmark: false,
                  avatar: Icon(protocol.icon, size: DesignTokens.sizeIconS),
                  onSelected: (selected) {
                    HapticFeedback.selectionClick();
                    onProtocolChanged(selected ? protocol : null);
                  },
                ),
              ],
            if (indexers.length > 1) ...[
              const SizedBox(width: AppSpacing.m),
              _IndexerChip(
                indexers: indexers,
                selected: selectedIndexer,
                onChanged: onIndexerChanged,
              ),
            ],
            const SizedBox(width: AppSpacing.x3l),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.m,
            AppSpacing.gutter,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _summary(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (hasActiveFilters)
                TextButton.icon(
                  onPressed: onClearFilters,
                  icon: const Icon(
                    Symbols.filter_alt_off_rounded,
                    size: DesignTokens.sizeIconS,
                  ),
                  label: const Text('Clear'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.m,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _summary() {
    final buffer = StringBuffer();
    if (shownCount == totalCount) {
      buffer.write('$totalCount release${totalCount == 1 ? '' : 's'}');
    } else {
      buffer.write('$shownCount of $totalCount releases');
    }
    buffer.write('\u00A0· $approvedCount approved');
    if (grabWindow case final window?) {
      buffer.write('\u00A0· grab within $window');
    }
    return buffer.toString();
  }
}

/// The sideways chip row under the filter field.
///
/// The row scrolls sideways past the sheet's edge; the fade at its right edge
/// says so, where a chip cut at the edge (`All inde`) read as a broken label.
/// Scrolled to its end there is nothing more to the right, so the fade goes:
/// a fixed mask would keep the last chip dimmed and still promise more.
class _FilterChipRow extends StatefulWidget {
  const _FilterChipRow({required this.children});

  final List<Widget> children;

  @override
  State<_FilterChipRow> createState() => _FilterChipRowState();
}

class _FilterChipRowState extends State<_FilterChipRow> {
  final ScrollController _controller = ScrollController();
  bool _atEnd = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_readEnd);
    // A row that never overflows: no scroll ever fires the listener, so ask
    // once laid out whether the end is already here.
    WidgetsBinding.instance.addPostFrameCallback((_) => _readEnd());
  }

  void _readEnd() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    final atEnd = position.pixels >= position.maxScrollExtent - 0.5;
    if (atEnd == _atEnd) return;
    setState(() => _atEnd = atEnd);
  }

  @override
  void dispose() {
    _controller.removeListener(_readEnd);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => LinearGradient(
          colors: _atEnd
              ? const [Colors.black, Colors.black]
              : const [Colors.black, Colors.black, Colors.transparent],
          stops: _atEnd ? null : const [0, 0.86, 1],
        ).createShader(bounds),
        child: ListView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          children: widget.children,
        ),
      ),
    );
  }
}

/// Sort selector: the chip opens the field menu, the trailing arrow flips
/// the direction without leaving the sheet.
class _SortChip extends StatelessWidget {
  final ReleaseSortType sortType;
  final bool ascending;
  final ValueChanged<ReleaseSortType> onSelected;
  final VoidCallback onDirectionToggled;

  const _SortChip({
    required this.sortType,
    required this.ascending,
    required this.onSelected,
    required this.onDirectionToggled,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final directionIcon = ascending
        ? Symbols.arrow_upward_rounded
        : Symbols.arrow_downward_rounded;

    return PopupMenuButton<ReleaseSortType>(
      initialValue: sortType,
      tooltip: 'Sort releases',
      onSelected: (type) {
        HapticFeedback.selectionClick();
        onSelected(type);
      },
      itemBuilder: (context) => ReleaseSortType.values.map((type) {
        final isActive = type == sortType;
        return PopupMenuItem(
          value: type,
          child: Row(
            children: [
              Icon(type.icon, size: DesignTokens.sizeIcon),
              const SizedBox(width: AppSpacing.m),
              Text(type.label),
              if (isActive) ...[
                const Spacer(),
                Icon(
                  directionIcon,
                  size: DesignTokens.sizeIcon,
                  color: colorScheme.primary,
                ),
              ],
            ],
          ),
        );
      }).toList(),
      // The chip body is the popup anchor; the trailing arrow is its own tap
      // target so flipping the direction never opens the menu.
      child: _ChipShell(
        icon: sortType.icon,
        label: sortType.label,
        trailing: _ChipTrailing(
          icon: directionIcon,
          tooltip: ascending ? 'Ascending' : 'Descending',
          onTap: () {
            HapticFeedback.selectionClick();
            onDirectionToggled();
          },
        ),
      ),
    );
  }
}

/// Pill used as the anchor for the sort and indexer popup menus.
///
/// Mirrors [FilterChip]'s metrics so the toolbar reads as one row of chips,
/// while allowing an independently tappable trailing affordance.
class _ChipShell extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget? trailing;
  final bool selected;

  const _ChipShell({
    required this.icon,
    required this.label,
    this.trailing,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final room = CupolaRoom.of(context);
    // FilterChip's own look (the theme's chip): the sort and the indexer
    // read as chips of the same row, not as a bare label beside a pill.
    final foreground = selected ? colorScheme.onPrimary : colorScheme.onSurface;

    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
      decoration: ShapeDecoration(
        color: selected ? colorScheme.primary : room.fillQuiet,
        shape: StadiumBorder(
          side: selected ? BorderSide.none : BorderSide(color: room.edge),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: DesignTokens.sizeIconS, color: foreground),
          const SizedBox(width: AppSpacing.m),
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(color: foreground),
          ),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.xs),
            IconTheme.merge(
              data: IconThemeData(color: foreground),
              child: trailing!,
            ),
          ],
        ],
      ),
    );
  }
}

/// Independently tappable icon at the end of a [_ChipShell].
class _ChipTrailing extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _ChipTrailing({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 16,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xs),
          child: Icon(icon, size: DesignTokens.sizeIconS),
        ),
      ),
    );
  }
}

/// Popup chip listing every indexer that returned results.
class _IndexerChip extends StatelessWidget {
  final Set<String> indexers;
  final String? selected;
  final ValueChanged<String?> onChanged;

  const _IndexerChip({
    required this.indexers,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return PopupMenuButton<String?>(
      initialValue: selected,
      tooltip: 'Filter by indexer',
      onSelected: (indexer) {
        HapticFeedback.selectionClick();
        onChanged(indexer);
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: null,
          child: Row(
            children: [
              const Icon(
                Symbols.all_inclusive_rounded,
                size: DesignTokens.sizeIcon,
              ),
              const SizedBox(width: AppSpacing.m),
              const Text('All indexers'),
              if (selected == null) ...[
                const Spacer(),
                Icon(
                  Symbols.check_rounded,
                  size: DesignTokens.sizeIcon,
                  color: colorScheme.primary,
                ),
              ],
            ],
          ),
        ),
        const PopupMenuDivider(),
        ...indexers.map(
          (indexer) => PopupMenuItem(
            value: indexer,
            child: Row(
              children: [
                const Icon(Symbols.dns_rounded, size: DesignTokens.sizeIcon),
                const SizedBox(width: AppSpacing.m),
                Flexible(child: Text(indexer)),
                if (indexer == selected) ...[
                  const SizedBox(width: AppSpacing.m),
                  Icon(
                    Symbols.check_rounded,
                    size: DesignTokens.sizeIcon,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
      child: _ChipShell(
        icon: Symbols.dns_rounded,
        label: selected ?? 'All indexers',
        selected: selected != null,
        trailing: selected == null
            ? null
            : _ChipTrailing(
                icon: Symbols.close_rounded,
                tooltip: 'Clear indexer filter',
                onTap: () {
                  HapticFeedback.selectionClick();
                  onChanged(null);
                },
              ),
      ),
    );
  }
}

/// What leads the list when the \*Arr would take none of it: that, once, and
/// the kinds of refusal with how many releases each, the most common first.
/// A kind narrows the list to its releases; tapped again it lets go. Three
/// kinds show, the rest behind `n other reasons`.
class _RejectionSummary extends StatefulWidget {
  const _RejectionSummary({
    required this.service,
    required this.groups,
    required this.selected,
    required this.onSelected,
  });

  final String? service;
  final List<ReleaseRejectionGroup> groups;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  State<_RejectionSummary> createState() => _RejectionSummaryState();
}

class _RejectionSummaryState extends State<_RejectionSummary> {
  static const _shown = 3;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final groups = widget.groups;
    final folded = !_all && groups.length > _shown + 1;
    final visible = folded ? groups.take(_shown) : groups;
    final rest = groups.length - _shown;
    final service = widget.service;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xs,
        AppSpacing.gutter,
        AppSpacing.m,
      ),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: room.raised,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(AppRadius.group),
            side: BorderSide(color: room.hair),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.slabY,
            AppSpacing.xs,
            AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  right: AppSpacing.l,
                  bottom: AppSpacing.s,
                ),
                child: Text(
                  service == null
                      ? 'None of these fit the profile'
                      : '$service would take none of these',
                  style: AppType.row.copyWith(color: room.ink),
                ),
              ),
              for (final group in visible)
                _ReasonRow(
                  label: group.label,
                  count: group.count,
                  selected: group.key == widget.selected,
                  onTap: () => widget.onSelected(
                    group.key == widget.selected ? null : group.key,
                  ),
                ),
              if (folded)
                _ReasonRow(
                  label: '$rest other reasons',
                  count: null,
                  selected: false,
                  onTap: () => setState(() => _all = true),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;

  /// Null for the row that unfolds the rest.
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return Semantics(
      button: true,
      selected: count == null ? null : selected,
      label: count == null ? label : '$label, $count releases',
      hint: count == null
          ? null
          : selected
          ? 'Show every release'
          : 'Show only these',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.only(right: AppSpacing.l),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: room.hair)),
          ),
          child: Row(
            children: [
              Icon(
                count == null
                    ? Symbols.expand_more_rounded
                    : selected
                    ? Symbols.check_rounded
                    : Symbols.block_rounded,
                size: DesignTokens.sizeIcon,
                color: selected ? room.ink : room.inkTertiary,
              ),
              const SizedBox(width: AppSpacing.row),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.row),
                  child: Text(
                    label,
                    style: AppType.body.copyWith(
                      color: count == null ? room.inkSecondary : room.ink,
                    ),
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: AppSpacing.m),
                Text(
                  '$count',
                  style: AppType.label.tabular.copyWith(
                    color: room.inkSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Empty state for "no results" and "filtered everything out".
///
/// A scrollable, not a `Center`: every branch of a sheet body has to be attached
/// to the controller [AppBottomSheet.showScrollable] hands in, or the sheet
/// stops answering drag-to-resize and flick-to-close the moment a filter empties
/// the list: the same rule `music_albums_list.dart` states for its own loading
/// and error branches.
class _EmptyReleases extends StatelessWidget {
  final bool hasActiveFilters;
  final VoidCallback onClearFilters;
  final ScrollController scrollController;

  const _EmptyReleases({
    required this.hasActiveFilters,
    required this.onClearFilters,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: scrollController,
      // Clamped: a drag that grows the sheet to its top hands what is left of
      // it to this list, and a bouncing list shorter than the sheet kept that
      // overscroll, its glyph scrolled away and its title under the count
      // line (21/10). Still always scrollable, so the drag reaches the sheet.
      physics: const AlwaysScrollableScrollPhysics(
        parent: ClampingScrollPhysics(),
      ),
      padding: const EdgeInsets.all(AppSpacing.x2l),
      children: [
        hasActiveFilters
            ? AppEmptyState.compact(
                icon: Symbols.filter_alt_off_rounded,
                title: 'No releases match filters',
                message: 'Loosen the filters to see the rest of the results.',
                action: TextButton(
                  onPressed: onClearFilters,
                  child: const Text('Clear filters'),
                ),
              )
            : const AppEmptyState.compact(
                icon: Symbols.search_off_rounded,
                title: 'No releases found',
                message:
                    'No indexer returned a result for this search. Search '
                    'again later, or check your indexer settings.',
              ),
      ],
    );
  }
}
