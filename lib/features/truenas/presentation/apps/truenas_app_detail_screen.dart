import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/truenas/domain/app_plain_text.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_actions.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_screen.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_detail_cards.dart';

class TrueNasAppDetailScreen extends ConsumerWidget {
  final String name;
  const TrueNasAppDetailScreen({super.key, required this.name});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(truenasAppProvider(name));
    // The title is the app's name, never its id. Until the app loads, the
    // apps list answers when it is already alive (arriving from the list):
    // it is watched only where it exists, so this page never starts a list
    // read of its own, and a cold deep link shows the route's name.
    final listedTitle = ref.exists(truenasAppsProvider)
        ? ref
              .watch(truenasAppsProvider)
              .asData
              ?.value
              .where((item) => item.name == name)
              .firstOrNull
              ?.title
        : null;
    final knownTitle = app.asData?.value?.title ?? listedTitle;

    return TrueNasSectionScaffold(
      title: knownTitle ?? name,
      capabilityAreas: {TrueNasCapabilityArea.apps.key},
      body: TrueNasAsyncBody(
        value: app,
        onRetry: () => ref.invalidate(truenasAppProvider(name)),
        data: (data) => data == null
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.all(AppSpacing.x2l),
                    child: Text('App not found.'),
                  ),
                ],
              )
            : _AppDetailBody(app: data),
      ),
    );
  }
}

/// Opens an app portal, refusing anything that is not a web address.
///
/// App portals are strings the *server* chose: a compromised TrueNAS, or just
/// a hostile chart in a third-party catalog, controls both the label and the
/// target. Handing them straight to `launchUrl` let a tile reading "Web UI"
/// fire `intent://`, `file://` or `tel:` from Cupola's context. A portal is a
/// web address; anything that isn't http/https is refused.
///
/// The allowlist itself is [UrlUtils.isLaunchableWebUri], shared with the
/// Seerr-supplied trailer URLs that need the identical guard for the identical
/// reason.
Future<void> _openPortal(BuildContext context, String rawUrl) async {
  // `Uri.tryParse` rather than `Uri.parse`: a portal string that isn't a URI at
  // all threw FormatException straight out of the tap handler.
  final uri = Uri.tryParse(rawUrl.trim());
  if (!UrlUtils.isLaunchableWebUri(uri)) {
    SnackBarHelper.error(context, 'Portal link is not a web address');
    return;
  }
  try {
    final launched = await launchUrl(
      uri!,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      SnackBarHelper.error(context, 'Nothing on this device can open $rawUrl');
    }
  } catch (e) {
    // launchUrl throws PlatformException when no handler is installed.
    if (context.mounted) {
      SnackBarHelper.error(
        context,
        'Could not open the portal link.',
        detail: e,
      );
    }
  }
}

/// The newest version an app can go back to: the list is oldest first, so
/// its last entry. Null when there is none.
String? appNewestEarlierVersion(List<String>? versions) =>
    versions == null || versions.isEmpty ? null : versions.last;

/// The state's version line: the installed version, then `up to date` when
/// no update is waiting (an update has its own card).
String _versionLine(TrueNasApp app) => [
  ?(app.appVersion ?? app.humanVersion),
  if (!app.upgradeAvailable) 'up to date',
].join(dotSeparator);

