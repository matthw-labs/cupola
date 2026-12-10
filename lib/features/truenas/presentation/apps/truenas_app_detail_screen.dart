import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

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
import 'package:cupola/core/utils/service_routes.dart';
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
                    padding: EdgeInsets.all(AppSpacing.xl),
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
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.lg,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        _Header(app: app),
        const SizedBox(height: AppSpacing.md),
        _Actions(app: app, portals: portals),
        if (portals.length > 1) ...[
          const SizedBox(height: AppSpacing.md),
          const SectionHeader.flush(title: 'Portals', showChevron: false),
          const SizedBox(height: AppSpacing.sm),
          for (final entry in portals)
            AppCard.surfaceOutlined(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              onTap: () => _openPortal(context, entry.value),
              child: Row(
                children: [
                  const Icon(
                    Icons.open_in_new_rounded,
                    size: DesignTokens.sizeIconXs,
                  ),
                  const SizedBox(width: AppSpacing.sm),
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
          const SizedBox(height: AppSpacing.md),
          _UpdateCard(
            app: app,
            summary: ref.watch(truenasAppUpgradeSummaryProvider(app.name)),
          ),
        ],
        if (earlier != null) ...[
          const SizedBox(height: AppSpacing.md),
          const SectionHeader.flush(
            title: 'Earlier versions',
            showChevron: false,
          ),
          const SizedBox(height: AppSpacing.sm),
          _EarlierVersionRow(app: app, version: earlier),
        ],
        if (app.containers.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          const SectionHeader.flush(title: 'Containers', showChevron: false),
          const SizedBox(height: AppSpacing.sm),
          _ContainersCard(appName: app.name, containers: app.containers),
        ],
        if (app.ports.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          const SectionHeader.flush(title: 'Ports', showChevron: false),
          const SizedBox(height: AppSpacing.sm),
          _PortsCard(ports: app.ports),
        ],
        if (app.folders.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          const SectionHeader.flush(title: 'Folders', showChevron: false),
          const SizedBox(height: AppSpacing.sm),
          _FoldersCard(
            folders: app.folders,
            showContainers: app.containers.length > 1,
          ),
        ],
        if (app.notes != null) ...[
          const SizedBox(height: AppSpacing.md),
          const SectionHeader.flush(title: 'Notes', showChevron: false),
          const SizedBox(height: AppSpacing.sm),
          _NotesCard(notes: appPlainText(app.notes!)),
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
          const SizedBox(width: AppSpacing.md),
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
                const SizedBox(height: 2),
                _StateLine(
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
        padding: const EdgeInsets.only(top: 2),
        child: ShimmerPlaceholder.text(
          width: 180,
          height: size * (style.height ?? 1.3),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2),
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
                stopping ? Icons.stop_rounded : Icons.play_arrow_rounded,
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
                  Icons.open_in_new_rounded,
                  size: DesignTokens.sizeIconXs,
                ),
              ],
            ),
          )
        : null;

    final more = PopupMenuButton<AppAction>(
      tooltip: 'More',
      // A 24 pt icon with 10 pt around it is a 44 pt target.
      padding: const EdgeInsets.all(10),
      icon: const Icon(Icons.more_vert_rounded),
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
              const SizedBox(width: AppSpacing.sm),
              more,
            ],
          ),
          if (open != null) ...[const SizedBox(height: AppSpacing.sm), open],
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: lifecycle),
        if (open != null) ...[
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: open),
        ],
        more,
      ],
    );
  }
}

/// The update card: `Update available`, the versions, the changelog as plain
/// text (four lines, then expandable), the stop sentence and the one action.
///
/// Its words name what moves. When the app's own version moves, the headline
/// is that version (`1.37.5 to 1.38.0`). When only TrueNAS's package moves, the
/// headline says so (`Package 1.6.58 to 1.6.59`) and a line says the app stays
/// at its version. While the next version loads, the headline is a shimmer,
/// never a version that can still change. When it fails, the card names the
/// package versions the app row already knows.
class _UpdateCard extends ConsumerWidget {
  final TrueNasApp app;
  final AsyncValue<TrueNasUpgradeSummary> summary;
  const _UpdateCard({required this.app, required this.summary});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final loaded = summary.asData?.value;
    final loading = loaded == null && summary.isLoading;
    final installedApp = app.appVersion;
    final installedPackage = app.version;

    // The versions line, the dim line under it, and the action's words.
    String? headline;
    String? staysLine;
    String buttonLabel = 'Update';
    if (loaded != null) {
      final nextApp = loaded.upgradeAppVersion;
      final nextPackage = loaded.upgradeVersion;
      final appMoves =
          nextApp != null && installedApp != null && nextApp != installedApp;
      if (appMoves) {
        headline = '$installedApp to $nextApp';
        buttonLabel = 'Update to $nextApp';
      } else {
        if (installedPackage != null && nextPackage != null) {
          headline = 'Package $installedPackage to $nextPackage';
        }
        if (nextPackage != null) {
          buttonLabel = 'Update package to $nextPackage';
        }
        if (installedApp != null && nextApp != null) {
          staysLine = '${app.title} itself stays at $installedApp.';
        }
      }
    } else if (!loading) {
      // The summary failed: the package versions the app row already knows.
      final to = app.latestVersion;
      if (installedPackage != null && to != null) {
        headline = 'Package $installedPackage to $to';
        buttonLabel = 'Update package to $to';
      }
    }

