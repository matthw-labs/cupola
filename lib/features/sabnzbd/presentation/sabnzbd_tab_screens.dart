import 'package:go_router/go_router.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/domain/models/sabnzbd_models.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_actions.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_overview_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';

enum _SabnzbdHistoryFilter {
  all('All'),
  completed('Completed'),
  failed('Failed');

  const _SabnzbdHistoryFilter(this.label);

  final String label;
}

/// The recent window returned by SABnzbd's history endpoint.
///
/// The client currently requests twenty rows and the response model does not
/// carry a total. This screen therefore never calls the result "all history"
/// and never prints a total inferred from the page in hand.
class SabnzbdHistoryScreen extends ConsumerStatefulWidget {
  const SabnzbdHistoryScreen({
    super.key,
    this.topPadding = 0,
    this.jobId,
    this.jobInstance,
  });

  final String? jobId;
  final String? jobInstance;

  final double topPadding;

  @override
  ConsumerState<SabnzbdHistoryScreen> createState() =>
      _SabnzbdHistoryScreenState();
}

class _SabnzbdHistoryScreenState extends ConsumerState<SabnzbdHistoryScreen> {
  _SabnzbdHistoryFilter _filter = _SabnzbdHistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.sabnzbd),
      ),
    );
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.sabnzbd);
    }

    final instance = ref.watch(activeInstanceProvider(ServiceKey.sabnzbd));
    final job = instance?.id == widget.jobInstance ? widget.jobId : null;
    final source = job == null
        ? sabnzbdHistoryProvider
        : sabnzbdOverviewHistoryPageProvider;
    final history = ref.watch(source);
    final page = AsyncValueWidget<List<SabnzbdHistorySlot>>(
      value: history,
      serviceName: 'SABnzbd history',
      loadingLabel: 'Loading recent SABnzbd history',
      onRetry: () => ref.invalidate(source),
      skeleton: const ListRowsShimmer(count: 6),
      data: (items) => _historyBody(items, job, () => ref.invalidate(source)),
    );
    return AmbientScaffold(
      accent: ServiceKey.sabnzbd.accent,
      body: Column(
        children: [
          // The host's two bands and the status bar the upper one consumes:
          // this page has no `SafeArea` and no app bar to take the inset off.
          SizedBox(
            height: widget.topPadding + MediaQuery.paddingOf(context).top,
          ),
          if (job != null)
            TextButton(
              onPressed: () => context.go(ServiceRoutes.sabnzbdHistory),
              child: const Text('Show all history'),
            )
          else
            SelectionPills<_SabnzbdHistoryFilter>(
              values: _SabnzbdHistoryFilter.values,
              selected: _filter,
              labelBuilder: (filter) => filter.label,
              onSelected: (filter) => setState(() => _filter = filter),
            ),
          Expanded(
            child: history.hasValue ? page : AppScrollablePage(child: page),
          ),
        ],
      ),
    );
  }

  Widget _historyBody(
    List<SabnzbdHistorySlot> history,
    String? id,
    VoidCallback refresh,
  ) {
    final well = ServiceTabWell.insetOf(context);
    final full = id == null && history.length >= sabnzbdHistoryTabLimit;
    final visible = id != null
        ? history.where((item) => item.nzoId == id).toList()
        : switch (_filter) {
            _SabnzbdHistoryFilter.all => history,
            _SabnzbdHistoryFilter.completed =>
              history.where((item) => !item.failed).toList(growable: false),
            _SabnzbdHistoryFilter.failed =>
              history.where((item) => item.failed).toList(growable: false),
          };

    if (visible.isEmpty) {
      final filtered = _filter != _SabnzbdHistoryFilter.all;
      return AppEmptyStatePage(
        emptyState: AppEmptyState(
          icon: Symbols.history_toggle_off_rounded,
          title: id != null
              ? 'Download not found'
              : filtered
              ? 'No ${_filter.label.toLowerCase()} jobs'
              : 'No recent history',
          message: id != null
              ? 'This job is missing from recent history.'
              : filtered
              ? 'The recent history window has no matching jobs.'
              : 'Completed and failed jobs will appear here.',
          accentColor: ServiceKey.sabnzbd.accent,
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        refresh();
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter + well,
          AppSpacing.m,
          AppSpacing.gutter + well,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        // A full page is a window, not the history: the last line says so.
        itemCount: visible.length + (full ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.m),
        itemBuilder: (context, index) => index < visible.length
            ? _SabnzbdHistoryRow(item: visible[index])
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
                child: Text(
                  'The latest $sabnzbdHistoryTabLimit jobs. SABnzbd keeps '
                  'the rest.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: CupolaThemeColors.of(context).dimText,
                  ),
                ),
              ),
      ),
    );
  }
}

