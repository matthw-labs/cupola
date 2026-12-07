import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/failure_remedy.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/activity/presentation/download_actions.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_section.dart'
    show ActivitySlab;
import 'package:cupola/features/import/domain/blocked_import.dart';
import 'package:cupola/features/import/domain/manual_import_display.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/blocked_import_parts.dart';
import 'package:cupola/features/import/presentation/manual_import_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart'
    show servicesInFlightProvider;
import 'package:cupola/features/settings/domain/service_key.dart';

/// The Review of the downloads one arr's connection finished and would not
/// import: what Needs you's `Review 18` opens.
///
/// Under the title, why the arr stopped in a sentence, and `Why?` with the
/// arr's own words and the same in plain ones. Then the files in two parts:
/// those the arr would take as they are, selected (`12 clear matches`), and
/// those that need the user (`6 need you`), each with the choice it needs. A
/// selector jumps between the two. The bar says what stays for later, that
/// an import cannot be undone, and imports what is chosen; the page then goes
/// back to where it was opened, where the import reports itself.
class BlockedImportReviewPage extends ConsumerStatefulWidget {
  const BlockedImportReviewPage({
    super.key,
    required this.service,
    this.instanceId,
  });

  final ServiceKey service;

  /// The connection the route named (`?i=`); null for the lens.
  final String? instanceId;

  @override
  ConsumerState<BlockedImportReviewPage> createState() =>
      _BlockedImportReviewPageState();
}

enum _Part { clear, needYou }