    final changelog = loaded?.changelog == null
        ? null
        : appPlainText(loaded!.changelog!);
    final blue = statusToneColor(theme.colorScheme, StatusTone.info);

    return AppCard.surfaceOutlined(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: blue, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                'Update available',
                style: theme.textTheme.labelSmall?.copyWith(color: blue),
              ),
            ],
          ),
          if (loading) ...[
            const SizedBox(height: 6),
            ShimmerPlaceholder.text(width: 180, height: 20),
          ] else if (headline != null) ...[
            const SizedBox(height: 6),
            Text(
              headline,
              style: theme.textTheme.titleMedium!.weight(FontWeight.w600),
            ),
          ],
          if (staysLine != null) ...[
            const SizedBox(height: 2),
            Text(
              staysLine,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
          if (changelog != null && changelog.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'From the changelog',
              style: theme.textTheme.labelSmall?.copyWith(
                color: CupolaThemeColors.of(context).dimText,
              ),
            ),
            const SizedBox(height: 4),
            _ExpandableText(
              text: changelog,
              style: theme.textTheme.bodySmall!.copyWith(color: muted),
              collapsedLines: 4,
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Text(
            '${app.title} stops while it updates, usually under a minute.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: trueNasGatedButton(
              ref: ref,
              area: TrueNasCapabilityArea.apps.key,
              verbPhrase: 'upgrade apps',
              onTap: () => appLifecycleAction(
                context,
                ref,
                app: app,
                action: AppAction.upgrade,
              ),
              builder: (context, onPressed, annotate) => FilledButton(
                onPressed: onPressed,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  visualDensity: VisualDensity.standard,
                ),
                child: annotate(Text(buttonLabel)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A changelog or any long plain text: [collapsedLines] lines, then a
/// `Show more` target that reveals the rest. The toggle only appears when the
/// text does overflow.
class _ExpandableText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final int collapsedLines;
  const _ExpandableText({
    required this.text,
    required this.style,
    required this.collapsedLines,
  });

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: widget.collapsedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();
        final collapsed = overflows && !_expanded;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: widget.style,
              maxLines: collapsed ? widget.collapsedLines : null,
              overflow: collapsed ? TextOverflow.ellipsis : null,
            ),
            if (overflows)
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                  visualDensity: VisualDensity.standard,
                ),
                child: Text(_expanded ? 'Show less' : 'Show more'),
              ),
          ],
        );
      },
    );
  }
}

/// What a rollback keeps, and the version the app runs now when the server
/// said it. The rollback list speaks in the catalog's versions, so `Now` names
/// that same number, not the header's `<upstream>_<catalog>` line.
String _rollbackSubtitle(TrueNasApp app) {
  const keeps = "the app's data stays as it is";
  final now = app.version;
  return now == null
      ? "The app's data stays as it is"
      : 'Now $now$dotSeparator$keeps';
}

/// `Go back to <version>` with what it keeps. Opens the question first.
class _EarlierVersionRow extends ConsumerWidget {
  final TrueNasApp app;
  final String version;
  const _EarlierVersionRow({required this.app, required this.version});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      onTap: () {
        if (!trueNasWriteAllowed(
          context,
          ref,
          area: TrueNasCapabilityArea.apps.key,
          verbPhrase: 'go back to an earlier version',
        )) {
          return;
        }
        appRollbackAction(context, ref, app: app, version: version);
      },
      child: Row(
        children: [
          Icon(
            Icons.history_rounded,
            size: DesignTokens.sizeIcon,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Go back to package $version',
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  _rollbackSubtitle(app),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// One row per container: its service name, its state word with the dot, and
/// its image in the mono face. Rows speak as one sentence.
class _ContainersCard extends StatelessWidget {
  final String appName;
  final List<TrueNasAppContainer> containers;
  const _ContainersCard({required this.appName, required this.containers});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < containers.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            _ContainerRow(
              appName: appName,
              container: containers[i],
              theme: theme,
            ),
          ],
        ],
      ),
    );
  }
}

/// One container: its name and state, and a chevron to its Logs page. A row
/// the server sent no id for has nothing to open, so it draws no chevron.
class _ContainerRow extends StatelessWidget {
  const _ContainerRow({
    required this.appName,
    required this.container,
    required this.theme,
  });