class _SabnzbdHistoryRow extends StatelessWidget {
  const _SabnzbdHistoryRow({required this.item});

  final SabnzbdHistorySlot item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = item.status.trim();
    final completed = status.toLowerCase() == 'completed';
    final tone = item.failed
        ? StatusTone.warning
        : completed
        ? StatusTone.success
        : StatusTone.neutral;
    final toneColor = statusToneColor(
      theme.colorScheme,
      tone,
      surface: theme.colorScheme.surfaceContainer,
    );
    final category = item.category.trim().isEmpty
        ? 'No category'
        : item.category.trim();
    final when = formatDateTimeStamp(item.completed);
    final size = formatBytes(item.bytes);
    final failure = item.failMessage?.trim();
    final detail = [
      category,
      size,
      when,
      if (failure != null && failure.isNotEmpty) failure,
    ].join(dotSeparator);
    final spokenStatus = status.isEmpty ? 'status unavailable' : status;
    final spokenWhen = item.completed == null
        ? 'completion time unavailable'
        : when;
    final spoken = [
      item.name,
      spokenStatus,
      category,
      size,
      spokenWhen,
      if (failure != null && failure.isNotEmpty) failure,
    ].join(', ');

    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: AppCard.outlined(
          padding: const EdgeInsets.all(AppSpacing.l),
          child: Row(
            children: [
              Icon(
                item.failed
                    ? Symbols.error_rounded
                    : Symbols.download_done_rounded,
                color: toneColor,
                size: DesignTokens.sizeIcon,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      detail,
                      maxLines: failure == null ? 2 : 3,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: CupolaThemeColors.of(context).dimText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Flexible(
                child: Text(
                  status.isEmpty ? '—' : status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.labelSmall
                      ?.weight(FontWeight.w600)
                      .copyWith(color: toneColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// SABnzbd's configured news servers and the independent volume report.
///
/// Configuration and `server_stats` are separate API calls. Keeping them as
/// separate sections means a permission or payload problem in one never turns
/// valid data from the other into an empty page.
class SabnzbdServersScreen extends ConsumerWidget {
  const SabnzbdServersScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final well = ServiceTabWell.insetOf(context);
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.sabnzbd),
      ),
    );
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.sabnzbd);
    }

    final configs = ref.watch(sabnzbdServersProvider);
    final stats = ref.watch(sabnzbdServerStatsProvider);
    // The host's two bands and the status bar the upper one consumes: this
    // page has no `SafeArea` and no app bar to take the inset off.
    final top = topPadding + MediaQuery.paddingOf(context).top;

    if (configs.hasError && stats.hasError) {
      return AmbientScaffold(
        accent: ServiceKey.sabnzbd.accent,
        body: Padding(
          padding: EdgeInsets.only(top: top),
          child: AppErrorState(
            error: configs.error!,
            serviceName: 'SABnzbd servers',
            service: ServiceKey.sabnzbd,
            onRetry: () => _refresh(ref),
          ),
        ),
      );
    }

    return AmbientScaffold(
      accent: ServiceKey.sabnzbd.accent,
      body: RefreshIndicator(
        onRefresh: () async {
          _refresh(ref);
          await Future<void>.delayed(AppAnimation.durationMd);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            well,
            top,
            well,
            FloatingNavBarMetrics.getScrollViewBottomPadding(context),
          ),
          children: [
            const SectionHeader(
              title: 'Transfer volume',
              subtitle: 'As reported by SABnzbd',
              showChevron: false,
            ),
            const SizedBox(height: AppSpacing.m),
            _StatsSection(value: stats, onRetry: () => _refreshStats(ref)),
            const SizedBox(height: AppSpacing.gutter),
            const SectionHeader(
              title: 'Configured servers',
              subtitle: 'Credentials stay on the SABnzbd host',
              showChevron: false,
            ),
            const SizedBox(height: AppSpacing.m),
            _ServerConfigSection(
              value: configs,
              onRetry: () => _refreshConfigs(ref),
            ),
          ],
        ),
      ),
    );
  }
}

/// SABnzbd's configured RSS feeds: what each one reads, where from, and
/// whether it is on.
///
/// NZBGet's Feeds tab is the shape (one row a feed, over `ServiceListPage`),
/// with the two actions SABnzbd confirms: reading every feed now, and turning
/// one feed on or off by name. Adding, editing or removing a feed is not
/// confirmed offline and is not offered. A feed's filters are shown as a
/// count only: what a filter entry means was never confirmed.
class SabnzbdFeedsScreen extends ConsumerWidget {
  const SabnzbdFeedsScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.sabnzbd),
      ),
    );
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.sabnzbd);
    }
    return ServiceListPage<SabnzbdFeed>.unsummarised(
      service: ServiceKey.sabnzbd,
      topPadding: topPadding,
      value: ref.watch(sabnzbdFeedsProvider),
      serviceName: 'SABnzbd feeds',
      emptyIcon: Symbols.rss_feed_rounded,
      emptyTitle: 'No configured feeds',
      emptyMessage: 'Add an RSS feed in SABnzbd to see it here.',
      onRetry: () => ref.invalidate(sabnzbdFeedsProvider),
      header: Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          icon: const Icon(
            Symbols.refresh_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: const Text('Read now'),
          onPressed: () => runSabnzbdAction(
            context,
            ref,
            action: (client) => client.readRssNow(),
            successMessage: 'Feeds read',
            failureMessage: 'Could not read the feeds',
            invalidate: [
              sabnzbdFeedsProvider,
              sabnzbdQueueProvider,
              sabnzbdHistoryProvider,
            ],
          ),
        ),
      ),
      rowBuilder: (feed) => _SabnzbdFeedRow(feed: feed),
    );
  }
}

