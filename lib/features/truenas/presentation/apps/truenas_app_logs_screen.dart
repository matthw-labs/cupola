import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

/// How many frames the follow jump checks the end over, at most.
const _followFrames = 5;

/// One container's log, followed live. Keyed by container id by its route, so
/// another container starts from its own tail.
class TrueNasAppLogsScreen extends ConsumerStatefulWidget {
  const TrueNasAppLogsScreen({
    super.key,
    required this.appName,
    required this.containerId,
    this.now,
  });

  final String appName;
  final String containerId;

  /// The day the page takes as today, for the day headings. Null is the
  /// phone's clock; the catalog pins it so its labels do not move.
  final DateTime? now;

  @override
  ConsumerState<TrueNasAppLogsScreen> createState() =>
      _TrueNasAppLogsScreenState();
}

class _TrueNasAppLogsScreenState extends ConsumerState<TrueNasAppLogsScreen> {
  final _scroll = ScrollController();

  /// On by default: the list keeps its newest line in view. A scroll up turns
  /// it off; the switch turns it back on and jumps to the newest line.
  bool _follow = true;

  /// The last log shown, kept while the page is not live (see [build]).
  TrueNasContainerLog? _last;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Lands the list on its end. A lazy list with rows of different heights
  /// estimates its end until the rows there are laid out, so one jump can land
  /// short. Each later frame checks again and jumps on, for up to
  /// [_followFrames] frames, stopping as soon as the list is at its end.
  void _jumpToNewest({int frames = _followFrames}) {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
    if (frames <= 1) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_follow || !_scroll.hasClients) return;
      final position = _scroll.position;
      // Either way off the end: the estimate it jumped to may have moved.
      if (position.pixels != position.maxScrollExtent) {
        _jumpToNewest(frames: frames - 1);
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _setFollow(bool on) {
    setState(() => _follow = on);
    if (on) _jumpToNewest();
  }

  bool _onScroll(ScrollNotification notification) {
    // A finger dragging the list up is reading older lines: stop following.
    if (_follow &&
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null &&
        (notification.scrollDelta ?? 0) < 0) {
      setState(() => _follow = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final key = (appName: widget.appName, containerId: widget.containerId);
    // The follow lives only while the page is on screen. A new subscription
    // starts with an empty frame before its tail: that frame must not blank
    // the lines already shown, so only a frame with lines (or the end) is kept.
    final live = watchPageActivity(context, ref).isLive;
    final log = live ? ref.watch(truenasContainerLogProvider(key)) : null;
    if (log != null && log.hasValue) {
      final value = log.requireValue;
      if (value.lines.isNotEmpty || value.ended) _last = value;
    }
    final shown = _last;
    final containerName = ref
        .watch(truenasAppProvider(widget.appName))
        .asData
        ?.value
        ?.containers
        .where((container) => container.id == widget.containerId)
        .firstOrNull
        ?.serviceName;

    final lines = shown?.lines ?? const <TrueNasLogLine>[];
    final ended = shown?.ended ?? false;
    final rows = logRows(lines, now: widget.now ?? DateTime.now());
    if (_follow && lines.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _follow) _jumpToNewest();
      });
      WidgetsBinding.instance.scheduleFrame();
    }

    return TrueNasSectionScaffold(
      title: 'Logs',
      // The container's name alone: a count of lines would turn false as they
      // arrive. No subtitle while the name is unknown.
      subtitle: containerName,
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        // The switch sits above the list, pinned: it stays on screen while the
        // list scrolls, so a reader who scrolled up can turn follow back on.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.l,
                AppSpacing.gutter,
                AppSpacing.l,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Hidden once the log has ended: nothing new will come. The
                  // switch speaks its label, one sentence for the row.
                  if (!ended)
                    MergeSemantics(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Follow new lines',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          Switch(value: _follow, onChanged: _setFollow),
                        ],
                      ),
                    ),
                  if (log != null && log.hasError) ...[
                    const SizedBox(height: AppSpacing.l),
                    InlineErrorRetry(
                      message: sectionFailureMessage(
                        ServiceKey.truenas,
                        log.error,
                        consequence: 'the log is not followed',
                      ),
                      error: log.error,
                      service: ServiceKey.truenas,
                      onRetry: () =>
                          ref.invalidate(truenasContainerLogProvider(key)),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: CustomScrollView(
                key: const ValueKey('truenas-app-logs-list'),
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.gutter,
                    ),
                    sliver: rows.isEmpty
                        ? SliverToBoxAdapter(child: _Quiet('No lines yet.'))
                        : SliverList.builder(
                            itemCount: rows.length,
                            itemBuilder: (context, index) =>
                                switch (rows[index]) {
                                  TrueNasLogDayRow(:final label) => _DayRow(
                                    label: label,
                                  ),
                                  TrueNasLogLineRow(:final line) => _LogRow(
                                    line: line,
                                  ),
                                },
                          ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      AppSpacing.gutter,
                      0,
                      AppSpacing.gutter,
                      FloatingNavBarMetrics.getScrollViewBottomPadding(context),
                    ),
                    sliver: SliverToBoxAdapter(
                      child: ended
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const SizedBox(height: AppSpacing.m),
                                _Quiet('The log ended here.'),
                              ],
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A day heading in the log: dim, small, above the lines of that day.
class _DayRow extends StatelessWidget {
  const _DayRow({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.m, bottom: AppSpacing.xs),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: CupolaThemeColors.of(context).dimText,
        ),
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow({required this.line});

  final TrueNasLogLine line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.labelSmall!.mono;
    final timestamp = line.timestamp;
    final text = line.flagged
        ? statusToneColor(theme.colorScheme, StatusTone.warning)
        : theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2s),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: timestamp == null
                  ? '—'
                  : formatClockTimeWithSeconds(timestamp),
              style: small.copyWith(
                color: CupolaThemeColors.of(context).dimText,
              ),
            ),
            const TextSpan(text: ' '),
            TextSpan(
              text: line.text,
              style: small.weight(FontWeight.w400).copyWith(color: text),
            ),
          ],
        ),
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: CupolaThemeColors.of(context).dimText,
        ),
      ),
    );
  }
}