class _AppDetailBody extends ConsumerWidget {
  final TrueNasApp app;
  const _AppDetailBody({required this.app});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The middleware refuses a rollback only for a STOPPED app
    // (plugins/apps/rollback.py:38, release/25.10.9 and release/25.04.2.6).
    final earlier = app.isStopped
        ? null
        : appNewestEarlierVersion(switch (ref.watch(
            truenasAppRollbackVersionsProvider(app.name),
          )) {
            AsyncData(:final value) => value,
            _ => null,
          });
    final portals = app.portals.entries.toList(growable: false);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.l,
        AppSpacing.gutter,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        _Header(app: app),
        const SizedBox(height: AppSpacing.l),
        _Actions(app: app, portals: portals),
        if (portals.length > 1) ...[
          const SizedBox(height: AppSpacing.l),
          const SectionHeader.flush(title: 'Portals', showChevron: false),
          const SizedBox(height: AppSpacing.m),
          for (final entry in portals)
            AppCard.surfaceOutlined(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.l,
                vertical: AppSpacing.xs,
              ),
              onTap: () => _openPortal(context, entry.value),
              child: Row(
                children: [
                  const Icon(
                    Symbols.open_in_new_rounded,
                    size: DesignTokens.sizeIconXs,
                  ),
                  const SizedBox(width: AppSpacing.m),
                  Expanded(
                    child: Text(
                      entry.key,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  Text(
                    entry.value,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
        ],
        if (app.upgradeAvailable) ...[
          const SizedBox(height: AppSpacing.l),
          TrueNasAppUpdateCard(
            app: app,
            summary: ref.watch(truenasAppUpgradeSummaryProvider(app.name)),
          ),
        ],
        if (earlier != null) ...[
          const SizedBox(height: AppSpacing.l),
          const SectionHeader.flush(
            title: 'Earlier versions',
            showChevron: false,
          ),
          const SizedBox(height: AppSpacing.m),
          TrueNasAppEarlierVersionRow(app: app, version: earlier),
        ],
        if (app.containers.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.l),
          const SectionHeader.flush(title: 'Containers', showChevron: false),
          const SizedBox(height: AppSpacing.m),
          TrueNasAppContainersCard(
            appName: app.name,
            containers: app.containers,
          ),
        ],
        if (app.ports.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.l),
          const SectionHeader.flush(title: 'Ports', showChevron: false),
          const SizedBox(height: AppSpacing.m),
          TrueNasAppPortsCard(ports: app.ports),
        ],
        if (app.folders.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.l),
          const SectionHeader.flush(title: 'Folders', showChevron: false),
          const SizedBox(height: AppSpacing.m),
          TrueNasAppFoldersCard(
            folders: app.folders,
            showContainers: app.containers.length > 1,
          ),
        ],
        if (app.notes != null) ...[
          const SizedBox(height: AppSpacing.l),
          const SectionHeader.flush(title: 'Notes', showChevron: false),
          const SizedBox(height: AppSpacing.m),
          TrueNasAppNotesCard(notes: appPlainText(app.notes!)),
        ],
      ],
    );
  }
}

/// The app's icon, name, and its state line: the word with its tone dot, the
/// version, and `up to date` when nothing waits.
class _Header extends StatelessWidget {
  final TrueNasApp app;
  const _Header({required this.app});

