import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/interactive_search_sheet.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/features/release_search/domain/release_search_job.dart';
import 'package:cupola/features/release_search/domain/release_search_reach.dart';
import 'package:cupola/features/release_search/domain/release_search_target.dart';
import 'package:cupola/features/release_search/presentation/release_search_entry.dart';
import 'package:cupola/features/release_search/presentation/release_search_jobs_provider.dart';
import 'package:cupola/features/release_search/presentation/widgets/release_search_job_card.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Copy for the handoff, in one place.
///
/// The label names the **mechanism**, not a location: the search survives
/// leaving the sheet but not always leaving the app, so "Continue in
/// background" would promise an OS background reach this instance may not
/// have. [offerLine] and [confirmation] are functions of
/// [ReleaseSearchReach] rather than constants for exactly the reason this
/// class's own history warns about: they used to be two hard-coded strings
/// that quietly drifted apart: one saying "runs while Cupola is open", the
/// other "running in the background", for the same build, because neither
/// knew which transport it was describing. A pinned origin makes the split
/// three-way, so the fix is the same fix: derive both from the one value
/// that actually knows.
class ReleaseSearchHandoffCopy {
  const ReleaseSearchHandoffCopy._();

  static const action = 'Keep searching';

  /// The one line under the offer, shown once the search turns slow.
  static String offerLine(ReleaseSearchReach reach) => switch (reach) {
    ReleaseSearchReach.beyondTheApp =>
      'It finishes even if you leave the app, and waits for you in Activity.',
    _ => 'It finishes while Cupola is open, and waits for you in Activity.',
  };

  /// Shown on **every** handoff: it is the one recurring place the reason a
  /// search cannot run in the background is named, and it appears only while
  /// the user is using the handoff, which is exactly when the limitation is
  /// about them.
  static String confirmation(ReleaseSearchReach reach) => switch (reach) {
    ReleaseSearchReach.beyondTheApp =>
      "Running in the background. You'll find it in Activity.",
    ReleaseSearchReach.whileOpenTrustedCert =>
      'Still running. Keep Cupola open until it finishes: a background search '
          'cannot use the certificate you trusted for this server.',
    ReleaseSearchReach.whileOpenCleartext =>
      'Still running. Keep Cupola open until it finishes: over plain http a '
          'background search could give its key away. An https address lets '
          'it run in the background.',
    ReleaseSearchReach.whileOpenSwitchedOff =>
      "Still running. You'll find it in Activity, keep Cupola open until it "
          'finishes. Background search is off; Settings › Background search '
          'lets the next one survive leaving the app.',
    _ =>
      "Still running. You'll find it in Activity, keep Cupola open "
          'until it finishes.',
  };

  static const emptyStateHint =
      'Start an interactive search and tap $action to move around the app '
      'without losing it.';
}

/// The sheet, observing a job rather than owning a fetch.
///
/// The important inversion: this is no longer where an in-flight search lives.
/// The job manager owns it, so dismissing the sheet stops watching rather than
/// stopping the work, which is the whole point of the feature.
class ReleaseSearchSheet extends ConsumerStatefulWidget {
  const ReleaseSearchSheet({
    super.key,
    required this.jobId,
    required this.target,
    required this.scrollController,
    this.adoptedFrom,
    this.reusedResults = false,
  });

  final String jobId;
  final ReleaseSearchTarget target;
  final ScrollController scrollController;

  /// Set when this sheet is watching a search the user did not just start,
  /// because adopting one without a word is work they cannot see.
  final String? adoptedFrom;

  /// Set when the releases came from the results cache rather than a new search.
  final bool reusedResults;

  static Future<void> show({
    required BuildContext context,
    required WidgetRef ref,
    required String jobId,
    required ReleaseSearchTarget target,
    String? adoptedFrom,
    bool reusedResults = false,
  }) {
    return AppBottomSheet.showScrollable<void>(
      context: context,
      title: 'Releases',
      subtitle: target.label,
      accent: target.service.accent,
      showClose: true,
      initialSize: 0.75,
      minSize: 0.5,
      maxSize: 0.95,
      builder: (context, scrollController) => ReleaseSearchSheet(
        jobId: jobId,
        target: target,
        scrollController: scrollController,
        adoptedFrom: adoptedFrom,
        reusedResults: reusedResults,
      ),
    );
  }

  @override
  ConsumerState<ReleaseSearchSheet> createState() => _ReleaseSearchSheetState();
}

