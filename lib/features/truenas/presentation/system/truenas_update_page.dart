import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/platform/browser_opener.dart';
import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/text_scale.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/widgets/failure_remedy.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_update.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_install_flow.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_info_row.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/domain/truenas_system_lines.dart';

const _restartTitle = 'Restart TrueNAS now?';

/// The Update page: what TrueNAS offers, the install job while it runs, and
/// the restart that finishes it.
class TrueNasUpdateScreen extends ConsumerStatefulWidget {
  const TrueNasUpdateScreen({super.key});

  @override
  ConsumerState<TrueNasUpdateScreen> createState() =>
      _TrueNasUpdateScreenState();
}

class _TrueNasUpdateScreenState extends ConsumerState<TrueNasUpdateScreen> {
  late final TrueNasInstallFlowNotifier _flow;

  @override
  void initState() {
    super.initState();
    // The flow outlives the page: attach looks for an install already running.
    // The reads themselves are gated by the VisibilityPoller in build.
    _flow = ref.read(truenasInstallFlowProvider.notifier);
    unawaited(Future.microtask(_flow.attach));
  }

  @override
  Widget build(BuildContext context) {
    // Another NAS came into view: the flow is idle again, and this one may be
    // installing something of its own.
    ref.listen(
      activeInstanceProvider(
        ServiceKey.truenas,
      ).select((instance) => instance?.id),
      (_, _) => unawaited(Future.microtask(_flow.attach)),
    );
    final status = ref.watch(truenasUpdateStatusProvider);
    // Null while nothing is in flight: the poller then stays off.
    final every = ref.watch(
      truenasInstallFlowProvider.select(truenasInstallPollEvery),
    );
    ref.listen<TrueNasInstallFlow>(truenasInstallFlowProvider, (_, next) {
      if (next is! TrueNasFlowBack) return;
      final version = next.version;
      SnackBarHelper.info(
        context,
        version == null ? 'TrueNAS is back' : 'TrueNAS is back on $version',
      );
      ref.read(truenasInstallFlowProvider.notifier).acknowledgeBack();
    });
    // Keyed by the interval: VisibilityPoller takes its first interval once,
    // so a new one (installing to restarting) needs a new poller.
    return VisibilityPoller(
      key: ValueKey(every),
      id: 'truenas-install',
      interval: every ?? const Duration(seconds: 5),
      enabled: every != null,
      onTick: () =>
          unawaited(ref.read(truenasInstallFlowProvider.notifier).poll()),
      child: TrueNasSectionScaffold(
        title: 'Update',
        // Downloading an install and restarting both end at the same gate
        // the power card draws: the probe's full-admin-only area, so a
        // scoped key that may read the status sees both controls dimmed
        // with the reason instead of failing into a Retry it can never win.
        capabilityAreas: {TrueNasCapabilityArea.power.key},
        body: TrueNasAsyncBody<TrueNasUpdateState?>(
          value: status,
          onRetry: () => ref.invalidate(truenasUpdateStatusProvider),
          skeleton: ListView(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            children: [AppSkeleton.detailBody()],
          ),
          data: (state) => ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.l,
              AppSpacing.gutter,
              FloatingNavBarMetrics.getScrollViewBottomPadding(context),
            ),
            children: [_UpdateBody(state: state)],
          ),
        ),
      ),
    );
  }
}

/// Picks the one card the page shows. An install in flight (or its failure,
/// or its restart) comes before what the status read says.
class _UpdateBody extends ConsumerWidget {
  const _UpdateBody({required this.state});

  final TrueNasUpdateState? state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flow = ref.watch(truenasInstallFlowProvider);
    final running = ref.watch(truenasRunningVersionProvider).asData?.value;
    return switch (flow) {
      TrueNasFlowInstalling(:final version, :final job) => _InstallingCard(
        version: version,
        job: job,
      ),
      TrueNasFlowFailed(:final version, :final reason, :final offer) =>
        _FailedCard(version: version, reason: reason, offer: offer),
      TrueNasFlowInstalled(:final version, :final refusal) => _RestartCard(
        version: version,
        running: running,
        refusal: refusal,
      ),
      TrueNasFlowRestarting(:final version, :final late) => _RestartCard(
        version: version,
        running: running,
        restarting: true,
        late: late,
      ),
      _ => switch (state) {
        final TrueNasUpdateAvailable offer => _AvailableCard(
          offer: offer,
          running: running,
        ),
        TrueNasUpdateRestartNeeded(:final version) => _RestartCard(
          version: version,
          running: running,
        ),
        _ => _StatusCard(state: state),
      },
    };
  }
}