class _SabnzbdFeedRow extends ConsumerWidget {
  const _SabnzbdFeedRow({required this.feed});

  final SabnzbdFeed feed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tone = feed.enabled ? StatusTone.success : StatusTone.neutral;
    final color = statusToneColor(
      theme.colorScheme,
      tone,
      surface: theme.colorScheme.surfaceContainer,
    );
    final name = feed.name.isEmpty ? 'Unnamed feed' : feed.name;
    final hosts = feed.hosts.isEmpty
        ? 'Address unavailable'
        : feed.hosts.join(', ');
    final category = feed.category.isEmpty ? 'No category' : feed.category;
    final filters = feed.filterCount == 1
        ? '1 filter'
        : '${feed.filterCount} filters';
    final state = feed.enabled ? 'Enabled' : 'Disabled';
    final detail = '$hosts\u00A0· $category\u00A0· $filters';
    final spoken = '$name, $state, $hosts, $category, $filters';

    void toggle(bool value) {
      runSabnzbdAction(
        context,
        ref,
        action: (client) => client.setFeedEnabled(feed.name, value),
        successMessage: value ? 'Feed enabled' : 'Feed disabled',
        failureMessage: value
            ? 'Could not enable the feed'
            : 'Could not disable the feed',
        invalidate: [sabnzbdFeedsProvider],
      );
    }

