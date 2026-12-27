import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/cupola_back_button.dart';
import 'package:cupola/core/widgets/failure_remedy.dart';
import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/import/domain/blocked_import.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/import/presentation/manual_import_routes.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

extension ManualImportServiceCopy on ServiceKey {
  String get manualImportSubLabel {
    return switch (this) {
      ServiceKey.radarr => 'Movies',
      ServiceKey.sonarr => 'Series',
      ServiceKey.lidarr => 'Music',
      ServiceKey.readarr => 'Books',
      _ => 'Requests',
    };
  }

  String get manualImportSubtitle {
    return switch (this) {
      ServiceKey.radarr => 'Manual import movies',
      ServiceKey.sonarr => 'Manual import series',
      ServiceKey.lidarr => 'Manual import music',
      ServiceKey.readarr => 'Manual import books',
      _ => 'Manual import requests',
    };
  }
}

/// The shared scaffold for the three import stations: ambient room tinted by
/// the owning service, the flow's name in the page with the station under it,
/// and an optional pinned bottom bar for the station's primary action.
class ManualImportFrame extends StatelessWidget {
  final ServiceKey service;
  final String title;
  final String subtitle;
  final Widget child;
  final Widget? bottomBar;
  final List<Widget>? actions;

  const ManualImportFrame({
    super.key,
    required this.service,
    required this.title,
    required this.subtitle,
    required this.child,
    this.bottomBar,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return AmbientScaffold(
      accent: service.accent,
      appBar: GlassAppBar.inPage(
        pageTitle: title,
        leading: Semantics(
          button: true,
          label: MaterialLocalizations.of(context).backButtonTooltip,
          hint: 'Return to the previous screen',
          onTap: () => context.pop(),
          child: ExcludeSemantics(
            child: CupolaBackButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: () => context.pop(),
            ),
          ),
        ),
        actions: actions,
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The flow's name, and under it which part of it this is.
            PageTitle(
              title,
              summary: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // Track passes a submitted-file count through this slot; the
                // other two stations pass digitless copy, which tabular
                // figures leave untouched.
                style: AppType.meta.tabular,
              ),
            ),
            Expanded(child: child),
            ?bottomBar,
          ],
        ),
      ),
    );
  }
}

/// The one title all three stations carry.
///
/// Sentence case, and the same string on Locate, Review and Track: the flow has
/// one name, and the station bar underneath says which part of it you are in.
/// Three separate Title Case titles made a single task read as three
/// destinations: in the app bar, and in a browser's back list.
const manualImportTitle = 'Manual import';

/// The names of the three import stations, in order.
///
/// Station 3 is **Track**, not Import: the button beside it already says
/// "Import N files", so a station called Import would name the same act twice
/// and leave the page where the files are already moving without a name of its
/// own.
const manualImportStations = ['Locate', 'Review', 'Track'];

/// A compact "where am I" strip for a multi-step flow.
///
/// One pill per station: the active one takes the service accent as a soft
/// tint (the same selected-affordance vocabulary as the nav pill), finished
/// ones get a small check, upcoming ones recede. Spoken as a single node:
/// "Step 2 of 3: Review", because three pills and two connectors are one fact.
class ImportStationBar extends StatelessWidget {
  final ServiceKey service;
  final List<String> stations;
  final int activeIndex;