  final String appName;
  final TrueNasAppContainer container;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final id = container.id;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          container.serviceName,
          style: theme.textTheme.bodyMedium,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        _StateLine(
          word: containerStateWord(container.state),
          detail: container.image,
          detailMono: true,
        ),
      ],
    );
    final padding = const EdgeInsets.symmetric(vertical: AppSpacing.sm);
    if (id == null) {
      return MergeSemantics(
        child: Padding(padding: padding, child: text),
      );
    }
    // One node for the whole row: the sentence, a button, and what it does.
    // The parts beneath are excluded, so a screen reader never reads them twice.
    final sentence = [
      container.serviceName,
      containerStateWord(container.state).label,
      container.image,
    ].where((part) => part.isNotEmpty).join(', ');
    void open() => context.push(ServiceRoutes.truenasAppLogs(appName, id));
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: sentence,
      hint: 'Opens its log',
      onTap: open,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: padding,
          child: Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: AppSpacing.sm),
              Icon(
                Icons.chevron_right_rounded,
                size: DesignTokens.sizeIconXs,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `host → container · protocol`, the host side first. Port numbers are
/// machine strings, so they take the mono face, never tabular figures.
class _PortsCard extends StatelessWidget {
  final List<TrueNasAppPort> ports;
  const _PortsCard({required this.ports});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < ports.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  children: [
                    Text(
                      '${ports[i].hostPort}',
                      style: theme.textTheme.bodyMedium!.mono,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: DesignTokens.sizeIconXs,
                      color: muted,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        ports[i].protocol == null
                            ? '${ports[i].containerPort}'
                            : '${ports[i].containerPort}$dotSeparator${ports[i].protocol}',
                        style: theme.textTheme.labelSmall!.mono.copyWith(
                          color: muted,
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
    );
  }
}

/// A folder's host path in the mono face, `as <container path>`, and
/// `read only` when mounted so. TrueNAS's own volume reads `App data` and
/// says it is kept by TrueNAS. With [showContainers] (an app of more than one
/// container) each line starts with the container that mounts it.
class _FoldersCard extends StatelessWidget {
  final List<TrueNasAppFolder> folders;
  final bool showContainers;
  const _FoldersCard({required this.folders, required this.showContainers});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < folders.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: _FolderLine(
                  folder: folders[i],
                  muted: muted,
                  showContainers: showContainers,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FolderLine extends StatelessWidget {
  final TrueNasAppFolder folder;
  final Color muted;
  final bool showContainers;
  const _FolderLine({
    required this.folder,
    required this.muted,
    required this.showContainers,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.labelSmall!.copyWith(color: muted);
    final owners = showContainers ? folder.containersLabel : null;
    final detail = Text.rich(
      TextSpan(
        style: small,
        children: [
          if (owners != null) TextSpan(text: '$owners$dotSeparator'),
          const TextSpan(text: 'as '),
          TextSpan(text: folder.destination, style: small.mono),
          if (folder.readOnly) TextSpan(text: '${dotSeparator}read only'),
          if (folder.keptByTrueNas)
            TextSpan(text: '${dotSeparator}kept by TrueNAS'),
          if (folder.keptByDocker)
            TextSpan(text: '${dotSeparator}kept by Docker'),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (folder.keptByTrueNas)
          Text('App data', style: theme.textTheme.bodyMedium)
        else if (folder.keptByDocker)
          // An anonymous volume's id is 64 hex characters that say nothing,
          // so it reads as the kind of volume it is.
          Text(
            folder.isAnonymousVolume
                ? 'Docker volume'
                : 'Docker volume ${folder.dockerVolume}',
            style: theme.textTheme.bodyMedium,
          )
        // No ellipsis: the path is what tells two folders apart, so it
        // wraps onto as many lines as it needs.
        else
          Text(folder.source, style: theme.textTheme.bodyMedium!.mono),
        detail,
      ],
    );
  }
}

/// The notes: the first line, and a tap shows all of them. Plain text only.
class _NotesCard extends StatefulWidget {
  final String notes;
  const _NotesCard({required this.notes});

  @override
  State<_NotesCard> createState() => _NotesCardState();
}

class _NotesCardState extends State<_NotesCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final first = appPlainFirstLine(widget.notes) ?? '';
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      onTap: () => setState(() => _expanded = !_expanded),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Text(
                _expanded ? widget.notes : first,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
                maxLines: _expanded ? null : 1,
                overflow: _expanded ? null : TextOverflow.ellipsis,
              ),
            ),
          ),
          Icon(
            _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            color: muted,
          ),
        ],
      ),
    );
  }
}

/// A state word with its tone dot, then a detail in the muted line.
class _StateLine extends StatelessWidget {
  final TrueNasWord word;
  final String detail;
  final bool detailMono;

  /// Whether the line may wrap onto a second line (the header, at large text)
  /// instead of ending in an ellipsis (a list row).
  final bool wrap;
  const _StateLine({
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
        const SizedBox(width: 6),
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