    return Semantics(
      container: true,
      label: spoken,
      explicitChildNodes: true,
      child: AppCard.outlined(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Row(
          children: [
            Icon(
              Symbols.rss_feed_rounded,
              color: color,
              size: DesignTokens.sizeIcon,
            ),
            const SizedBox(width: AppSpacing.l),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: CupolaThemeColors.of(context).dimText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.m),
            Semantics(
              label: 'Enable $name',
              toggled: feed.enabled,
              onTap: () => toggle(!feed.enabled),
              child: ExcludeSemantics(
                child: Switch(value: feed.enabled, onChanged: toggle),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void _refresh(WidgetRef ref) {
  _refreshConfigs(ref);
  _refreshStats(ref);
}

void _refreshConfigs(WidgetRef ref) => ref.invalidate(sabnzbdServersProvider);

void _refreshStats(WidgetRef ref) => ref.invalidate(sabnzbdServerStatsProvider);

class _StatsSection extends StatelessWidget {
  const _StatsSection({required this.value, required this.onRetry});

  final AsyncValue<SabnzbdServerStats> value;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => value.when(
    loading: () => const Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: ServiceOverviewRowsSkeleton(rows: 3),
    ),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.sabnzbd,
        error,
        consequence: 'the transfer volume is not shown',
      ),
      error: error,
      service: ServiceKey.sabnzbd,
      onRetry: onRetry,
    ),
    data: (stats) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard.filled(
            accentColor: ServiceKey.sabnzbd.accent,
            child: Wrap(
              spacing: AppSpacing.x2l,
              runSpacing: AppSpacing.l,
              children: [
                _VolumeFigure(label: 'Today', value: stats.dayLabel),
                _VolumeFigure(label: 'This week', value: stats.weekLabel),
                _VolumeFigure(label: 'This month', value: stats.monthLabel),
                _VolumeFigure(label: 'All time', value: stats.totalLabel),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.l),
          if (stats.servers.isEmpty)
            const AppEmptyState.inline(
              icon: Symbols.dns_rounded,
              title: 'No per-server usage reported',
              message: 'The aggregate volumes above are still valid.',
            )
          else
            for (var index = 0; index < stats.servers.length; index++) ...[
              _ServerUsageRow(usage: stats.servers[index]),
              if (index != stats.servers.length - 1)
                const SizedBox(height: AppSpacing.m),
            ],
        ],
      ),
    ),
  );
}

class _VolumeFigure extends StatelessWidget {
  const _VolumeFigure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$label, $value',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: AppTheme.data(theme.brightness)),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: CupolaThemeColors.of(context).dimText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerUsageRow extends StatelessWidget {
  const _ServerUsageRow({required this.usage});

  final SabnzbdServerUsage usage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasFailures = usage.articlesFailed > 0;
    final hasTraffic = usage.articlesTried > 0;
    final tone = hasFailures
        ? StatusTone.warning
        : hasTraffic
        ? StatusTone.success
        : StatusTone.neutral;
    final color = statusToneColor(
      theme.colorScheme,
      tone,
      surface: theme.colorScheme.surfaceContainer,
    );
    final articleDetail = usage.articlesTried == 0
        ? 'No article attempts reported'
        : '${usage.articlesSucceeded} of ${usage.articlesTried} articles succeeded';
    final spoken =
        '${usage.name}, ${usage.totalLabel}, $articleDetail, '
        '${usage.articlesFailed} failed';

    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: AppCard.outlined(
          padding: const EdgeInsets.all(AppSpacing.l),
          child: Row(
            children: [
              Icon(
                Symbols.query_stats_rounded,
                color: color,
                size: DesignTokens.sizeIcon,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      usage.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      articleDetail,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: CupolaThemeColors.of(context).dimText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Text(
                usage.totalLabel,
                style: AppTheme.data(theme.brightness).copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerConfigSection extends StatelessWidget {
  const _ServerConfigSection({required this.value, required this.onRetry});

  final AsyncValue<List<SabnzbdServerConfig>> value;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => value.when(
    loading: () => const Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: ServiceOverviewRowsSkeleton(rows: 3),
    ),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.sabnzbd,
        error,
        consequence: 'its news servers are not shown',
      ),
      error: error,
      service: ServiceKey.sabnzbd,
      onRetry: onRetry,
    ),
    data: (servers) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: servers.isEmpty
          ? const AppEmptyState.inline(
              icon: Symbols.dns_rounded,
              title: 'No configured servers',
              message: 'Add a news server in SABnzbd to see it here.',
            )
          : Column(
              children: [
                for (var index = 0; index < servers.length; index++) ...[
                  _ServerConfigRow(server: servers[index]),
                  if (index != servers.length - 1)
                    const SizedBox(height: AppSpacing.m),
                ],
              ],
            ),
    ),
  );
}

class _ServerConfigRow extends StatelessWidget {
  const _ServerConfigRow({required this.server});

  final SabnzbdServerConfig server;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = server.enabled ? StatusTone.success : StatusTone.neutral;
    final color = statusToneColor(
      theme.colorScheme,
      tone,
      surface: theme.colorScheme.surfaceContainer,
    );
    final name = server.name.trim().isNotEmpty
        ? server.name.trim()
        : server.host.trim().isNotEmpty
        ? server.host.trim()
        : 'Unnamed server';
    final host = server.host.trim().isEmpty
        ? 'Host unavailable'
        : server.port > 0
        ? '${server.host.trim()}:${server.port}'
        : server.host.trim();
    final state = server.enabled ? 'Enabled' : 'Disabled';
    final transport = server.ssl ? 'TLS' : 'Plain connection';
    final optional = server.optional ? 'optional' : 'required';
    final detail =
        '$host\u00A0· $transport\u00A0· ${server.connections} connections\u00A0· priority ${server.priority}';
    final spoken =
        '$name, $state, $host, $transport, ${server.connections} connections, '
        'priority ${server.priority}, $optional';

    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: AppCard.outlined(
          padding: const EdgeInsets.all(AppSpacing.l),
          child: Row(
            children: [
              Icon(
                Symbols.dns_rounded,
                color: color,
                size: DesignTokens.sizeIcon,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      detail,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: CupolaThemeColors.of(context).dimText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Text(
                state,
                style: theme.textTheme.labelSmall
                    ?.weight(FontWeight.w600)
                    .copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
