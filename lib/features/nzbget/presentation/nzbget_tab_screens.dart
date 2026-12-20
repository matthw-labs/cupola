import 'package:go_router/go_router.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/providers/async_value_kept.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/nzbget/domain/models/nzbget_models.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_overview_provider.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// What NZBGet's History tab is narrowed to.
///
/// The same three pills SABnzbd's history has, over outcomes NZBGet already
/// classifies ([NzbgetHistoryOutcome]): *Failed* is the two fault arms
/// (`FAILURE/*` and `WARNING/*`), the records that need a person; *Completed*
/// is everything that is not one, which includes a job the user or a dupe rule
/// removed on purpose, exactly as SABnzbd's own filter reads its rows.
///
/// Client-side, over the one `history` answer the client makes: NZBGet has no
/// filtered history call.
enum NzbgetHistoryFilter {
  all('All'),
  completed('Completed'),
  failed('Failed');

  const NzbgetHistoryFilter(this.label);

  final String label;
}

/// [items] narrowed to [filter], in the order NZBGet keeps them.
List<NzbgetHistoryItem> nzbgetHistoryFiltered(
  List<NzbgetHistoryItem> items,
  NzbgetHistoryFilter filter,
) {
  if (filter == NzbgetHistoryFilter.all) return items;
  final faults = filter == NzbgetHistoryFilter.failed;
  return [
    for (final item in items)
      if (nzbgetHistoryOutcome(item.status).$1.isFault == faults) item,
  ];
}

class NzbgetHistoryScreen extends ConsumerStatefulWidget {
  const NzbgetHistoryScreen({
    super.key,
    this.topPadding = 0,
    this.jobId,
    this.jobInstance,
  });

  final String? jobId;
  final String? jobInstance;

  final double topPadding;

  @override
  ConsumerState<NzbgetHistoryScreen> createState() =>
      _NzbgetHistoryScreenState();
}

class _NzbgetHistoryScreenState extends ConsumerState<NzbgetHistoryScreen> {
  NzbgetHistoryFilter _filter = NzbgetHistoryFilter.all;

  @override
  Widget build(BuildContext context) {
    if (!_isConfigured(ref)) return _notConfigured();
    final history = ref.watch(nzbgetHistoryProvider);
    final instance = ref.watch(activeInstanceProvider(ServiceKey.nzbget));
    final id = instance?.id == widget.jobInstance ? widget.jobId : null;
    return ServiceListPage<NzbgetHistoryItem>.unsummarised(
      header: id == null
          ? SelectionPills<NzbgetHistoryFilter>(
              values: NzbgetHistoryFilter.values,
              selected: _filter,
              labelBuilder: (value) => value.label,
              onSelected: (value) => setState(() => _filter = value),
            )
          : TextButton(
              onPressed: () => context.go(ServiceRoutes.nzbgetHistory),
              child: const Text('Show all history'),
            ),
      service: ServiceKey.nzbget,
      topPadding: widget.topPadding,
      value: id == null
          ? history.whenDataKept(
              (items) => nzbgetHistoryFiltered(items, _filter),
            )
          : history.whenDataKept(
              (items) =>
                  items.where((item) => item.id.toString() == id).toList(),
            ),
      serviceName: 'NZBGet history',
      emptyIcon: Symbols.history_rounded,
      emptyTitle: id == null
          ? switch (_filter) {
              NzbgetHistoryFilter.all => 'No download history',
              NzbgetHistoryFilter.completed => 'No completed downloads',
              NzbgetHistoryFilter.failed => 'No failed downloads',
            }
          : 'Download not found',
      emptyMessage: id == null
          ? switch (_filter) {
              NzbgetHistoryFilter.all =>
                'Completed and failed jobs will appear here.',
              NzbgetHistoryFilter.completed =>
                'NZBGet has finished nothing without a fault.',
              NzbgetHistoryFilter.failed => 'Nothing has failed.',
            }
          : 'This job is missing from recent history.',
      onRetry: () => ref.invalidate(nzbgetHistoryProvider),
      rowBuilder: (item) => _HistoryRow(item: item),
    );
  }
}

