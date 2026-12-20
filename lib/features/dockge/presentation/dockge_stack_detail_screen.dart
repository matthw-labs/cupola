import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/dockge/data/dockge_client.dart';
import 'package:cupola/features/dockge/domain/models/dockge_stack.dart';
import 'package:cupola/features/dockge/domain/models/dockge_stack_detail.dart';
import 'package:cupola/features/dockge/presentation/dockge_actions.dart';
import 'package:cupola/features/dockge/presentation/dockge_provider.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// What a command on [name] leaves out of date. Handed to the action wrapper as
/// a list rather than run from a callback holding a `ref`: an update takes
/// minutes, and the page that asked is routinely gone before it ends.
List<ProviderOrFamily> _staleAfterAction(String name) => [
  dockgeStackDetailProvider(name),
  dockgeServiceStatusProvider(name),
  dockgeStackListProvider,
  serviceKpiProvider(ServiceKey.dockge),
];

class DockgeStackDetailScreen extends ConsumerWidget {
  const DockgeStackDetailScreen({super.key, required this.name});

  final String name;

  void _refresh(WidgetRef ref) {
    for (final provider in _staleAfterAction(name)) {
      ref.invalidate(provider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Checked **before** the detail provider is read. This page is reachable by
    // deep link (`/dashboard/dockge/stacks/stack/<name>`, and every pre-tab
    // spelling still rewrites onto it), so it can be the first Dockge thing the
    // app builds on an install that was never set up. `dockgeClientProvider`
    // throws there, and a provider that throws is a failed provider scheduling
    // a retry with backoff for a condition no waiting changes.
    final isConfigured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.dockge);

    return AmbientScaffold(
      accent: ServiceKey.dockge.accent,
      appBar: GlassAppBar.inPage(
        pageTitle: name,
        actions: [
          if (isConfigured)
            IconButton(
              tooltip: 'Edit compose',
              icon: const Icon(Symbols.edit_note_rounded),
              onPressed: () =>
                  context.push(ServiceRoutes.dockgeStackEdit(name)),
            ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: isConfigured
            ? _StackDetailBody(name: name, onRefresh: _refresh)
            : TitledBody(
                title: name,
                child: const NotConfiguredPlaceholder(serviceName: 'Dockge'),
              ),
      ),
    );
  }
}

/// The detail itself, mounted only once Dockge is configured.
///
/// Its own widget rather than a branch inside [DockgeStackDetailScreen.build],
/// because `ref.watch` inside a conditional is still a watch: the provider has
/// to be unreachable, not merely undrawn.
class _StackDetailBody extends ConsumerWidget {
  const _StackDetailBody({required this.name, required this.onRefresh});

  final String name;
  final void Function(WidgetRef ref) onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(dockgeStackDetailProvider(name))
        .when(
          data: (detail) => _DetailBody(detail: detail, onRefresh: onRefresh),
          loading: () => TitledBody(
            title: name,
            child: const Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => TitledBody(
            title: name,
            child: AppErrorState(
              error: error,
              service: ServiceKey.dockge,
              onRetry: () => onRefresh(ref),
            ),
          ),
        );
  }
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.detail, required this.onRefresh});

  final DockgeStackDetail detail;
  final void Function(WidgetRef ref) onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(dockgeServiceStatusProvider(detail.name));

    return RefreshIndicator(
      onRefresh: () async {
        onRefresh(ref);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          0,
          AppSpacing.gutter,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          // The stack's name, and how it stands under it.
          PageTitle.flush(
            detail.name,
            summary: _StatusHeader(status: detail.status),
          ),
          _ActionBar(name: detail.name),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'Services',
            style: Theme.of(
              context,
            ).textTheme.titleSmall!.weight(FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.m),
          servicesAsync.when(
            data: (services) => _ServiceStatusList(services: services),
            loading: () => const ShimmerPlaceholder(height: 120),
            error: (error, _) =>
                AppErrorState.compact(error: error, service: ServiceKey.dockge),
          ),
          const SizedBox(height: AppSpacing.xl),
          _TerminalLog(stackName: detail.name),
        ],
      ),
    );
  }
}

class _StatusHeader extends StatelessWidget {
  const _StatusHeader({required this.status});

  final DockgeStackStatus status;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final statusColor = statusToneColor(colorScheme, status.tone);

    // The line under the stack's name: its state as a dot and a word, the
    // word in the dot's tone.
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.s),
        Text(
          status.label,
          style: AppType.meta
              .weight(FontWeight.w600)
              .copyWith(color: statusColor),
        ),
      ],
    );
  }
}