class _ReleaseSearchSheetState extends ConsumerState<ReleaseSearchSheet> {
  /// Set while the handoff confirmation is showing, just before the sheet leaves.
  bool _handingOff = false;

  late String _jobId = widget.jobId;

  @override
  void initState() {
    super.initState();
    // Opening the results is what clears this job's share of the badge, not
    // visiting the section, which would zero a count for searches nobody read.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final job = _job;
      if (job != null && job.status == ReleaseSearchJobStatus.completed) {
        ref.read(releaseSearchJobsProvider.notifier).markResultsOpened(_jobId);
      }
    });
  }

  ReleaseSearchJob? get _job {
    final jobs = ref.read(releaseSearchJobsProvider);
    for (final job in jobs) {
      if (job.id == _jobId) return job;
    }
    return null;
  }

  /// The beat between the row's promotion and the sheet leaving: long enough to
  /// show the object and its home before sending the user away from it.
  static const Duration _handOffBeat = Duration(milliseconds: 1200);

  void _handOff() {
    HapticFeedback.selectionClick();
    setState(() => _handingOff = true);
    // The row promotes into the card the user will look for, the destination
    // badge lights, and only then does the sheet leave: showing them the object
    // and its home before sending them away from it.
    Future.delayed(_handOffBeat, () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Future<void> _grab(String guid, int indexerId) async {
    final job = _job;
    final expired = job?.status == ReleaseSearchJobStatus.expired;
    if (expired) {
      // Neither branch below grabs anything, and `InteractiveSearchSheet` reads
      // a normal return as "grabbed", so returning silently closed the sheet
      // under a green "Download started" for a user who had just cancelled, or
      // who was about to watch a fresh search run. [ReleaseGrabAbandoned] is
      // how a callback says it declined: the row re-arms, the sheet stays open
      // and nothing is claimed.
      final proceed = await _confirmExpiredGrab(job!);
      if (!proceed) throw const ReleaseGrabAbandoned();
      if (!mounted) throw const ReleaseGrabAbandoned();
      final fresh = ref
          .read(releaseSearchJobsProvider.notifier)
          .searchAgain(widget.target);
      setState(() => _jobId = fresh.id);
      throw const ReleaseGrabAbandoned();
    }
    await ref.read(releaseGrabberProvider)(widget.target, guid, indexerId);
  }

  /// Never silent: the dialog names the cost, the target and the likely wait.
  ///
  /// It also names what accepting actually does, which is only half of what the
  /// user asked for. Accepting re-runs the search and nothing else: the guid
  /// they tapped belongs to a list the service has already dropped, and there
  /// is no re-grab hook to carry it into the next pass, so the copy promises a
  /// search and hands the grab back to them. It used to say *"Search & grab"*,
  /// which turned the abandoned grab into a broken promise instead of an
  /// explained one.
  Future<bool> _confirmExpiredGrab(ReleaseSearchJob job) async {
    final lastRun = job.elapsed;
    final result = await showAppConfirmDialog(
      context: context,
      title: 'Search again for this release?',
      message:
          '${widget.target.service.title} no longer has this release list, so '
          'nothing on it can be grabbed. Cupola will run the search on your '
          'indexers again, grab the release from the new list when it lands.'
          '${lastRun == Duration.zero ? '' : ' It took ${formatElapsed(lastRun)} last time.'}',
      // Not plain "Search again": the results body behind this dialog already
      // has a button with that label.
      confirmLabel: 'Run the search',
      enterConfirms: true,
    );
    return result.confirmed;
  }

  @override
  Widget build(BuildContext context) {
    // Watched, not read: the sheet re-renders as the job it observes moves.
    ref.watch(releaseSearchJobsProvider);
    final job = _job;

    if (job == null) {
      return const _SheetMessage(
        title: 'That search is gone',
        message:
            'It was canceled or cleared while this sheet was open. Searching '
            'again is safe.',
      );
    }

    final reach = ref.watch(releaseSearchReachProvider(job.target));

    if (_handingOff) {
      return _HandoffConfirmation(
        job: job,
        reach: reach,
        connection: ref.watch(
          currentSettingsProvider.select(job.target.connectionIn),
        ),
      );
    }

    return switch (job.status) {
      ReleaseSearchJobStatus.queued => _QueuedBody(job: job, onCancel: _cancel),
      ReleaseSearchJobStatus.running => _RunningBody(
        job: job,
        reach: reach,
        adoptedFrom: widget.adoptedFrom,
        onHandOff: _handOff,
        onCancel: _cancel,
      ),
      ReleaseSearchJobStatus.failed => _FailedBody(
        job: job,
        onSearchAgain: _searchAgain,
      ),
      ReleaseSearchJobStatus.completed ||
      ReleaseSearchJobStatus.expired => _ResultsBody(
        job: job,
        reusedResults: widget.reusedResults,
        scrollController: widget.scrollController,
        onGrab: _grab,
        onSearchAgain: _searchAgain,
      ),
    };
  }

  void _cancel() {
    ref.read(releaseSearchJobsProvider.notifier).cancel(_jobId);
    Navigator.of(context).maybePop();
  }

  void _searchAgain() {
    HapticFeedback.selectionClick();
    final fresh = ref
        .read(releaseSearchJobsProvider.notifier)
        .searchAgain(widget.target);
    setState(() => _jobId = fresh.id);
  }
}

/// Waiting for a slot. A first-class state: the user is told the search has not
/// started, rather than shown a spinner that is lying.
class _QueuedBody extends StatelessWidget {
  const _QueuedBody({required this.job, required this.onCancel});

  final ReleaseSearchJob job;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.x2l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Queued', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.m),
          Text(
            'Another search is using the slot. This one starts as soon as it '
            'frees, nothing has been sent to your indexers yet.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.gutter),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onCancel,
              child: const Text('Cancel this search'),
            ),
          ),
        ],
      ),
    );
  }
}

