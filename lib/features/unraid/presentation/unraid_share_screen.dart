import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';
import 'package:cupola/features/unraid/presentation/widgets/unraid_info_row.dart';

/// One user share, opened from its row: the capacity it reports and how
/// Unraid fills it, read from `Query.shares`.
///
/// **Read only, and the page says so.** Neither capture declares a share
/// mutation, so there is no control to draw; the fields below are the ones
/// `Share` has at the floor. `cow` and `color` are in the schema too and are
/// deliberately absent: both are plain strings whose meaning the capture does
/// not establish, and printing a raw token would tell the reader nothing.
///
/// It resolves from the id alone, so a deep link draws the same page as a tap
/// on the row.
class UnraidShareScreen extends ConsumerWidget {
  const UnraidShareScreen({super.key, required this.shareId});

  final String shareId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConfigured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.unraid);
    final shares = ref.watch(unraidSharesProvider);
    final share = shares.value
        ?.where((share) => share.id == shareId)
        .firstOrNull;

    return AmbientScaffold(
      accent: ServiceKey.unraid.accent,
      appBar: GlassAppBar.inPage(pageTitle: share?.name ?? 'Share'),
      body: SafeArea(
        bottom: false,
        child: isConfigured
            ? _ShareBody(shareId: shareId, share: share, shares: shares)
            : NotConfiguredPlaceholder.forService(ServiceKey.unraid),
      ),
    );
  }
}

class _ShareBody extends ConsumerWidget {
  const _ShareBody({
    required this.shareId,
    required this.share,
    required this.shares,
  });

  final String shareId;
  final UnraidShare? share;
  final AsyncValue<List<UnraidShare>> shares;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(unraidSharesProvider);
    await Future<void>.delayed(AppAnimation.durationMd);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = share;
    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.l,
          AppSpacing.gutter,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          PageTitle.flush(loaded?.name ?? 'Share'),
          if (shares.hasError)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.l),
              child: InlineErrorRetry(
                message: sectionFailureMessage(
                  ServiceKey.unraid,
                  shares.error!,
                  consequence: 'the share is not shown',
                ),
                error: shares.error!,
                service: ServiceKey.unraid,
                onRetry: () => ref.invalidate(unraidSharesProvider),
              ),
            ),
          if (loaded == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2l),
              child: Text(
                shares.isLoading
                    ? 'Reading the share'
                    : 'This share is not on the server.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else ...[
            const SectionHeader.flush(
              title: 'Capacity',
              subtitle: 'Read only in Cupola: Unraid declares no share write.',
              showChevron: false,
            ),
            const SizedBox(height: AppSpacing.m),
            AppCard.surfaceOutlined(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UnraidInfoRow(
                    label: 'Size',
                    value: loaded.sizeKilobytes == null
                        ? null
                        : formatBytes(loaded.sizeKilobytes! * 1024),
                  ),
                  UnraidInfoRow(label: 'Used', value: _usedWord(loaded)),
                  UnraidInfoRow(
                    label: 'Free',
                    value: loaded.freeKilobytes == null
                        ? null
                        : formatBytes(loaded.freeKilobytes! * 1024),
                  ),
                  UnraidInfoRow(
                    label: 'Cache',
                    value: switch (loaded.cached) {
                      true => 'Used for caching',
                      false => 'Not cached',
                      null => null,
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.gutter),
            const SectionHeader.flush(title: 'Placement', showChevron: false),
            const SizedBox(height: AppSpacing.m),
            AppCard.surfaceOutlined(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UnraidInfoRow(
                    label: 'Allocator',
                    value: _orNull(loaded.allocator),
                  ),
                  UnraidInfoRow(
                    label: 'Split level',
                    value: _orNull(loaded.splitLevel),
                  ),
                  UnraidInfoRow(label: 'Floor', value: _orNull(loaded.floor)),
                  UnraidInfoRow(
                    label: 'Included disks',
                    value: loaded.include.isEmpty
                        ? 'All disks'
                        : loaded.include.join(', '),
                    machine: loaded.include.isNotEmpty,
                  ),
                  UnraidInfoRow(
                    label: 'Excluded disks',
                    value: loaded.exclude.isEmpty
                        ? 'None'
                        : loaded.exclude.join(', '),
                    machine: loaded.exclude.isNotEmpty,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.gutter),
            const SectionHeader.flush(title: 'Comment', showChevron: false),
            const SizedBox(height: AppSpacing.m),
            AppCard.surfaceOutlined(
              child: Text(
                loaded.comment.isEmpty ? 'No comment' : loaded.comment,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// `62% · 1.2 TB of 1.8 TB`, or null when there is no pair to divide.
  static String? _usedWord(UnraidShare share) {
    final used = share.usedKilobytes;
    final total = share.sizeKilobytes;
    final fraction = share.usedFraction;
    if (used == null || total == null || fraction == null) return null;
    return [
      formatPercent(fraction * 100),
      '${formatBytes(used * 1024)} of ${formatBytes(total * 1024)}',
    ].join(dotSeparator);
  }

  static String? _orNull(String value) => value.trim().isEmpty ? null : value;
}