class _ActionBar extends ConsumerWidget {
  const _ActionBar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    // Six chips that used to be six palette colours (green Start, red Stop,
    // blue Update, amber Down), which put the whole status vocabulary on a row
    // of *controls*. A tone describes a state; nothing here has a state. Amber
    // on "Down" claimed a fault about an action the user is about to take on
    // purpose, and red says "unreachable", which is the one thing red means on
    // this canvas. So: the service accent for all six. Delete kept its red the
    // longest, on the theory that red on an action meant "cannot be undone";
    // it does not, and its confirmation says so in a sentence instead.
    final accent = ServiceTheme.onTint(
      ServiceKey.dockge.accent,
      surface: colorScheme.surface,
      tintAlpha: 0.12,
    );
    return Wrap(
      spacing: AppSpacing.m,
      runSpacing: AppSpacing.m,
      children: [
        _ActionChip(
          icon: Symbols.play_arrow_rounded,
          label: 'Start',
          color: accent,
          onTap: () => runDockgeStackAction(
            context,
            ref,
            (c) => c.startStack(name),
            'Started $name',
            'Could not start',
            invalidate: _staleAfterAction(name),
          ),
        ),
        _ActionChip(
          icon: Symbols.stop_rounded,
          label: 'Stop',
          color: accent,
          onTap: () => _confirmThenRun(
            context,
            ref,
            DockgeStackLifecycle.stop,
            (c) => c.stopStack(name),
            'Stopped $name',
            'Could not stop',
          ),
        ),
        _ActionChip(
          icon: Symbols.restart_alt_rounded,
          label: 'Restart',
          color: accent,
          onTap: () => _confirmThenRun(
            context,
            ref,
            DockgeStackLifecycle.restart,
            (c) => c.restartStack(name),
            'Restarted $name',
            'Could not restart',
          ),
        ),
        _ActionChip(
          icon: Symbols.system_update_alt_rounded,
          label: 'Update',
          color: accent,
          onTap: () => _confirmThenRun(
            context,
            ref,
            DockgeStackLifecycle.update,
            (c) => c.updateStack(name),
            'Updated $name',
            'Could not update',
          ),
        ),
        _ActionChip(
          icon: Symbols.arrow_downward_rounded,
          label: 'Down',
          color: accent,
          onTap: () => _confirmThenRun(
            context,
            ref,
            DockgeStackLifecycle.down,
            (c) => c.downStack(name),
            'Stack $name stopped and its containers removed',
            'Could not stop and remove $name',
          ),
        ),
        _ActionChip(
          icon: Symbols.delete_rounded,
          label: 'Delete stack',
          color: accent,
          onTap: () => _confirmDelete(context, ref),
        ),
      ],
    );
  }

  /// Asks before a command that interrupts the running stack, then runs it.
  ///
  /// These four fired on the tap while the same Stop and Restart on the Stacks
  /// list asked first: the page one level *deeper* was the careless one.
  /// Start stays a single tap: it adds, it interrupts nothing.
  Future<void> _confirmThenRun(
    BuildContext context,
    WidgetRef ref,
    DockgeStackLifecycle verb,
    Future<void> Function(DockgeClient client) action,
    String success,
    String failure,
  ) async {
    if (!await confirmDockgeLifecycle(context, verb, name)) return;
    if (!context.mounted) return;
    await runDockgeStackAction(
      context,
      ref,
      action,
      success,
      failure,
      invalidate: _staleAfterAction(name),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final result = await showAppConfirmDialog(
      context: context,
      title: 'Delete $name?',
      message:
          'This removes the stack and its compose files from Dockge. '
          'This cannot be undone.',
      confirmLabel: 'Delete stack',
    );
    if (!result.confirmed || !context.mounted) return;
    final ok = await runDockgeAction(
      context,
      ref,
      action: (c) => c.deleteStack(name),
      successMessage: 'Deleted $name',
      failureMessage: 'Could not delete',
      invalidate: [
        dockgeStackListProvider,
        serviceKpiProvider(ServiceKey.dockge),
      ],
    );
    if (ok && context.mounted) context.pop();
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color.withValues(alpha: 0.12),
      shape: RoundedSuperellipseBorder(
        borderRadius: AppRadius.borderRadiusChip,
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusChip,
        ),
        child: Container(
          // A finger's 44pt. The padding and a labelMedium line came to about
          // 34 (measured), so the chip met the floor only once the text had grown. The
          // floor wraps the padding, which hands the row a minimum it centres
          // its icon and label in.
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.l,
            vertical: AppSpacing.m,
          ),
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusChip,
              side: BorderSide(color: color.withValues(alpha: 0.4)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: DesignTokens.sizeIconXxs, color: color),
              const SizedBox(width: AppSpacing.s),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium!
                    .weight(FontWeight.w600)
                    .copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServiceStatusList extends StatelessWidget {
  const _ServiceStatusList({required this.services});

  final List<DockgeServiceStatus> services;

  @override
  Widget build(BuildContext context) {
    if (services.isEmpty) {
      return const AppEmptyState.compact(
        icon: Symbols.dns_rounded,
        title: 'No running services',
      );
    }
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      children: services.map((service) {
        // A container that is not running is not necessarily broken, and this
        // payload cannot tell a deliberate stop from a crash (decision 15). Red
        // asserted the crash on every one of them.
        final color = statusToneColor(
          colorScheme,
          service.isRunning ? StatusTone.success : StatusTone.neutral,
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.s),
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.l),
            decoration: ShapeDecoration(
              color: colorScheme.surface,
              shape: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusControl,
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Symbols.widgets_rounded,
                  size: DesignTokens.sizeIcon,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.row),
                Expanded(
                  child: Text(
                    service.serviceName,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium!.weight(FontWeight.w600),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.m,
                    vertical: AppSpacing.xs,
                  ),
                  decoration: ShapeDecoration(
                    color: color.withValues(alpha: 0.12),
                    shape: RoundedSuperellipseBorder(
                      borderRadius: AppRadius.borderRadiusChip,
                    ),
                  ),
                  child: Text(
                    service.statusLabel,
                    style: Theme.of(context).textTheme.labelSmall!
                        .weight(FontWeight.w600)
                        .copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Live tail of the stack's combined terminal (deploy/up/down logs).
class _TerminalLog extends ConsumerStatefulWidget {
  const _TerminalLog({required this.stackName});

  final String stackName;

  @override
  ConsumerState<_TerminalLog> createState() => _TerminalLogState();
}

class _TerminalLogState extends ConsumerState<_TerminalLog> {
  /// Hard caps so a long-running deploy can't grow the buffer without bound.
  static const int _maxChars = 64 * 1024;
  static const int _maxLines = 2000;

  /// Batch window: coalesce bursts of chunks into a single rebuild.
  static const Duration _flushInterval = Duration(milliseconds: 100);

  /// How close to the bottom still counts as "following" the tail.
  static const double _autoScrollThreshold = 24;

  String _text = '';
  final StringBuffer _pending = StringBuffer();
  StreamSubscription<DockgeTerminalOutput>? _sub;
  Timer? _flushTimer;
  final ScrollController _scroll = ScrollController();
  bool _autoScroll = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    final client = ref.read(dockgeClientProvider);
    final terminalName = client.combinedTerminalName(widget.stackName);
    // Re-join so Dockge streams the combined terminal to us.
    unawaited(client.joinCombinedTerminal(widget.stackName));
    _sub = client.terminalOutput.listen((output) {
      if (output.terminalName != terminalName) return;
      if (!mounted) return;
      _pending.write(output.data);
      // Throttle: rebuild at most once per [_flushInterval] instead of on
      // every chunk.
      _flushTimer ??= Timer(_flushInterval, _flush);
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    // Resume auto-scroll only while the user stays pinned near the bottom.
    _autoScroll =
        _scroll.position.pixels >=
        _scroll.position.maxScrollExtent - _autoScrollThreshold;
  }

  void _flush() {
    _flushTimer = null;
    if (!mounted || _pending.isEmpty) return;
    final combined = _capBuffer(_text + _pending.toString());
    _pending.clear();
    setState(() => _text = combined);
    if (_autoScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  /// Keeps only the tail of the log, trimming from the head to stay within the
  /// character and line caps.
  static String _capBuffer(String text) {
    var result = text;
    if (result.length > _maxChars) {
      result = result.substring(result.length - _maxChars);
    }
    final newlines = '\n'.allMatches(result).length;
    if (newlines > _maxLines) {
      var cut = 0;
      var toDrop = newlines - _maxLines;
      while (toDrop > 0) {
        final idx = result.indexOf('\n', cut);
        if (idx < 0) break;
        cut = idx + 1;
        toDrop--;
      }
      result = result.substring(cut);
    }
    return result;
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _sub?.cancel();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Log',
          style: Theme.of(
            context,
          ).textTheme.titleSmall!.weight(FontWeight.w600),
        ),
        const SizedBox(height: AppSpacing.m),
        Container(
          height: 220,
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.l),
          decoration: ShapeDecoration(
            color: AppColors.plateWell,
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusControl,
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: text.isEmpty
              ? Center(
                  child: Text(
                    'No output yet. Run an action to see logs.',
                    // The plate's own secondary ink, like the log body's beside
                    // it: this panel is the plate's well, dark in both themes,
                    // so the theme's dim ink does not apply. It measured 3.3:1
                    // on the well in the light theme; the plate's measures
                    // 7.3:1.
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(
                      color: AppColors.plateDimInk,
                    ),
                  ),
                )
              : SingleChildScrollView(
                  controller: _scroll,
                  child: SelectableText(
                    text,
                    // Container logs are read in columns, so this goes through
                    // `.mono` rather than the 'monospace' alias that silently
                    // falls back to a proportional face on iOS/macOS.
                    // `bodySmall`'s 1.40 leading is what keeps a dense tail
                    // scannable. The panel behind it is the plate's well,
                    // dark in both themes, so the text is the plate's primary
                    // ink and not a theme ink.
                    style: Theme.of(context).textTheme.bodySmall!.mono.copyWith(
                      color: AppColors.plateInk,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