  @override
  Widget build(BuildContext context) {
    return AppCard.surfaceOutlined(
      child: Row(
        children: [
          AppIcon(iconUrl: app.iconUrl, size: 48),
          const SizedBox(width: AppSpacing.l),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  app.title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleMedium!.weight(FontWeight.w600),
                ),
                const SizedBox(height: AppSpacing.x2s),
                TrueNasAppStateLine(
                  word: appStateWord(app.state),
                  detail: _versionLine(app),
                  wrap: true,
                ),
                if (app.isRunning) _ResourceLine(name: app.name),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How long the resource line shimmers while the first figures are awaited.
/// Past it, nothing is drawn until the first frame arrives.
const _resourceLineShimmer = Duration(seconds: 10);

/// The running app's figures, one line in the dim data voice:
/// `CPU 3% · Memory 612 MB · Network 1.2 MB/s`. Extra information, not a
/// fault: a failed or refused stream draws nothing at all.
class _ResourceLine extends ConsumerStatefulWidget {
  const _ResourceLine({required this.name});

  final String name;

  @override
  ConsumerState<_ResourceLine> createState() => _ResourceLineState();
}

class _ResourceLineState extends ConsumerState<_ResourceLine> {
  /// Set once the shimmer has run its [_resourceLineShimmer]: from then until
  /// the first frame, the line draws nothing.
  bool _waitedLongEnough = false;
  Timer? _patience;

  /// The last figures shown. The subscription lives only while the page is on
  /// screen, so a new one starts with no value: until its first frame the line
  /// keeps these instead of shimmering.
  bool _hasLast = false;
  TrueNasAppStats? _last;

  @override
  void initState() {
    super.initState();
    _patience = Timer(_resourceLineShimmer, () {
      if (mounted) setState(() => _waitedLongEnough = true);
    });
  }

  @override
  void dispose() {
    _patience?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = AppTheme.data(
      theme.brightness,
    ).copyWith(color: CupolaThemeColors.of(context).dimText);
    // Only while the page is live: a pushed page, a hidden tab or a
    // backgrounded app drops the subscription (and the socket's ping with it).
    final live = watchPageActivity(context, ref).isLive;
    final stats = live ? ref.watch(truenasAppStatsProvider(widget.name)) : null;
    if (stats != null && stats.hasError) return const SizedBox.shrink();
    if (stats != null && stats.hasValue) {
      _hasLast = true;
      _last = stats.requireValue;
    }
    if (!_hasLast) {
      if (_waitedLongEnough) return const SizedBox.shrink();
      // The line's own height, so the card does not jump when the figures land.
      final size = style.fontSize ?? 12;
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.x2s),
        child: ShimmerPlaceholder.text(
          width: 180,
          height: size * (style.height ?? 1.3),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.x2s),
      // Wraps at its separators and never cuts a figure: no ellipsis.
      child: Text(_resourceLine(_last), style: style),
    );
  }
}

/// The figures of [stats] in the header's order. A figure the event lacks is
/// an em dash, never a zero.
String _resourceLine(TrueNasAppStats? stats) {
  final cpu = formatPercent(stats?.cpuPercent ?? double.nan);
  final memoryBytes = stats?.memoryBytes;
  final memory = memoryBytes == null ? '—' : formatSize(memoryBytes);
  final network = stats?.networkBytesPerSecond;
  final networkText = network == null ? '—' : formatBytesPerSecond(network);
  return [
    'CPU$unitSpace$cpu',
    'Memory$unitSpace$memory',
    'Network$unitSpace$networkText',
  ].join(dotSeparator);
}

/// Start or stop, the app's web page, and Delete in an overflow menu. Start
/// and stop keep their confirmation (stop asks, start runs at once).
class _Actions extends ConsumerWidget {
  final TrueNasApp app;
  final List<MapEntry<String, String>> portals;
  const _Actions({required this.app, required this.portals});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stopping = app.isRunning;
    // Past 130% text the buttons stack full width, one under the other, as the
    // brand book stacks FaultCard's actions: a label is never clipped.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;

    final lifecycle = trueNasGatedButton(
      ref: ref,
      area: TrueNasCapabilityArea.apps.key,
      verbPhrase: 'start or stop apps',
      onTap: () => appLifecycleAction(
        context,
        ref,
        app: app,
        action: stopping ? AppAction.stop : AppAction.start,
      ),
      builder: (context, onPressed, annotate) => OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          visualDensity: VisualDensity.standard,
        ),
        child: annotate(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                stopping ? Symbols.stop_rounded : Symbols.play_arrow_rounded,
                size: DesignTokens.sizeIconXs,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(stopping ? 'Stop' : 'Start'),
            ],
          ),
        ),
      ),
    );

    final open = portals.length == 1
        ? OutlinedButton(
            onPressed: () => _openPortal(context, portals.single.value),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(44, 44),
              visualDensity: VisualDensity.standard,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Wraps rather than ends in an ellipsis: the whole name stays.
                Flexible(child: Text('Open ${app.title}')),
                const SizedBox(width: AppSpacing.xs),
                const Icon(
                  Symbols.open_in_new_rounded,
                  size: DesignTokens.sizeIconXs,
                ),
              ],
            ),
          )
        : null;

    final more = PopupMenuButton<AppAction>(
      tooltip: 'More',
      // A 24 pt icon with 10 pt around it is a 44 pt target.
      padding: const EdgeInsets.all(AppSpacing.row),
      icon: const Icon(Symbols.more_vert_rounded),
      onSelected: (action) async {
        if (!trueNasWriteAllowed(
          context,
          ref,
          area: TrueNasCapabilityArea.apps.key,
          verbPhrase: 'delete apps',
        )) {
          return;
        }
        final deleted = await appLifecycleAction(
          context,
          ref,
          app: app,
          action: action,
        );
        // The app is gone: leave its page rather than show "not found".
        if (deleted && context.mounted) {
          Navigator.of(context).maybePop();
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: AppAction.delete,
          child: trueNasGatedMenuLabel(
            ref: ref,
            area: TrueNasCapabilityArea.apps.key,
            text: 'Delete app',
          ),
        ),
      ],
    );

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: lifecycle),
              const SizedBox(width: AppSpacing.m),
              more,
            ],
          ),
          if (open != null) ...[const SizedBox(height: AppSpacing.m), open],
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: lifecycle),
        if (open != null) ...[
          const SizedBox(width: AppSpacing.m),
          Expanded(child: open),
        ],
        more,
      ],
    );
  }
}

/// A state word with its tone dot, then a detail in the muted line.
class TrueNasAppStateLine extends StatelessWidget {
  final TrueNasWord word;
  final String detail;
  final bool detailMono;

  /// Whether the line may wrap onto a second line (the header, at large text)
  /// instead of ending in an ellipsis (a list row).
  final bool wrap;
  const TrueNasAppStateLine({
    super.key,
    required this.word,
    required this.detail,
    this.detailMono = false,
    this.wrap = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = statusToneColor(
      theme.colorScheme,
      word.tone ?? StatusTone.neutral,
    );
    final muted = theme.colorScheme.onSurfaceVariant;
    final style = theme.textTheme.labelSmall?.copyWith(color: muted);
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.s),
        Flexible(
          child: Text.rich(
            TextSpan(
              style: theme.textTheme.labelSmall?.copyWith(color: color),
              children: [
                TextSpan(text: word.label),
                TextSpan(text: dotSeparator, style: style),
                TextSpan(text: detail, style: detailMono ? style?.mono : style),
              ],
            ),
            overflow: wrap ? null : TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
