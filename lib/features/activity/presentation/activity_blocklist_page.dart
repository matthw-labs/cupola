import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/widgets/brief_failure_line.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/activity/presentation/activity_provider.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_item_tiles.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The releases each arr will not take again, from the foot of History:
/// what Try another download left behind, and what was refused by hand.
///
/// Every arr's list in one, newest first, until each service's room carries
/// its own.
class ActivityBlocklistPage extends ConsumerWidget {
  const ActivityBlocklistPage({super.key});

  static const _title = 'Blocklist';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(globalBlocklistItemsProvider);
    final feed = read.value;
    final Widget body;
    if (feed == null) {
      body = read.hasError
          ? ListView(
              children: [
                const PageTitle(_title),
                AppErrorState(
                  error: read.error!,
                  service: ServiceKey.radarr,
                  onRetry: () => ref.invalidate(globalBlocklistItemsProvider),
                ),
              ],
            )
          : ListView(
              children: [
                const PageTitle(_title),
                AppSkeleton.listRows(count: 5),
              ],
            );
    } else {
      final failures = feed.failures.toList(growable: false);
      final blocked = blocklistCountOf(feed);
      body = ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          PageTitle(
            _title,
            summary: blocked == null
                ? null
                : Text(
                    '${blocked.count}${blocked.floor ? '+' : ''} blocked',
                    semanticsLabel: blocked.floor
                        ? 'at least ${blocked.count} blocked'
                        : null,
                  ),
          ),
          for (final failure in failures)
            if (failure.error case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  0,
                  AppSpacing.gutter,
                  AppSpacing.m,
                ),
                child: BriefFailureLine.line(
                  error: error,
                  service: failure.service,
                  instanceId: failure.instanceId,
                  onRetry: () => ref.invalidate(globalBlocklistItemsProvider),
                ),
              ),
          if (feed.items.isEmpty && failures.isEmpty)
            const AppEmptyState(
              icon: Symbols.block_rounded,
              title: 'The blocklist is empty',
              message:
                  'Releases the arrs will not grab again show up here, such as '
                  'a download that failed or one you replaced.',
            ),
          for (final item in feed.items) GlobalActivityItemTile(item: item),
        ],
      );
    }
    return AmbientScaffold(
      appBar: const GlassAppBar.inPage(pageTitle: _title),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(globalBlocklistItemsProvider);
          try {
            await ref.read(globalBlocklistItemsProvider.future);
          } catch (_) {}
        },
        child: body,
      ),
    );
  }
}

/// How many releases the arrs keep blocked, for the line under the page's
/// name: the servers' own totals, summed. A floor (`12+`) when a server did
/// not answer, gave no total or its walk stopped short, since a sum missing a
/// term looks exactly like a sum. Null for nothing to say: an empty list says
/// so in its own words, and a failure in its own line.
({int count, bool floor})? blocklistCountOf(ActivityFeed feed) {
  var count = 0;
  var floor = false;
  for (final result in feed.configured) {
    if (result.error != null) {
      floor = true;
      continue;
    }
    final total = result.total;
    if (total == null || result.cutShort) floor = true;
    count += total ?? result.items.length;
  }
  return count == 0 ? null : (count: count, floor: floor);
}