class _BlockedImportReviewPageState
    extends ConsumerState<BlockedImportReviewPage> {
  final _scroll = ScrollController();
  final _clearKey = GlobalKey();
  final _needYouKey = GlobalKey();
  _Part _part = _Part.clear;
  bool _whyOpen = false;

  /// Set by Cancel while the page leaves: the wait stays drawn until then.
  bool _leaving = false;

  /// The Need you row that is open, by path.
  String? _open;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
    Future.microtask(_read);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _read() => ref
      .read(manualImportFlowProvider.notifier)
      .startBlocked(widget.service, instanceId: widget.instanceId);

  /// The selector follows the list: Need you once its heading reaches the
  /// top.
  void _follow() {
    final box = _needYouKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return;
    final reveal = viewport.getOffsetToReveal(box, 0).offset;
    final next = _scroll.offset >= reveal - AppSpacing.xxl
        ? _Part.needYou
        : _Part.clear;
    if (next != _part) setState(() => _part = next);
  }

  void _jump(_Part part) {
    setState(() => _part = part);
    final target =
        (part == _Part.clear ? _clearKey : _needYouKey).currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppAnimation.durationLg,
      curve: AppAnimation.standardCurve,
    );
  }

  Future<void> _import() async {
    final command = await ref
        .read(manualImportFlowProvider.notifier)
        .confirmImport();
    if (!mounted || command == null) return;
    // Back where the Review was opened: the import reports itself there.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(ServiceRoutes.activityNeedsYou);
    }
  }

  /// Stops reading the files and leaves the Review the way an import does.
  ///
  /// The page leaves first and the read is cancelled after: the state is
  /// not emptied while the page is still on screen, so its empty state never
  /// shows. [_leaving] keeps the wait drawn until the page is gone.
  void _cancelRead() {
    final flow = ref.read(manualImportFlowProvider.notifier);
    setState(() => _leaving = true);
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(ServiceRoutes.activityNeedsYou);
    }
    flow.cancelBlockedRead();
  }

  /// Removes [download] through the arr's queue, after Needs you's neutral
  /// question; what went in stays in the library. Back where the Review was
  /// opened once it is gone.
  Future<void> _remove(BlockedDownload download) async {
    final faults = ref.read(servicesInFlightProvider).value?.faults ?? [];
    final wanted = download.downloadId.toLowerCase();
    final item = faults
        .where(
          (item) =>
              item.service == widget.service &&
              item.downloadId?.toLowerCase() == wanted,
        )
        .firstOrNull;
    if (item == null) return;
    final removed = await removeDownload(context, ref, item);
    if (!mounted || !removed) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(ServiceRoutes.activityNeedsYou);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(manualImportFlowProvider);
    final service = widget.service;
    final review = state.blocked;
    final read =
        review != null && !state.isLoadingItems && state.service == service;

    final byPath = {for (final item in state.items) item.path: item};
    final needYouPaths = review?.needYouPaths ?? const <String>[];
    final needYou = [for (final path in needYouPaths) ?byPath[path]];
    final waiting = needYouPaths.toSet();
    final clear = [
      for (final item in state.items)
        if (!waiting.contains(item.path)) item,
    ];
    final total = clear.length + needYou.length;

    final title = read && total > 0 ? blockedImportTitle(total) : 'Review';
    // The list scrolls under the title, so the title goes into the list: the
    // bar takes the name small once it has scrolled under.
    var titleInBody = false;
    final Widget body;
    if ((!read && state.error == null) || _leaving) {
      body = _Reading(
        service: service,
        total: review?.readTotal,
        done: review?.readDone ?? 0,
        onCancel: _cancelRead,
      );
    } else if (state.error != null && state.items.isEmpty) {
      body = AppErrorState(
        error: state.error!,
        service: service,
        instanceId: widget.instanceId,
        onRetry: _read,
      );
    } else if (total == 0 && review != null && review.leftOut > 0) {
      // The arr still lists them, and nothing in them can go in any more:
      // what could went in already, or there was only what it leaves out.
      final one = review.downloads.length == 1;
      body = AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Icons.check_circle_outline_rounded,
          title: 'Nothing left to import',
          message: blockedImportSpentWords(
            service,
            one: one,
            wentIn: review.wentIn > 0,
          ),
          action: one
              ? FilledButton(
                  style: remedyFillStyle(context),
                  onPressed: () => _remove(review.downloads.single),
                  child: const Text('Remove download'),
                )
              : null,
        ),
      );
    } else if (total == 0) {
      body = AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Icons.check_circle_outline_rounded,
          title: 'Nothing to import',
          message:
              '${service.title} has no download waiting for a manual '
              'import.',
        ),
      );
    } else {
      titleInBody = true;
      body = _content(state, review!, clear, needYou, title);
    }

    final selected = state.selectedPaths;
    final pickedClear = clear.where((i) => selected.contains(i.path)).length;
    final picked = needYou.where((i) => selected.contains(i.path)).length;
    final chosen = pickedClear + picked;

    return AmbientScaffold(
      appBar: GlassAppBar.inPage(pageTitle: title),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!titleInBody) PageTitle(title),
            Expanded(child: body),
            if (read && total > 0)
              BlockedImportBar(
                line: blockedImportBarLine(
                  clear: clear.length,
                  pickedClear: pickedClear,
                  picked: picked,
                  needYou: needYou.length,
                ),
                label: chosen == 0
                    ? 'Select something to import'
                    : pickedClear == clear.length && picked == 0
                    ? (clear.length == 1
                          ? 'Import 1 clear match'
                          : 'Import ${clear.length} clear matches')
                    : 'Import $chosen selected',
                error: state.items.isEmpty ? null : state.error,
                busy: state.isSubmitting,
                onImport: chosen == 0 || state.isSubmitting ? null : _import,
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(
    ManualImportFlowState state,
    BlockedImportReview review,
    List<ManualImportItem> clear,
    List<ManualImportItem> needYou,
    String title,
  ) {
    final service = widget.service;
    final room = CupolaRoom.of(context);
    final scheme = Theme.of(context).colorScheme;
    final total = clear.length + needYou.length;
    final messages = blockedImportMessages(review.downloads, [
      ...needYou,
      ...clear,
    ]);
    final cause = blockedImportCauseOf(messages);
    final titles = {
      for (final item in [...clear, ...needYou])
        if (manualImportGroupTitle(service, item) case final title
            when title != 'Unmatched')
          title,
    };
    final kinds = [
      for (final item in needYou)
        review.needYouKinds[item.path] ?? needYouKindOf(service, item),
    ];
    final kindOf = {
      for (final (index, item) in needYou.indexed) item.path: kinds[index],
    };
    final layout = layoutNeedYou(needYou, kinds);
    final plain = blockedImportPlainWords(
      service,
      cause,
      title: titles.length == 1 ? titles.single : null,
      total: total,
      unnamed: kinds.where((kind) => kind != NeedYouKind.refused).length,
    );
    final selected = state.selectedPaths;

    // The clear files under the title each was grabbed for, in their order.
    final groups = <String, List<ManualImportItem>>{};
    for (final item in clear) {
      groups
          .putIfAbsent(manualImportGroupTitle(service, item), () => [])
          .add(item);
    }
    final pickedClear = clear.where((i) => selected.contains(i.path)).length;
    final blue = statusToneColor(scheme, StatusTone.info, surface: room.slab);
    final notifier = ref.read(manualImportFlowProvider.notifier);

    Widget gutter(Widget child, {double top = AppSpacing.md}) => Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        top,
        AppSpacing.gutter,
        0,
      ),
      child: child,
    );

    return RefreshIndicator(
      onRefresh: _read,
      child: SingleChildScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The page's name is the first thing in the list, so it scrolls
            // away with it. It has its own inset, so it is not in [gutter].
            PageTitle(title),
            gutter(
              Text(
                blockedImportExplanation(service, cause, one: total == 1),
                style: AppType.body.copyWith(color: room.inkSecondary),
              ),
              top: AppSpacing.sm,
            ),
            if (messages.isNotEmpty || plain != null) ...[
              gutter(
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() => _whyOpen = !_whyOpen),
                    iconAlignment: IconAlignment.end,
                    icon: Icon(
                      _whyOpen
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: DesignTokens.sizeIcon,
                    ),
                    label: Text(
                      'Why?',
                      semanticsLabel: _whyOpen ? 'Hide why' : 'Why?',
                    ),
                  ),
                ),
                top: AppSpacing.sm,
              ),
              if (_whyOpen)
                gutter(
                  BlockedImportWhy(
                    service: service,
                    messages: messages,
                    plain: plain,
                  ),
                  top: AppSpacing.sm,
                ),
            ],
            if (clear.isNotEmpty && needYou.isNotEmpty)
              gutter(
                PageTabs<_Part>(
                  values: _Part.values,
                  selected: _part,
                  labelBuilder: (part) => switch (part) {
                    _Part.clear => 'Clear',
                    _Part.needYou => 'Need you',
                  },
                  countOf: (part) => switch (part) {
                    _Part.clear => (count: clear.length, tone: null),
                    _Part.needYou => (
                      count: needYou.length,
                      tone: StatusTone.warning,
                    ),
                  },
                  semanticLabel: 'Jump to',
                  onSelected: _jump,
                ),
                top: AppSpacing.lg,
              ),
            if (clear.isNotEmpty) ...[
              gutter(
                KeyedSubtree(
                  key: _clearKey,
                  child: BlockedImportPartHeading(
                    title: clear.length == 1
                        ? '1 clear match'
                        : '${clear.length} clear matches',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsetsDirectional.only(end: 6),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blue,
                          ),
                        ),
                        Text(
                          '$pickedClear of ${clear.length} selected',
                          style: AppType.label.copyWith(color: blue),
                        ),
                      ],
                    ),
                  ),
                ),
                top: AppSpacing.xl,
              ),
              for (final MapEntry(key: title, value: files) in groups.entries)
                gutter(
                  BlockedImportClearGroup(
                    service: service,
                    title: title,
                    files: files,
                    selected: selected,
                    replacing: review.replacing,
                    onToggle: notifier.toggleItem,
                    onAll: notifier.setGroupSelected,
                  ),
                  top: AppSpacing.sm,
                ),
            ],
            if (needYou.isNotEmpty) ...[
              gutter(
                KeyedSubtree(
                  key: _needYouKey,
                  child: BlockedImportPartHeading(
                    title: needYou.length == 1
                        ? '1 needs you'
                        : '${needYou.length} need you',
                    explanation: needYouExplanation(
                      service,
                      kinds,
                      one: needYou.length == 1,
                    ),
                  ),
                ),
                top: AppSpacing.xl,
              ),
              if (layout.rows.isNotEmpty)
                gutter(
                  ActivitySlab(
                    children: [
                      for (final (index, item) in layout.rows.indexed)
                        BlockedImportNeedYouRow(
                          key: ValueKey(item.path),
                          service: service,
                          item: item,
                          kind: kindOf[item.path]!,
                          selected: selected.contains(item.path),
                          divided: index > 0,
                          open: _open == item.path,
                          onOpen: () => setState(
                            () => _open = _open == item.path ? null : item.path,
                          ),
                          onPlaced: () => setState(() => _open = null),
                        ),
                    ],
                  ),
                  top: AppSpacing.sm,
                ),
              for (final group in layout.groups)
                gutter(
                  BlockedImportRefusedGroup(
                    service: service,
                    reasons: group.reasons,
                    files: group.files,
                    selected: selected,
                    onToggle: notifier.toggleItem,
                    onAll: notifier.setGroupSelected,
                  ),
                  top: AppSpacing.sm,
                ),
            ],
            if (review.leftOut > 0 || review.unread > 0)
              gutter(
                Text(
                  [
                    if (review.leftOut > 0)
                      review.leftOut == 1
                          ? '1 other file stays where it is.'
                          : '${review.leftOut} other files stay where they are.',
                    if (review.unread > 0)
                      review.unread == 1
                          ? "1 download didn't list its files."
                          : "${review.unread} downloads didn't list their "
                                'files.',
                  ].join(' '),
                  style: AppType.meta.copyWith(color: room.inkTertiary),
                ),
                top: AppSpacing.lg,
              ),
          ],
        ),
      ),
    );
  }
}