/// The states with no action of their own: the Status row and, for a failed
/// check, its reason.
class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.state});

  final TrueNasUpdateState? state;

  @override
  Widget build(BuildContext context) {
    final reason = switch (state) {
      TrueNasUpdateCheckFailed(:final reason) => reason,
      _ => null,
    };
    final other = switch (state) {
      TrueNasUpdateOther(:final text) => text,
      _ => null,
    };
    return AppCard.surfaceOutlined(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TrueNasInfoRow(
            label: 'Status',
            value: updateLine(state)?.text ?? other,
          ),
          if (state is TrueNasUpdateCheckFailed)
            TrueNasInfoRow(label: 'Reason', value: reason),
        ],
      ),
    );
  }
}

class _AvailableCard extends ConsumerWidget {
  const _AvailableCard({required this.offer, required this.running});

  final TrueNasUpdateAvailable offer;
  final String? running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = offer.version;
    final notes = offer.releaseNotesUrl;
    return _Surface(
      children: [
        _ToneLine(
          text: version == null
              ? 'An update is available'
              : '$version is available',
          tone: StatusTone.info,
        ),
        if (version != null) ...[
          const SizedBox(height: AppSpacing.m),
          Text(
            running == null ? version : '$running to $version',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.weight(FontWeight.w600),
            textScaler: TextScaleMetrics.displayScalerOf(context),
          ),
        ],
        if (notes != null) ...[
          const SizedBox(height: AppSpacing.m),
          SettingsCard.grouped(
            title: 'Release notes',
            trailing: ExcludeSemantics(
              child: Icon(
                Symbols.open_in_new_rounded,
                size: DesignTokens.sizeIcon,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            onTap: () => _openNotes(context, ref, notes),
          ),
        ],
        const SizedBox(height: AppSpacing.m),
        Text(
          'TrueNAS downloads it and installs it beside the running system, and '
          'starts on it at the next restart, whenever that comes. Nothing stops '
          'until then; at that restart apps and shares are away for about 10 '
          'minutes.',
          style: _bodyStyle(context),
        ),
        const SizedBox(height: AppSpacing.l),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: trueNasGatedButton(
            ref: ref,
            area: TrueNasCapabilityArea.power.key,
            verbPhrase: 'download and install the update',
            onTap: () =>
                ref.read(truenasInstallFlowProvider.notifier).install(offer),
            builder: (context, onPressed, annotate) => FilledButton(
              onPressed: onPressed,
              child: annotate(const Text('Download and install')),
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _openNotes(BuildContext context, WidgetRef ref, String url) async {
  var opened = false;
  try {
    opened = await ref.read(browserOpenerProvider).open(Uri.parse(url));
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    SnackBarHelper.error(context, 'Could not open the release notes');
  }
}

class _InstallingCard extends StatelessWidget {
  const _InstallingCard({required this.version, required this.job});

  final String? version;
  final TrueNasInstallJob? job;

  @override
  Widget build(BuildContext context) {
    final percent = job?.percent;
    final verb =
        (job?.phase ?? TrueNasInstallPhase.installing) ==
            TrueNasInstallPhase.downloading
        ? 'Downloading'
        : 'Installing';
    final line = [
      version == null ? '$verb an update' : '$verb $version',
      if (percent != null) formatPercent(percent),
    ].join(dotSeparator);
    return _Surface(
      children: [
        _ToneLine(text: line, tone: StatusTone.info),
        const SizedBox(height: AppSpacing.l),
        LinearProgressIndicator(value: percent == null ? null : percent / 100),
        const SizedBox(height: AppSpacing.m),
        Text('Apps and shares keep running.', style: _bodyStyle(context)),
      ],
    );
  }
}

class _FailedCard extends ConsumerWidget {
  const _FailedCard({
    required this.version,
    required this.reason,
    required this.offer,
  });

  final String? version;
  final String reason;
  final TrueNasUpdateAvailable? offer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final retry = offer;
    return _Surface(
      children: [
        _ToneLine(
          text: version == null
              ? 'Could not install the update'
              : 'Could not install $version',
          tone: StatusTone.warning,
        ),
        const SizedBox(height: AppSpacing.m),
        Text(reason, style: _bodyStyle(context)),
        if (retry != null) ...[
          const SizedBox(height: AppSpacing.l),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: trueNasGatedButton(
              ref: ref,
              area: TrueNasCapabilityArea.power.key,
              verbPhrase: 'download and install the update',
              onTap: () =>
                  ref.read(truenasInstallFlowProvider.notifier).install(retry),
              builder: (context, onPressed, annotate) => FilledButton(
                style: remedyFillStyle(context),
                onPressed: onPressed,
                child: annotate(const Text('Retry')),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RestartCard extends ConsumerWidget {
  const _RestartCard({
    required this.version,
    required this.running,
    this.restarting = false,
    this.late = false,
    this.refusal,
  });

  final String? version;
  final String? running;
  final bool restarting;

  /// The restart has run past [truenasRestartPatience] without TrueNAS back.
  final bool late;

  /// TrueNAS answered a restart attempt by refusing it, in its own sentence.
  final String? refusal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = version == null
        ? 'The update is installed'
        : '$version is installed';
    return _Surface(
      children: [
        _ToneLine(
          text: restarting ? 'Restarting…' : 'Restart to finish the update',
          tone: StatusTone.info,
        ),
        if (late) ...[
          const SizedBox(height: AppSpacing.m),
          const _ToneLine(
            text:
                'TrueNAS has not come back after 15 minutes. Check it from a '
                'computer at home.',
            tone: StatusTone.warning,
          ),
          const SizedBox(height: AppSpacing.m),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => ref
                  .read(truenasInstallFlowProvider.notifier)
                  .stopRestartWait(),
              child: const Text('Check again'),
            ),
          ),
        ],
        if (refusal case final reason?) ...[
          const SizedBox(height: AppSpacing.m),
          const _ToneLine(
            text: 'TrueNAS refused to restart.',
            tone: StatusTone.warning,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(reason, style: _bodyStyle(context)),
        ],
        const SizedBox(height: AppSpacing.m),
        Text(
          installed,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.weight(FontWeight.w600),
          textScaler: TextScaleMetrics.displayScalerOf(context),
        ),
        if (!restarting) ...[
          const SizedBox(height: AppSpacing.m),
          Text(
            running == null
                ? 'TrueNAS runs its current version until it restarts.'
                : 'TrueNAS runs $running until it restarts.',
            style: _bodyStyle(context),
          ),
          const SizedBox(height: AppSpacing.l),
          Wrap(
            spacing: AppSpacing.m,
            runSpacing: AppSpacing.m,
            children: [
              trueNasGatedButton(
                ref: ref,
                area: TrueNasCapabilityArea.power.key,
                verbPhrase: 'restart TrueNAS',
                onTap: () => _confirmRestart(context, ref),
                builder: (context, onPressed, annotate) => FilledButton(
                  onPressed: onPressed,
                  child: annotate(const Text('Restart now')),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Later'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _confirmRestart(BuildContext context, WidgetRef ref) async {
    final ok = await showTrueNasRestartSheet(context, version: version);
    if (ok != true || !context.mounted) return;
    ref.read(truenasInstallFlowProvider.notifier).restart(version: version);
  }
}

/// The question asked before a restart, as a sheet. Not red: a restart is a
/// confirmation, and red means unreachable and nothing else.
Future<bool?> showTrueNasRestartSheet(
  BuildContext context, {
  String? version,
}) => AppBottomSheet.show<bool>(
  context: context,
  title: _restartTitle,
  builder: (_) => TrueNasRestartSheetBody(version: version),
);

/// The restart sheet drawn whole, for the catalog (a root-navigator modal is
/// not drawn there).
class TrueNasRestartSheet extends StatelessWidget {
  const TrueNasRestartSheet({super.key, this.version});

  final String? version;

  @override
  Widget build(BuildContext context) => AppBottomSheet(
    title: _restartTitle,
    showHandle: false,
    child: TrueNasRestartSheetBody(version: version),
  );
}

class TrueNasRestartSheetBody extends StatelessWidget {
  const TrueNasRestartSheetBody({super.key, this.version});

  final String? version;

  @override
  Widget build(BuildContext context) {
    final back = version == null
        ? 'It comes back on the new version.'
        : 'It comes back on $version.';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$back Apps, shares and virtual machines stop until then, usually '
          'about 10 minutes. Cupola reconnects by itself and says when TrueNAS '
          'is back.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.gutter),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Later'),
            ),
            const SizedBox(width: AppSpacing.m),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Restart now'),
            ),
          ],
        ),
      ],
    );
  }
}

/// The card every update state draws in: a surface with the content stacked.
class _Surface extends StatelessWidget {
  const _Surface({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard.surfaceOutlined(
    padding: const EdgeInsets.all(AppSpacing.gutter),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

/// A status dot and its line, in the tone's own ink.
class _ToneLine extends StatelessWidget {
  const _ToneLine({required this.text, required this.tone});

  final String text;
  final StatusTone tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = statusToneColor(scheme, tone);
    return Row(
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
          child: const SizedBox(width: 8, height: 8),
        ),
        const SizedBox(width: AppSpacing.m),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.labelLarge
                ?.weight(FontWeight.w600)
                .copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}

TextStyle? _bodyStyle(BuildContext context) => Theme.of(context)
    .textTheme
    .bodyMedium
    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
