/// The cards of a TrueNAS app's page under its header and actions: the update,
/// earlier versions, containers, ports, folders and notes. Split from
/// `truenas_app_detail_screen.dart`, which composes them.
library;

import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/truenas/domain/app_plain_text.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_detail_screen.dart';

/// The update card: `Update available`, the versions, the changelog as plain
/// text (four lines, then expandable), the stop sentence and the one action.
///
/// Its words name what moves. When the app's own version moves, the headline
/// is that version (`1.37.5 to 1.38.0`). When only TrueNAS's package moves, the
/// headline says so (`Package 1.6.58 to 1.6.59`) and a line says the app stays
/// at its version. While the next version loads, the headline is a shimmer,
/// never a version that can still change. When it fails, the card names the
/// package versions the app row already knows.
class TrueNasAppUpdateCard extends ConsumerWidget {
  final TrueNasApp app;
  final AsyncValue<TrueNasUpgradeSummary> summary;
  const TrueNasAppUpdateCard({
    super.key,
    required this.app,
    required this.summary,
  });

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
              const SizedBox(width: AppSpacing.s),
              Text(
                'Update available',
                style: theme.textTheme.labelSmall?.copyWith(color: blue),
              ),
            ],
          ),
          if (loading) ...[
            const SizedBox(height: AppSpacing.s),
            ShimmerPlaceholder.text(width: 180, height: 20),
          ] else if (headline != null) ...[
            const SizedBox(height: AppSpacing.s),
            Text(
              headline,
              style: theme.textTheme.titleMedium!.weight(FontWeight.w600),
            ),
          ],
          if (staysLine != null) ...[
            const SizedBox(height: AppSpacing.x2s),
            Text(
              staysLine,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
          if (changelog != null && changelog.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.l),
            Text(
              'From the changelog',
              style: theme.textTheme.labelSmall?.copyWith(
                color: CupolaThemeColors.of(context).dimText,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            _ExpandableText(
              text: changelog,
              style: theme.textTheme.bodySmall!.copyWith(color: muted),
              collapsedLines: 4,
            ),
          ],
          const SizedBox(height: AppSpacing.l),
          Text(
            '${app.title} stops while it updates, usually under a minute.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: AppSpacing.l),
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
class TrueNasAppEarlierVersionRow extends ConsumerWidget {
  final TrueNasApp app;
  final String version;
  const TrueNasAppEarlierVersionRow({
    super.key,
    required this.app,
    required this.version,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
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
            Symbols.history_rounded,
            size: DesignTokens.sizeIcon,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.l),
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
            Symbols.chevron_right_rounded,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// One row per container: its service name, its state word with the dot, and
/// its image in the mono face. Rows speak as one sentence.
class TrueNasAppContainersCard extends StatelessWidget {
  final String appName;
  final List<TrueNasAppContainer> containers;
  const TrueNasAppContainersCard({
    super.key,
    required this.appName,
    required this.containers,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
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
        const SizedBox(height: AppSpacing.x2s),
        TrueNasAppStateLine(
          word: containerStateWord(container.state),
          detail: container.image,
          detailMono: true,
        ),
      ],
    );
    final padding = const EdgeInsets.symmetric(vertical: AppSpacing.m);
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
              const SizedBox(width: AppSpacing.m),
              Icon(
                Symbols.chevron_right_rounded,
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
class TrueNasAppPortsCard extends StatelessWidget {
  final List<TrueNasAppPort> ports;
  const TrueNasAppPortsCard({super.key, required this.ports});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < ports.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
                child: Row(
                  children: [
                    Text(
                      '${ports[i].hostPort}',
                      style: theme.textTheme.bodyMedium!.mono,
                    ),
                    const SizedBox(width: AppSpacing.m),
                    Icon(
                      Symbols.arrow_forward_rounded,
                      size: DesignTokens.sizeIconXs,
                      color: muted,
                    ),
                    const SizedBox(width: AppSpacing.m),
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
class TrueNasAppFoldersCard extends StatelessWidget {
  final List<TrueNasAppFolder> folders;
  final bool showContainers;
  const TrueNasAppFoldersCard({
    super.key,
    required this.folders,
    required this.showContainers,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < folders.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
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
class TrueNasAppNotesCard extends StatefulWidget {
  final String notes;
  const TrueNasAppNotesCard({super.key, required this.notes});

  @override
  State<TrueNasAppNotesCard> createState() => _NotesCardState();
}

class _NotesCardState extends State<TrueNasAppNotesCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final first = appPlainFirstLine(widget.notes) ?? '';
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.xs,
      ),
      onTap: () => setState(() => _expanded = !_expanded),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
              child: Text(
                _expanded ? widget.notes : first,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
                maxLines: _expanded ? null : 1,
                overflow: _expanded ? null : TextOverflow.ellipsis,
              ),
            ),
          ),
          Icon(
            _expanded
                ? Symbols.expand_less_rounded
                : Symbols.expand_more_rounded,
            color: muted,
          ),
        ],
      ),
    );
  }
}
