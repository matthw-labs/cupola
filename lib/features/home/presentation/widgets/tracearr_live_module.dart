/// Tracearr Live: who is watching on Tracearr, on which screen, and how the
/// stream reaches them.
///
/// Separate from Now playing on purpose. That module merges every media
/// server's own sessions with what Tracearr sees; this one is Tracearr's own
/// list, so a transcode it is the only one to observe still has a place on the
/// Home. Off until the person switches it on in Edit Home, and gone when
/// nobody is watching and Tracearr answered.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/home/domain/home_module.dart';
import 'package:cupola/features/home/domain/tracearr_live.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_frame.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_parts.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/features/services/domain/source_coverage.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/shell/domain/settings_return.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_stream.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_live_provider.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_present.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_session.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_session_sheet.dart';

/// The operator's optional Tracearr module: the four streams that matter most
/// right now, and the way to Tracearr's Live.
///
/// Switched on without Tracearr, it asks for Tracearr in the module's place.
/// A Tracearr that did not answer, or one reached only at home while the app
/// is away, keeps the module in its place with the Home's usual words. The
/// list itself is [tracearrLiveProvider], the one Live and the Overview draw,
/// so a stream is counted and worded once wherever it is read.
class HomeTracearrLiveModule extends ConsumerWidget {
  const HomeTracearrLiveModule({super.key});

  static final _title = HomeModule.tracearrLive.label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    if (!settings.isServiceConfigured(ServiceKey.tracearr)) {
      return HomeModuleFrame.needsService(
        title: _title,
        service: ServiceKey.tracearr,
        headline: 'Set up Tracearr to see what is playing',
        setUpLine: 'Who is watching, and how it reaches them',
        onSetUp: () => openSettings(
          context,
          ref,
          to: ServiceRoutes.setUp(ServiceKey.tracearr),
        ),
      );
    }

    // A failure wins over whatever a previous read left: a live list that is
    // stale is not current, and an empty one must not turn the failure into a
    // module that quietly vanished.
    final read = ref.watch(tracearrLiveProvider);
    if (read.hasError) {
      final instance = ref.watch(activeInstanceProvider(ServiceKey.tracearr));
      final id = instance?.id ?? '';
      return HomeModuleFrame.silent(
        title: _title,
        coverage: SourceCoverage.failure(
          ServiceKey.tracearr,
          read.error,
          instanceId: id,
          name: settings.connectionName(id),
        ),
        onRetry: () => ref.invalidate(tracearrLiveProvider),
      );
    }
    final data = read.value;
    if (data == null) return HomeModuleFrame.loading(title: _title);

    if (data.streams.isEmpty) return const SizedBox.shrink();

    final ordered = tracearrLiveOrdered(data.streams);
    final shown = ordered.take(tracearrLiveRowLimit).toList(growable: false);
    final summary = tracearrLiveSummary(data);
    // The module's own context and ref, not the row's: a stream that stops
    // takes its row with it, and the sheet's actions must outlast the row.
    void open(TracearrStream stream) =>
        showTracearrSession(context, ref, TracearrSession.live(stream));

    return HomeModuleFrame(
      title: _title,
      subtitle: summary,
      semanticLabel: joinSpokenParts([_title, spokenFromDotted(summary)]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, stream) in shown.indexed)
            _TracearrLiveRow(
              key: ValueKey(stream.id),
              stream: stream,
              divided: index > 0,
              onTap: () => open(stream),
            ),
          if (data.streams.length > shown.length)
            HomeModuleLink(
              label: 'See all ${data.streams.length}',
              onTap: () => context.go(ServiceRoutes.tracearrLive),
            ),
        ],
      ),
    );
  }
}

/// One stream: the disc with the viewer's initial, the title, who and on which
/// screen, how much is left, how it reaches them, and the bar under it.
///
/// One sentence to a screen reader, one target to a thumb: the tap opens
/// Tracearr's own sheet for the stream.
class _TracearrLiveRow extends StatelessWidget {
  const _TracearrLiveRow({
    super.key,
    required this.stream,
    required this.onTap,
    this.divided = false,
  });

  final TracearrStream stream;
  final VoidCallback onTap;

  /// Whether a hairline separates it from the row above.
  final bool divided;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    final scheme = Theme.of(context).colorScheme;
    final title = tracearrMediaTitleOf(stream.media);
    final viewer = tracearrLiveViewerLine(stream);
    final timeLeft = tracearrLiveTimeLeft(stream);
    final method = tracearrLiveMethodOf(stream);
    final quality = tracearrLiveQualityOf(stream.quality);
    final progress = stream.progress;
    // Watching is activity, in blue: the stack is doing its job. A viewer's
    // pause is a word in the line above, not a repaint of the method.
    final methodInk = statusToneColor(
      scheme,
      StatusTone.info,
      surface: room.slab,
    );

    return Semantics(
      container: true,
      button: true,
      label: title,
      value: spokenFromDotted(
        joinSpokenParts([viewer, method, quality, timeLeft]),
      ),
      hint: 'opens the details',
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: divided
                  ? Border(top: BorderSide(color: room.hair))
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.row),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ViewerDisc(initial: tracearrLiveInitial(stream)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.row
                              .weight(FontWeight.w600)
                              .copyWith(color: room.ink),
                        ),
                        const SizedBox(height: AppSpacing.x2s),
                        // The time is its own part of a wrap, and the two
                        // ends of the line when they fit: on a narrow width,
                        // or at a large text size, it drops to its own line
                        // instead of pushing the viewer off the row.
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.x2s,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              viewer,
                              style: AppType.meta.tabular.copyWith(
                                color: room.inkSecondary,
                              ),
                            ),
                            if (timeLeft != null)
                              Text(
                                timeLeft,
                                style: AppType.meta.tabular.copyWith(
                                  color: room.inkSecondary,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.x2s),
                        // One line that wraps as prose: the method is blue,
                        // and what it costs follows it, only when Tracearr
                        // said it.
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: method,
                                style: AppType.meta
                                    .weight(FontWeight.w600)
                                    .copyWith(color: methodInk),
                              ),
                              if (quality != null)
                                TextSpan(
                                  text: '$dotSeparator$quality',
                                  style: AppType.meta.copyWith(
                                    color: room.inkSecondary,
                                  ),
                                ),
                            ],
                          ),
                          style: AppType.meta.copyWith(
                            color: room.inkSecondary,
                          ),
                        ),
                        if (progress != null) ...[
                          const SizedBox(height: AppSpacing.m),
                          // Ink: how far somebody got is not a status.
                          HomeRowBar(value: progress, color: room.ink),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The disc with who is watching: their initial, in the Home's person slot.
class _ViewerDisc extends StatelessWidget {
  const _ViewerDisc({required this.initial});

  final String initial;

  static const _disc = 36.0;

  /// The disc and the gap before the text, the slot every Home person row
  /// keeps so the titles of one list stay on one line.
  static const _slot = _disc + AppSpacing.m;

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return SizedBox(
      width: _slot,
      height: _disc,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: _disc,
          height: _disc,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: room.fillControl,
            shape: BoxShape.circle,
          ),
          child: Text(
            initial,
            style: AppType.label
                .weight(FontWeight.w600)
                .copyWith(color: room.ink),
          ),
        ),
      ),
    );
  }
}