/// While the arr lists each download's files: the sentence, how far the read
/// has got, the clock, and the skeleton of the page to come.
class _Reading extends StatefulWidget {
  const _Reading({
    required this.service,
    required this.total,
    required this.done,
    required this.onCancel,
  });

  final ServiceKey service;

  /// Null until the queue has said how many downloads there are.
  final int? total;
  final int done;
  final VoidCallback onCancel;

  @override
  State<_Reading> createState() => _ReadingState();
}

class _ReadingState extends State<_Reading> {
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
    final total = widget.total;
    final seconds = _seconds;
    final meta = blockedReadingMeta(
      total: total,
      done: widget.done,
      seconds: seconds,
    );
    final showNote = Duration(seconds: seconds) >= blockedReadingNoteAfter;
    // The spinner's width and the gap after it: where every line starts.
    const indent = EdgeInsets.only(left: 14 + AppSpacing.md);
    // The spinner sits on the sentence's first line, not centred on the block.
    final bodyStyle = AppType.body;
    final firstLine = (bodyStyle.fontSize ?? 16) * (bodyStyle.height ?? 1.2);
    final reduce = MediaQuery.disableAnimationsOf(context);

    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.sm,
            AppSpacing.gutter,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                excludeSemantics: true,
                label: blockedReadingSpoken(
                  total: total,
                  done: widget.done,
                  seconds: seconds,
                  service: widget.service,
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
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(
                            blockedReadingSentence(total),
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
                      duration: reduce
                          ? Duration.zero
                          : AppAnimation.durationMd,
                      curve: AppAnimation.emphasizedCurve,
                      alignment: Alignment.topCenter,
                      child: showNote
                          ? Padding(
                              padding: indent.add(
                                const EdgeInsets.only(top: AppSpacing.xs),
                              ),
                              child: Text(
                                blockedReadingNote(widget.service),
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
                padding: indent.add(const EdgeInsets.only(top: AppSpacing.sm)),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: retryInkStyle(Theme.of(context).colorScheme)
                        .copyWith(
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.zero,
                          ),
                          // The box keeps its 44pt target; the word sits on
                          // its left edge, not centred in a box wider than it.
                          alignment: AlignmentDirectional.centerStart,
                        ),
                    onPressed: widget.onCancel,
                    child: const Text('Cancel'),
                  ),
                ),
              ),
            ],
          ),
        ),
        AppSkeleton.listRows(count: 5, rowHeight: 64),
      ],
    );
  }
}