  const ImportStationBar({
    super.key,
    required this.service,
    required this.activeIndex,
    this.stations = manualImportStations,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final accent = service.accent;
    final activeLabelColor = ServiceTheme.onTint(
      accent,
      surface: colorScheme.surface,
      tintAlpha: 0.14,
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          'Step ${activeIndex + 1} of ${stations.length}: '
          '${stations[activeIndex]}',
      // Compact chrome that must stay one line, so it follows the reading size
      // only to 1.3×, the same clamp DESIGN.md pins on the floating nav bar,
      // and for the same reason: three pills and two connectors cannot reflow.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: TextScaleMetrics.singleLineChromeMaxScaleFactor,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.xs,
            AppSpacing.gutter,
            AppSpacing.gutter,
          ),
          child: Row(
            children: [
              for (var index = 0; index < stations.length; index++) ...[
                if (index > 0)
                  // Fixed, not Expanded: a flexible connector competes with the
                  // pills for the same flex space, which squeezed "Locate" down
                  // to "Lo…" at the default reading size.
                  Container(
                    width: AppSpacing.gutter,
                    height: 2,
                    margin: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.m,
                    ),
                    decoration: ShapeDecoration(
                      color: index <= activeIndex
                          ? accent.withValues(alpha: 0.45)
                          : colorScheme.outlineVariant,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: AppRadius.borderRadiusPill,
                      ),
                    ),
                  ),
                Flexible(
                  // Loose: the pill takes its natural width and only gives way
                  // when the row genuinely runs out of room.
                  fit: FlexFit.loose,
                  child: AnimatedContainer(
                    duration: AppAnimation.durationSm,
                    curve: AppAnimation.emphasizedCurve,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.l,
                      vertical: AppSpacing.s,
                    ),
                    decoration: ShapeDecoration(
                      color: index == activeIndex
                          ? accent.withValues(alpha: 0.14)
                          : Colors.transparent,
                      shape: RoundedSuperellipseBorder(
                        borderRadius: AppRadius.borderRadiusPill,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // A check once the station is behind you, its number
                        // until then. Without the number the bar said where you
                        // were but not how far in: three equal words, and no
                        // way to tell "Review" the second of three from
                        // "Review" the last thing left to do.
                        if (index < activeIndex) ...[
                          Icon(
                            Symbols.check_rounded,
                            size: DesignTokens.sizeIconXxs,
                            color: ServiceTheme.onTint(
                              accent,
                              surface: colorScheme.surface,
                              tintAlpha: 0.14,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ] else ...[
                          Text(
                            '${index + 1}',
                            style: theme.textTheme.labelMedium!
                                .weight(FontWeight.w600)
                                .tabular
                                .copyWith(
                                  color: index == activeIndex
                                      ? activeLabelColor
                                      : colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        // Ellipsises past the clamp rather than clipping.
                        Flexible(
                          child: Text(
                            stations[index],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium!
                                .weight(
                                  index == activeIndex
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                )
                                .copyWith(
                                  color: index == activeIndex
                                      ? activeLabelColor
                                      : colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ],
                    ),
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

/// The current folder path as tappable segments.
class ImportBreadcrumb extends StatelessWidget {
  final ServiceKey service;
  final String? path;
  final ValueChanged<String>? onSegmentTap;
  final List<String>? segments;

  const ImportBreadcrumb({
    super.key,
    required this.service,
    this.path,
    this.onSegmentTap,
    this.segments,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final pathSegments = segments ?? _segmentsFor(path ?? '');
    final isRoot = path == '/' || pathSegments.isEmpty;

    return _ScrollsToEnd(
      anchor: pathSegments.join('/'),
      builder: (controller) => SingleChildScrollView(
        controller: controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.l,
          0,
          AppSpacing.gutter,
          AppSpacing.m,
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Root folder',
              onPressed: onSegmentTap == null ? null : () => onSegmentTap!('/'),
              icon: Icon(
                Symbols.home_rounded,
                size: DesignTokens.sizeIcon,
                color: isRoot
                    ? colorScheme.onSurface
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            for (var index = 0; index < pathSegments.length; index++) ...[
              ExcludeSemantics(
                child: Icon(
                  Symbols.chevron_right_rounded,
                  size: DesignTokens.sizeIconXxs,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              TextButton(
                onPressed: onSegmentTap == null || path == null
                    ? null
                    : () => onSegmentTap!(_pathForSegment(path!, index)),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
                  foregroundColor: index == pathSegments.length - 1
                      ? colorScheme.onSurface
                      : colorScheme.onSurfaceVariant,
                  textStyle: theme.textTheme.labelMedium!.weight(
                    index == pathSegments.length - 1
                        ? FontWeight.w600
                        : FontWeight.w500,
                  ),
                ),
                child: Text(pathSegments[index]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A horizontal scroll that moves to its end whenever [anchor] changes, so the
/// last item (the folder being looked at) is the one on screen. A deep path
/// otherwise opens at its root and cuts the current folder off at the edge.
class _ScrollsToEnd extends StatefulWidget {
  const _ScrollsToEnd({required this.anchor, required this.builder});

  final String anchor;
  final Widget Function(ScrollController controller) builder;

  @override
  State<_ScrollsToEnd> createState() => _ScrollsToEndState();
}

class _ScrollsToEndState extends State<_ScrollsToEnd> {
  final _controller = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollToEnd();
  }

  @override
  void didUpdateWidget(_ScrollsToEnd oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.anchor != widget.anchor) _scrollToEnd();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final end = _controller.position.maxScrollExtent;
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.jumpTo(end);
      } else {
        _controller.animateTo(
          end,
          duration: AppAnimation.durationSm,
          curve: AppAnimation.emphasizedCurve,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

/// The station's single primary action, pinned above the home indicator.
class ImportPrimaryButton extends StatelessWidget {
  final ServiceKey service;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  const ImportPrimaryButton({
    super.key,
    required this.service,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xs,
        AppSpacing.gutter,
        AppSpacing.m,
      ),
      child: FilledButton.icon(
        onPressed: loading ? null : onPressed,
        icon: loading
            ? SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colorScheme.onSurfaceVariant,
                ),
              )
            : Icon(icon, size: DesignTokens.sizeIcon),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        // The station's one primary, `button-l`.
        style: FilledButton.styleFrom(
          disabledBackgroundColor: colorScheme.surfaceContainerHighest,
          disabledForegroundColor: colorScheme.onSurfaceVariant,
        ).merge(AppTheme.primaryButtonStyle(context)),
      ),
    );
  }
}

/// The station's way out, beside the primary action.
///
/// Outlined and neutral on purpose: the accent belongs to the one control that
/// commits, and a second filled button next to it would make leaving look like
/// a decision of the same weight. The app-bar chevron does the same job, but it
/// is at the far end of a page whose only other control is pinned to the
/// bottom: on a phone that is the whole screen away from the thumb.
class ImportSecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const ImportSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: colorScheme.onSurface,
        side: BorderSide(color: colorScheme.outlineVariant),
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// A dim line above a station's primary action.
///
/// For the sentence that would change the decision the button is about to make,
/// never for a status, which belongs on the row it describes.
class ImportFooterNote extends StatelessWidget {
  final String text;
  final IconData icon;

  const ImportFooterNote({
    super.key,
    required this.text,
    this.icon = Symbols.info_rounded,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xs,
        AppSpacing.gutter,
        0,
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: DesignTokens.sizeIconXxs,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.labelSmall!.tabular.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the import button is about to spend, in words, above the button.
///
/// `1 selected · 1 re-import · 1 needs an identity · 39.9 GB`. The button
/// itself can only carry the count; this line carries what the selection
/// spends: how many of it are replacements rather than new files, how many are
/// still waiting for an identity, and how many bytes are about to move on the
/// user's own disk.
///
/// No denominator on purpose. The Review header above the list already reads
/// the fraction ("1 of 4 selected", counted under its own header), and a second
/// total on the foot told the user two different numbers for one selection.
///
/// Every segment is dropped when its figure is zero rather than printed as a
/// zero: "0 re-imports" is a fact about nothing. An empty selection reads
/// "Nothing selected" and nothing else.
String manualImportSelectionSummary({
  required int selected,
  required int reimports,
  required int needingIdentity,
  required int selectedBytes,
}) {
  if (selected == 0) return 'Nothing selected';
  return [
    '$selected selected',
    if (reimports > 0) reimports == 1 ? '1 re-import' : '$reimports re-imports',
    if (needingIdentity > 0)
      needingIdentity == 1
          ? '1 needs an identity'
          : '$needingIdentity need an identity',
    // The sentinel, not a zero: a selection whose sizes the service did not
    // report is not a zero-byte import.
    formatImportBytes(selectedBytes),
  ].join(dotSeparator);
}

/// What the import confirmation says before [count] files are handed over.
///
/// Pure so the sentence can be asserted without a dialog. It names how the
/// service will take the files ([mode]), how many of them replace a file the
/// library already has ([reimports]), and that the service cannot take it
/// back: Sonarr and Radarr have no undo for an import, and a Move has already
/// relocated the source by the time anything could be undone.
String manualImportConfirmMessage({
  required ServiceKey service,
  required ManualImportMode mode,
  required int count,
  required int reimports,
}) {
  final them = count == 1 ? 'It is' : 'They are';
  return [
    switch (mode) {
      ManualImportMode.move => '$them moved into the library folder.',
      ManualImportMode.copy =>
        '$them copied into the library; the '
            '${count == 1 ? 'original stays' : 'originals stay'} where '
            '${count == 1 ? 'it is' : 'they are'}.',
      ManualImportMode.auto =>
        '${service.title} decides whether to move or copy '
            '${count == 1 ? 'it' : 'each one'}.',
    },
    if (reimports == 1 && count == 1)
      'It replaces the file already in the library.'
    else if (reimports == 1)
      '1 of them replaces the file already in the library.'
    else if (reimports > 1)
      '$reimports of them replace the files already in the library.',
    '${service.title} cannot undo an import.',
  ].join(' ');
}

/// Asks before the selection is spent; true when the user confirmed.
///
/// The button used to be the whole guard: one tap moved (or, for a ticked
/// re-import, overwrote) files that no one can put back. Neutral styling,
/// because the tone rule keeps red for "unreachable" in a status, and the
/// sentence carries the weight.
Future<bool> confirmManualImport(
  BuildContext context, {
  required ServiceKey service,
  required ManualImportMode mode,
  required int count,
  required int reimports,
}) async {
  final files = count == 1 ? '1 file' : '$count files';
  final result = await showAppConfirmDialog(
    context: context,
    icon: Symbols.move_to_inbox_rounded,
    title: 'Import $files into ${service.title}?',
    message: manualImportConfirmMessage(
      service: service,
      mode: mode,
      count: count,
      reimports: reimports,
    ),
    confirmLabel: 'Import $files',
    enterConfirms: true,
  );
  return result.confirmed;
}

/// Review's pinned bottom bar: the import-mode menu plus the primary action.
class ManualImportReviewFooter extends ConsumerWidget {
  final ServiceKey service;
  final int? targetId;

  /// Ticked files the current filter is keeping off screen.
  ///
  /// The button spends the whole selection, and the scan preselects every ready
  /// file, so narrowing to one series and clearing it leaves a button that
  /// imports precisely what the user is not looking at. The count stays whole
  /// (that is what will be sent); the line above it says how much of it is out
  /// of sight.
  final int offScreenSelectedCount;

  const ManualImportReviewFooter({
    super.key,
    required this.service,
    this.targetId,
    this.offScreenSelectedCount = 0,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(manualImportFlowProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final count = state.selectedItems.length;
    // With nothing ticked it still names what it does: the line above it is
    // what says why it is off, and saying it twice did not fit a 360pt phone.
    final label = count == 0
        ? 'Import files'
        : count == 1
        ? 'Import 1 file'
        : 'Import $count files';

    final offScreen = offScreenSelectedCount.clamp(0, count);
    final String? scopeNote = offScreen == 0
        ? null
        : offScreen == count
        ? (count == 1
              ? 'The selected file is not in view'
              : 'None of these $count files are in view')
        : '$offScreen of them are not in view';

    final summary = manualImportSelectionSummary(
      selected: count,
      reimports: state.selectedReimportItems.length,
      needingIdentity: state.attentionItems.length,
      selectedBytes: state.selectedBytes,
    );

    return Padding(
      padding: const EdgeInsets.only(left: AppSpacing.gutter),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Above the button, and spoken as one node: the button can only carry
          // a count, and the count alone never said what was left unticked.
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              0,
              AppSpacing.gutter,
              AppSpacing.xs,
            ),
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall!.tabular.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          if (scopeNote != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                0,
                AppSpacing.gutter,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Icon(
                    Symbols.visibility_off_rounded,
                    size: DesignTokens.sizeIconXxs,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      scopeNote,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall!.tabular.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              _ImportModeMenu(service: service),
              Expanded(
                child: ImportPrimaryButton(
                  service: service,
                  icon: Symbols.check_circle_rounded,
                  label: label,
                  loading: state.isSubmitting,
                  onPressed: !state.canImportSelected
                      ? null
                      : () async {
                          final notifier = ref.read(
                            manualImportFlowProvider.notifier,
                          );
                          // Only a batch that is actually going to be sent
                          // asks: with everything already handed over, the
                          // button is a way back to Track, not a submission.
                          final pending = state.selectedItems
                              .where(
                                (item) =>
                                    !state.blockedPaths.contains(item.path),
                              )
                              .toList(growable: false);
                          if (pending.isNotEmpty) {
                            final confirmed = await confirmManualImport(
                              context,
                              service: service,
                              mode: state.importMode,
                              count: pending.length,
                              reimports: pending
                                  .where((item) => item.isAlreadyImported)
                                  .length,
                            );
                            if (!confirmed || !context.mounted) return;
                          }
                          final command = await notifier.confirmImport();
                          if (command == null || !context.mounted) return;
                          // Await the pop: coming back from Track re-reads the
                          // folder, so the list reflects what the service actually
                          // did with the files instead of the state we left behind.
                          await context.push(
                            manualImportLocation(
                              manualImportProgressPath,
                              service,
                              targetId: targetId,
                              // Track polls the command on the server that is
                              // running it; the link has to say which one.
                              instanceId: state.instanceId,
                            ),
                          );
                          if (!context.mounted) return;
                          await notifier.refreshAfterImport();
                        },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Auto / Move / Copy: how the service should take the files.
class _ImportModeMenu extends ConsumerWidget {
  final ServiceKey service;

  const _ImportModeMenu({required this.service});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(manualImportFlowProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return MenuAnchor(
      builder: (context, controller, _) {
        return Semantics(
          button: true,
          label: 'Import mode',
          value: state.importMode.label,
          child: OutlinedButton.icon(
            onPressed: controller.isOpen ? controller.close : controller.open,
            style: OutlinedButton.styleFrom(
              foregroundColor: colorScheme.onSurface,
              side: BorderSide(color: colorScheme.outlineVariant),
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
            ),
            icon: Icon(
              Symbols.expand_more_rounded,
              size: DesignTokens.sizeIcon,
              color: colorScheme.onSurfaceVariant,
            ),
            iconAlignment: IconAlignment.end,
            label: Text(state.importMode.label),
          ),
        );
      },
      menuChildren: [
        for (final mode in ManualImportMode.values)
          MenuItemButton(
            onPressed: () =>
                ref.read(manualImportFlowProvider.notifier).setImportMode(mode),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(mode.label, style: theme.textTheme.labelLarge),
                Text(
                  mode.subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A file size for the manual-import surfaces, or `Unknown size` when the
/// service reported none.
///
/// Only the sentinel is local: the ladder is the shared [formatBytes] one, the
/// same the qBittorrent list and Interactive Search read from. This was a sixth
/// private ladder with its own precision rule (`unit <= 1 ? 0 : 1`), so the same
/// file read `5.0 GB` here and `5.00 GB` two screens away.
String formatImportBytes(int size) {
  if (size <= 0) return 'Unknown size';
  return formatBytes(size);
}

List<String> _segmentsFor(String path) {
  return path
      .replaceAll('\\', '/')
      .split('/')
      .where((segment) => segment.trim().isNotEmpty)
      .toList(growable: false);
}

String _pathForSegment(String path, int segmentIndex) {
  final prefix = path.startsWith('/') ? '/' : '';
  final segments = _segmentsFor(path).take(segmentIndex + 1).join('/');
  return '$prefix$segments';
}

/// The wait while Lidarr, Sonarr or Radarr lists a folder's files: the
/// sentence, the progress, the clock from three seconds, the explanation from
/// ten, and Cancel. Shared by the Review of a blocked download and the scan of
/// a manual import, so both waits read alike.
///
/// The words come from the domain ([readingMeta], [readingSpoken]); this widget
/// owns only the ticking clock and the layout. [note] is shown once the wait
/// has gone on for ten seconds.
class ImportReadingWait extends StatefulWidget {
  const ImportReadingWait({
    super.key,
    required this.sentence,
    required this.note,
    required this.onCancel,
    this.progress,
  });

  /// The sentence, ending in its ellipsis.
  final String sentence;

  /// `3 of 5 read`, or null when there is no count to show.
  final String? progress;

  /// The explanation from ten seconds on.
  final String note;

  final VoidCallback onCancel;

  @override
  State<ImportReadingWait> createState() => _ImportReadingWaitState();
}

class _ImportReadingWaitState extends State<ImportReadingWait> {
  Timer? _ticker;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final seconds = _seconds;
    final meta = readingMeta(seconds: seconds, progress: widget.progress);
    final showNote = Duration(seconds: seconds) >= blockedReadingNoteAfter;
    // The spinner's width and the gap after it: where every line starts.
    const indent = EdgeInsets.only(left: 14 + AppSpacing.l);
    // The spinner sits on the sentence's first line, not centred on the block.
    final bodyStyle = AppType.body;
    final firstLine = (bodyStyle.fontSize ?? 16) * (bodyStyle.height ?? 1.2);
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.m,
        AppSpacing.gutter,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            excludeSemantics: true,
            label: readingSpoken(
              sentence: widget.sentence,
              progress: widget.progress,
              seconds: seconds,
              note: widget.note,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 14,
                      height: firstLine,
                      child: Center(
                        child: SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.l),
                    Expanded(
                      child: Text(
                        widget.sentence,
                        style: bodyStyle.copyWith(color: room.ink),
                      ),
                    ),
                  ],
                ),
                if (meta != null)
                  Padding(
                    padding: indent,
                    child: Text(
                      meta,
                      style: AppType.meta.tabular.copyWith(
                        color: room.inkSecondary,
                      ),
                    ),
                  ),
                AnimatedSize(
                  duration: reduce ? Duration.zero : AppAnimation.durationMd,
                  curve: AppAnimation.emphasizedCurve,
                  alignment: Alignment.topCenter,
                  child: showNote
                      ? Padding(
                          padding: indent.add(
                            const EdgeInsets.only(top: AppSpacing.xs),
                          ),
                          child: Text(
                            widget.note,
                            style: AppType.meta.copyWith(
                              color: room.inkSecondary,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
          Padding(
            padding: indent.add(const EdgeInsets.only(top: AppSpacing.m)),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: retryInkStyle(Theme.of(context).colorScheme).copyWith(
                  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                  // The box keeps its 44pt target; the word sits on its left
                  // edge, not centred in a box wider than it.
                  alignment: AlignmentDirectional.centerStart,
                ),
                onPressed: widget.onCancel,
                child: const Text('Cancel'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