/// The instrument, now with a way out that keeps the work.
///
/// Owns its own one-second tick, because it is the only place an elapsed clock is
/// drawn. A timer in the job manager would keep the whole tree dirty for as long
/// as any search ran, which no `pumpAndSettle` could ever outlast.
class _RunningBody extends StatefulWidget {
  const _RunningBody({
    required this.job,
    required this.reach,
    required this.onHandOff,
    required this.onCancel,
    this.adoptedFrom,
  });

  final ReleaseSearchJob job;
  final ReleaseSearchReach reach;
  final VoidCallback onHandOff;
  final VoidCallback onCancel;
  final String? adoptedFrom;

  /// Below this a clock is noise on a search about to answer anyway.
  static const readoutAfter = Duration(seconds: 3);

  /// Past this the search is slow enough that the exit is worth offering.
  static const handoffAfter = Duration(seconds: 6);

  @override
  State<_RunningBody> createState() => _RunningBodyState();
}

class _RunningBodyState extends State<_RunningBody> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final elapsed = job.elapsedAt(DateTime.now());
    final showElapsed = elapsed >= _RunningBody.readoutAfter;
    final showHandoff = elapsed >= _RunningBody.handoffAfter;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.gutter,
            vertical: AppSpacing.m,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  label: showElapsed
                      ? 'Searching for releases. '
                            '${formatElapsedForSpeech(elapsed)} elapsed.'
                      : 'Searching for releases.',
                  child: ExcludeSemantics(
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: AppSpacing.l),
                        Expanded(
                          child: Text(
                            'Searching for releases…',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (showElapsed)
                          Text(
                            formatElapsed(elapsed),
                            style: theme.textTheme.bodySmall?.tabular.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              TextButton(
                onPressed: widget.onCancel,
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
        if (widget.adoptedFrom != null)
          _Disclosure(
            'Already searching ${widget.adoptedFrom}, started '
            '${formatElapsed(elapsed)} ago. This will cover it.',
          ),
        // Unrolled into its own space rather than popping in and shoving the
        // skeleton down under the thumb.
        AnimatedSize(
          duration: AppAnimation.durationMd,
          curve: AppAnimation.emphasizedCurve,
          alignment: Alignment.topCenter,
          child: showHandoff
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    0,
                    AppSpacing.gutter,
                    AppSpacing.m,
                  ),
                  child: _HandoffOffer(
                    reach: widget.reach,
                    onHandOff: widget.onHandOff,
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: ListView.builder(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            itemCount: 5,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.m),
              child: ShimmerPlaceholder(
                height: 104,
                borderRadius: AppRadius.borderRadiusControl,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _HandoffOffer extends StatelessWidget {
  const _HandoffOffer({required this.reach, required this.onHandOff});

  final ReleaseSearchReach reach;
  final VoidCallback onHandOff;

  @override
  Widget build(BuildContext context) {
    // NoticeLine draws a tone glyph and a title, which this offer has neither
    // of, so the row is built here from the same spacing.
    return Row(
      children: [
        Expanded(
          child: Text(
            ReleaseSearchHandoffCopy.offerLine(reach),
            textAlign: TextAlign.start,
            style: AppType.meta.copyWith(
              color: CupolaRoom.of(context).inkSecondary,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.l),
        FilledButton(
          onPressed: onHandOff,
          child: const Text(ReleaseSearchHandoffCopy.action),
        ),
      ],
    );
  }
}

/// The focal moment: the running row becomes the card the user will look for.
///
/// A container transform rather than a cross-fade: the row and the card are the
/// same object at two densities, so the identity never fades and only the
/// geometry moves.
class _HandoffConfirmation extends StatelessWidget {
  const _HandoffConfirmation({
    required this.job,
    required this.reach,
    required this.connection,
  });

  final ReleaseSearchJob job;
  final ReleaseSearchReach reach;
  final String? connection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    final card = Padding(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReleaseSearchJobCard(
            job: job,
            now: DateTime.now(),
            connection: connection,
          ),
          const SizedBox(height: AppSpacing.l),
          Text(
            ReleaseSearchHandoffCopy.confirmation(reach),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );

    if (reduceMotion) return card;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppAnimation.durationLg,
      curve: AppAnimation.emphasizedCurve,
      builder: (context, t, child) =>
          Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
      child: card,
    );
  }
}

class _FailedBody extends StatelessWidget {
  const _FailedBody({required this.job, required this.onSearchAgain});

  final ReleaseSearchJob job;
  final VoidCallback onSearchAgain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failure = job.failure;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.x2l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            failure?.headline ?? kSearchStoppedHeadline,
            style: theme.textTheme.titleMedium,
          ),
          if (failure != null) ...[
            const SizedBox(height: AppSpacing.m),
            Text(
              failure.diagnosis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (failure.detail != null) ...[
              const SizedBox(height: AppSpacing.m),
              Text(
                failure.detail!,
                style: theme.textTheme.labelSmall?.mono.copyWith(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.75,
                  ),
                ),
              ),
            ],
          ],
          const SizedBox(height: AppSpacing.gutter),
          // After a gateway cut the connection the server is probably still
          // searching, so the retry is offered without emphasis and the reason
          // not to take it is already in the diagnosis above.
          Align(
            alignment: Alignment.centerLeft,
            child: failure?.retryIsHarmful ?? false
                ? TextButton(
                    onPressed: onSearchAgain,
                    child: const Text('Search again anyway'),
                  )
                : FilledButton(
                    onPressed: onSearchAgain,
                    child: const Text('Search again'),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The release list, with its shelf life on the header.
class _ResultsBody extends StatelessWidget {
  const _ResultsBody({
    required this.job,
    required this.reusedResults,
    required this.scrollController,
    required this.onGrab,
    required this.onSearchAgain,
  });

  final ReleaseSearchJob job;
  final bool reusedResults;
  final ScrollController scrollController;
  final Future<void> Function(String guid, int indexerId) onGrab;
  final VoidCallback onSearchAgain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final expired = job.status == ReleaseSearchJobStatus.expired;
    final remaining = job.grabWindowRemaining(DateTime.now());

    // A list still open to grabs says how long once, at the end of its count
    // line; this line is left for what changes the reading of the list: it
    // was found earlier, or it can no longer be grabbed.
    final note = expired
        // Drained, not alarmed: a window closing is normal for this product,
        // so it reads as unlit rather than as a fault.
        ? 'This list is no longer grabbable. '
              '${job.target.service.title} only keeps found releases for 30 '
              'minutes.'
        : reusedResults
        ? 'Found earlier, no new search needed.'
        : null;

    return Column(
      children: [
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.m,
              AppSpacing.gutter,
              AppSpacing.m,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  note,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (expired) ...[
                  const SizedBox(height: AppSpacing.m),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: onSearchAgain,
                      child: const Text('Search again'),
                    ),
                  ),
                ],
              ],
            ),
          )
        else
          const SizedBox(height: AppSpacing.m),
        Expanded(
          child: Opacity(
            // Expired releases stay readable but stop inviting a tap.
            opacity: expired ? 0.6 : 1,
            child: InteractiveSearchSheet(
              releases: job.releases ?? const [],
              title: job.target.label,
              onGrabRelease: onGrab,
              scrollController: scrollController,
              serviceName: job.target.service.title,
              grabWindow: expired || remaining == null
                  ? null
                  : formatWindowRemaining(remaining),
            ),
          ),
        ),
      ],
    );
  }
}

class _Disclosure extends StatelessWidget {
  const _Disclosure(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.m,
      ),
      child: Text(
        message,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SheetMessage extends StatelessWidget {
  const _SheetMessage({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.x2l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.m),
          Text(
            message,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