class NzbgetFeedsScreen extends ConsumerWidget {
  const NzbgetFeedsScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    return ServiceListPage<NzbgetFeed>.unsummarised(
      service: ServiceKey.nzbget,
      topPadding: topPadding,
      value: ref.watch(nzbgetFeedsProvider),
      serviceName: 'NZBGet feeds',
      emptyIcon: Symbols.rss_feed_rounded,
      emptyTitle: 'No configured feeds',
      emptyMessage: 'Add an RSS feed in NZBGet to see it here.',
      onRetry: () => ref.invalidate(nzbgetFeedsProvider),
      rowBuilder: (feed) => _FeedRow(feed: feed),
    );
  }
}

/// NZBGet's configured news servers, read from the `config` document.
///
/// SABnzbd's Servers tab is the shape: a heading over one row a server. NZBGet
/// has no per-server volume call, so there is no second section here, and the
/// row says only what the config does: where it points, how it is encrypted,
/// how many connections it may open and whether it joins groups. Credentials
/// are never read into the app at all.
class NzbgetServersScreen extends ConsumerWidget {
  const NzbgetServersScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    final well = ServiceTabWell.insetOf(context);
    // The host's two bands and the status bar the upper one consumes: this
    // page has no `SafeArea` and no app bar to take the inset off.
    final top = topPadding + MediaQuery.paddingOf(context).top;

    return AmbientScaffold(
      accent: ServiceKey.nzbget.accent,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(nzbgetServersProvider);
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
              title: 'Configured servers',
              subtitle: 'Credentials stay on the NZBGet host',
              showChevron: false,
            ),
            const SizedBox(height: AppSpacing.m),
            _ServerConfigSection(
              value: ref.watch(nzbgetServersProvider),
              onRetry: () => ref.invalidate(nzbgetServersProvider),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServerConfigSection extends StatelessWidget {
  const _ServerConfigSection({required this.value, required this.onRetry});

  final AsyncValue<List<NzbgetServer>> value;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => value.when(
    loading: () => const Padding(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: ServiceOverviewRowsSkeleton(rows: 3),
    ),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.nzbget,
        error,
        consequence: 'its news servers are not shown',
      ),
      error: error,
      service: ServiceKey.nzbget,
      onRetry: onRetry,
    ),
    // A server is listed when the config gives it a host: NZBGet writes an
    // empty `ServerN.Host` for every slot its web UI has ever shown.
    data: (servers) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: servers.isEmpty
          ? const AppEmptyState.inline(
              icon: Symbols.dns_rounded,
              title: 'No configured servers',
              message: 'Add a news server in NZBGet to see it here.',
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

  final NzbgetServer server;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final encryption = server.encryption.trim().toLowerCase();
    // Empty is a config that did not carry the option, and that is not the
    // same fact as "plain": the row says what it knows.
    final transport = encryption.isEmpty
        ? 'Encryption not reported'
        : server.tls
        ? 'TLS'
        : 'Plain connection';
    final connections = server.connections == 1
        ? '1 connection'
        : '${server.connections} connections';
    final detail = [
      transport,
      // A server whose config lists no connection count has not told us how
      // many it may open; `0 connections` would be a claim.
      if (server.connections > 0) connections,
      if (server.joinGroup) 'joins a group',
    ].join(dotSeparator);
    final spoken = [
      server.label,
      server.endpoint,
      transport,
      if (server.connections > 0) connections,
      if (server.joinGroup) 'joins a group',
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
                Symbols.dns_rounded,
                color: statusToneColor(theme.colorScheme, StatusTone.neutral),
                size: DesignTokens.sizeIcon,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      server.endpoint,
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
                server.label,
                style: theme.textTheme.labelSmall?.weight(FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NzbgetMessagesScreen extends ConsumerWidget {
  const NzbgetMessagesScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!_isConfigured(ref)) return _notConfigured();
    return ServiceListPage<NzbgetMessage>.unsummarised(
      service: ServiceKey.nzbget,
      topPadding: topPadding,
      value: ref.watch(nzbgetMessagesProvider),
      serviceName: 'NZBGet messages',
      emptyIcon: Symbols.notes_rounded,
      emptyTitle: 'No messages',
      emptyMessage: 'NZBGet returned an empty screen log.',
      onRetry: () => ref.invalidate(nzbgetMessagesProvider),
      rowBuilder: (message) => _MessageRow(message: message),
    );
  }
}

bool _isConfigured(WidgetRef ref) =>
    ref.watch(currentSettingsProvider).isServiceConfigured(ServiceKey.nzbget);

Widget _notConfigured() =>
    NotConfiguredPlaceholder.forService(ServiceKey.nzbget);

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.item});

  final NzbgetHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = item.failed
        ? StatusTone.warning
        : item.success
        ? StatusTone.success
        : StatusTone.neutral;
    final color = statusToneColor(theme.colorScheme, tone);
    final category = item.category.trim().isEmpty
        ? 'No category'
        : item.category;
    final when = formatDateTimeStamp(item.time);
    return _NzbgetRow(
      icon: item.failed ? Symbols.error_rounded : Symbols.download_done_rounded,
      color: color,
      title: item.name,
      detail: '$category\u00A0· $when',
      trailing: item.status.isEmpty ? '—' : item.status,
      semanticLabel:
          '${item.name}, ${item.status.isEmpty ? 'status unavailable' : item.status}, '
          '$category, $when',
    );
  }
}

class _FeedRow extends StatelessWidget {
  const _FeedRow({required this.feed});

  final NzbgetFeed feed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = statusToneColor(theme.colorScheme, StatusTone.info);
    final name = feed.name.trim().isEmpty ? 'Feed ${feed.index}' : feed.name;
    final category = feed.category.trim().isEmpty
        ? 'No category'
        : feed.category.trim();
    final interval = feed.intervalMinutes > 0
        ? 'Every ${withUnit(feed.intervalMinutes, 'min')}'
        : 'Manual refresh';
    return _NzbgetRow(
      icon: Symbols.rss_feed_rounded,
      color: color,
      title: name,
      detail: '$interval\u00A0· $category',
      trailing: feed.pauseNzb ? 'Added stopped' : 'Active',
      semanticLabel:
          '$name, $interval, $category, '
          '${feed.pauseNzb ? 'added stopped' : 'active'}',
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({required this.message});

  final NzbgetMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = message.isFault ? StatusTone.warning : StatusTone.neutral;
    final color = statusToneColor(theme.colorScheme, tone);
    final kind = message.kind.trim().isEmpty ? 'Message' : message.kind.trim();
    final when = formatDateTimeStamp(message.time);
    return _NzbgetRow(
      icon: message.isFault
          ? Symbols.warning_amber_rounded
          : Symbols.notes_rounded,
      color: color,
      title: message.text.trim().isEmpty ? '—' : message.text.trim(),
      detail: when,
      trailing: kind,
      semanticLabel:
          '$kind, ${message.text.trim().isEmpty ? 'message unavailable' : message.text.trim()}, $when',
    );
  }
}

class _NzbgetRow extends StatelessWidget {
  const _NzbgetRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
    required this.trailing,
    required this.semanticLabel,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  final String trailing;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: semanticLabel,
      child: ExcludeSemantics(
        child: AppCard.outlined(
          padding: const EdgeInsets.all(AppSpacing.l),
          child: Row(
            children: [
              Icon(icon, color: color, size: DesignTokens.sizeIcon),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      detail,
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
                  trailing,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.labelSmall
                      ?.weight(FontWeight.w600)
                      .copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
