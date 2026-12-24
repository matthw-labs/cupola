import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/widgets/shimmer_placeholder.dart';
import 'package:cupola/core/widgets/inline_error_retry.dart';
import 'package:cupola/core/widgets/pressable_scale.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/features/qbittorrent/domain/models/parse_utils.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/domain/truenas_dataset_words.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_actions.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_info_row.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

class TrueNasDatasetDetailScreen extends ConsumerWidget {
  final String datasetId;
  const TrueNasDatasetDetailScreen({super.key, required this.datasetId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dataset = ref.watch(truenasDatasetProvider(datasetId));

    final loaded = dataset.value;
    return TrueNasSectionScaffold(
      title: datasetId.split('/').last,
      subtitle: loaded == null
          ? null
          : datasetSpaceLine(
              used: loaded.usedBytes == null
                  ? null
                  : formatBytes(loaded.usedBytes!),
              available: loaded.availableBytes == null
                  ? null
                  : formatBytes(loaded.availableBytes!),
            ),
      capabilityAreas: {
        TrueNasCapabilityArea.datasetWrite.key,
        TrueNasCapabilityArea.datasetDelete.key,
        TrueNasCapabilityArea.snapshotWrite.key,
        TrueNasCapabilityArea.snapshotDelete.key,
      },
      actions: [
        dataset.maybeWhen(
          data: (d) => d == null
              ? const SizedBox.shrink()
              : PopupMenuButton<String>(
                  icon: const Icon(Symbols.more_vert_rounded),
                  onSelected: (value) async {
                    switch (value) {
                      case 'edit':
                        if (!trueNasWriteAllowed(
                          context,
                          ref,
                          area: TrueNasCapabilityArea.datasetWrite.key,
                          verbPhrase: 'edit datasets',
                        )) {
                          return;
                        }
                        await editDatasetFlow(context, ref, d);
                      case 'child':
                        if (!trueNasWriteAllowed(
                          context,
                          ref,
                          area: TrueNasCapabilityArea.datasetWrite.key,
                          verbPhrase: 'create datasets',
                        )) {
                          return;
                        }
                        await createDatasetFlow(context, ref, parentId: d.id);
                      case 'delete':
                        if (!trueNasWriteAllowed(
                          context,
                          ref,
                          area: TrueNasCapabilityArea.datasetDelete.key,
                          verbPhrase: 'delete datasets',
                        )) {
                          return;
                        }
                        final deleted = await deleteDatasetFlow(
                          context,
                          ref,
                          d,
                        );
                        if (deleted && context.mounted) context.pop();
                    }
                  },
                  // Never `enabled: false`: a disabled item drops off the
                  // screen reader's path, taking the explanation with it.
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: trueNasGatedMenuLabel(
                        ref: ref,
                        area: TrueNasCapabilityArea.datasetWrite.key,
                        text: 'Edit',
                      ),
                    ),
                    PopupMenuItem(
                      value: 'child',
                      child: trueNasGatedMenuLabel(
                        ref: ref,
                        area: TrueNasCapabilityArea.datasetWrite.key,
                        text: 'Create child dataset',
                      ),
                    ),
                    // A pool's own dataset goes with the pool: ZFS keeps it
                    // and destroys everything in it, so it is not offered here,
                    // as TrueNAS does not.
                    if (d.id.contains('/'))
                      PopupMenuItem(
                        value: 'delete',
                        child: trueNasGatedMenuLabel(
                          ref: ref,
                          area: TrueNasCapabilityArea.datasetDelete.key,
                          text: 'Delete dataset',
                        ),
                      ),
                  ],
                ),
          orElse: () => const SizedBox.shrink(),
        ),
      ],
      body: TrueNasAsyncBody(
        value: dataset,
        onRetry: () {
          ref.invalidate(truenasDatasetProvider(datasetId));
          ref.invalidate(truenasSnapshotsProvider(datasetId));
        },
        skeleton: ListView(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          children: [AppSkeleton.detailBody()],
        ),
        data: (d) => d == null
            ? ListView(
                children: const [
                  Padding(
                    padding: EdgeInsets.all(AppSpacing.x2l),
                    child: Text('Dataset not found.'),
                  ),
                ],
              )
            : _DetailBody(dataset: d),
      ),
    );
  }
}

class _DetailBody extends ConsumerWidget {
  final TrueNasDataset dataset;
  const _DetailBody({required this.dataset});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshots = ref.watch(truenasSnapshotsProvider(dataset.id));

    // A sliver page: the info card and the header above the snapshots are one
    // box, and the snapshots are a lazy `SliverList`, so a dataset with hundreds
    // of automatic snapshots builds only the rows on screen.
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.l,
                AppSpacing.gutter,
                0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _UsedBySection(dataset: dataset),
                  _PermissionsSection(dataset: dataset),
                  SectionHeader.flush(title: 'Dataset'),
                  const SizedBox(height: AppSpacing.m),
                  AppCard.surfaceOutlined(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (dataset.quotaBytes != null &&
                            dataset.quotaBytes! > 0)
                          TrueNasInfoRow(
                            label: 'Quota',
                            value: formatSize(dataset.quotaBytes!),
                          ),
                        TrueNasInfoRow(
                          label: 'Encryption',
                          value: datasetEncryptionWord(
                            encrypted: dataset.encrypted,
                            locked: dataset.locked,
                          ),
                        ),
                        TrueNasInfoRow(
                          label: 'Compression',
                          value: datasetCompressionWord(
                            dataset.compression,
                            dataset.compressionRatio,
                          ),
                        ),
                        TrueNasInfoRow(
                          label: 'Record size',
                          value: dataset.recordsize,
                        ),
                        TrueNasInfoRow(
                          label: 'Dedup',
                          value: dataset.dedup == null
                              ? null
                              : dedupWord(dataset.dedup!),
                        ),
                        TrueNasInfoRow(
                          label: 'Comment',
                          value: dataset.comments,
                        ),
                        TrueNasInfoRow(label: 'Path', value: dataset.id),
                        TrueNasInfoRow(
                          label: 'Type',
                          value: datasetTypeWord(dataset.type),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.l),
                  SectionHeader.flushAction(
                    title: 'Snapshots',
                    trailing: trueNasGatedButton(
                      ref: ref,
                      area: TrueNasCapabilityArea.snapshotWrite.key,
                      verbPhrase: 'create snapshots',
                      onTap: () => createSnapshotFlow(context, ref, dataset.id),
                      builder: (context, onPressed, annotate) => TextButton(
                        onPressed: onPressed,
                        child: annotate(
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Symbols.add_rounded,
                                size: DesignTokens.sizeIcon,
                              ),
                              SizedBox(width: AppSpacing.xs),
                              Text('New'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.m),
                ],
              ),
            ),
          ),
        ),
        ..._snapshotSlivers(context, ref, dataset, snapshots),
        SliverToBoxAdapter(
          child: SizedBox(
            height: FloatingNavBarMetrics.getScrollViewBottomPadding(context),
          ),
        ),
      ],
    );
  }

  /// The snapshot section below the header: a skeleton, the section's own
  /// fallback, the empty note, or the rows as one lazy list.
  List<Widget> _snapshotSlivers(
    BuildContext context,
    WidgetRef ref,
    TrueNasDataset dataset,
    AsyncValue<List<TrueNasSnapshot>> snapshots,
  ) {
    return snapshots.when(
      loading: () => [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          sliver: SliverToBoxAdapter(child: AppSkeleton.listRows(count: 3)),
        ),
      ],
      // The section's own fallback, never the raw exception: the page
      // above still reads, and the snapshot list is the one part that did
      // not answer. See `TrueNasDatasetApi.getSnapshots` for the upstream
      // change that makes this likely on TrueNAS 25.10.
      error: (error, _) => [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          sliver: SliverToBoxAdapter(
            child: InlineErrorRetry(
              message: sectionFailureMessage(
                ServiceKey.truenas,
                error,
                consequence: 'the snapshots are not shown',
              ),
              error: error,
              service: ServiceKey.truenas,
              onRetry: () =>
                  ref.invalidate(truenasSnapshotsProvider(dataset.id)),
            ),
          ),
        ),
      ],
      data: (list) => list.isEmpty
          ? [
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                ),
                sliver: SliverToBoxAdapter(
                  child: AppCard.surfaceOutlined(
                    child: Text(
                      'No snapshots.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              ),
            ]
          : [
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                ),
                sliver: SliverList.builder(
                  itemCount: list.length,
                  itemBuilder: (context, index) =>
                      _SnapshotTile(snapshot: list[index], dataset: dataset.id),
                ),
              ),
            ],
    );
  }
}

class _SnapshotTile extends ConsumerWidget {
  final TrueNasSnapshot snapshot;
  final String dataset;
  const _SnapshotTile({required this.snapshot, required this.dataset});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return AppCard.surfaceOutlined(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  snapshot.name,
                  style: theme.textTheme.bodyMedium!.weight(FontWeight.w600),
                ),
                _SnapshotDetailLine(snapshotId: snapshot.id),
              ],
            ),
          ),
          trueNasGatedIcon(
            ref: ref,
            area: TrueNasCapabilityArea.snapshotDelete.key,
            verbPhrase: 'delete snapshots',
            // Neutral: the confirmation says what goes, in words.
            icon: const Icon(
              Symbols.delete_rounded,
              size: DesignTokens.sizeIcon,
            ),
            tooltip: 'Delete snapshot',
            onTap: () async {
              final result = await showAppConfirmDialog(
                context: context,
                title: 'Delete snapshot?',
                message: '${snapshot.id} is destroyed. This cannot be undone.',
                confirmLabel: 'Delete snapshot',
              );
              if (!result.confirmed || !context.mounted) return;
              await runTrueNasAction(
                context,
                ref,
                action: () async {
                  final namespace = await ref.read(
                    truenasSnapshotNamespaceProvider.future,
                  );
                  await ref
                      .read(truenasDatasetApiProvider)
                      .deleteSnapshot(snapshot.id, namespace: namespace);
                },
                successMessage: 'Snapshot deleted',
                failureMessage: 'Could not delete snapshot',
                invalidate: [truenasSnapshotsProvider(dataset)],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// The second line of a snapshot row: its used space and creation date. The
/// list reads names only, so this is one read per row, drawn as a skeleton
/// line of the text's height until it lands. A failed read reads `used —`:
/// an unknown figure is never 0.
class _SnapshotDetailLine extends ConsumerWidget {
  final String snapshotId;
  const _SnapshotDetailLine({required this.snapshotId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelSmall!.tabular.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final detail = ref.watch(truenasSnapshotDetailProvider(snapshotId));
    return detail.when(
      loading: () => Align(
        alignment: AlignmentDirectional.centerStart,
        child: ShimmerPlaceholder.text(
          width: 132,
          height: (style.fontSize ?? 12) * (style.height ?? 1.2),
        ),
      ),
      error: (_, _) => Text(_snapshotDetailWords(null), style: style),
      data: (read) => Text(_snapshotDetailWords(read), style: style),
    );
  }
}

/// `used 1.2 GB · Thu 12 Mar`, or `used 1.2 GB · Tue 12 Mar 2024` in another
/// year: the used space and the creation date of a
/// snapshot; the date is left out when the server did not say.
String _snapshotDetailWords(TrueNasSnapshot? read) {
  final used = read?.usedBytes;
  final created = read?.createdMs;
  // A snapshot of 0 bytes is a known 0; only a missing figure is `—`.
  final usedWord = switch (used) {
    null => '—',
    0 => formatBytes(0),
    final bytes => formatSize(bytes),
  };
  return [
    'used $usedWord',
    // The lexicon's list date (`Tue 29 Sep`, the year only in another year),
    // in the phone's day and month order.
    if (created != null)
      formatShortDate(
        DateTime.fromMillisecondsSinceEpoch(created).toIso8601String(),
      ),
  ].join(dotSeparator);
}

/// Who uses the dataset: one row per share, app, VM or task on it. A read that
/// fails leaves the section out, and the page reads on without it.
class _UsedBySection extends ConsumerWidget {
  final TrueNasDataset dataset;
  const _UsedBySection({required this.dataset});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attachments = ref.watch(
      truenasDatasetAttachmentsProvider(dataset.id),
    );
    // An app reads its title once the apps list has loaded, and its id until
    // then: the page never waits on the list. A dataset with no app never
    // reads the list at all.
    final hasApps =
        attachments.asData?.value.any((a) => a.type.trim() == 'Apps') ?? false;
    final List<TrueNasApp> apps = hasApps
        ? ref.watch(truenasAppsProvider).asData?.value ?? const []
        : const [];
    final appTitles = {for (final app in apps) app.name: app.title};
    return attachments.when(
      loading: () => _DatasetSection(
        title: 'Used by',
        children: [AppSkeleton.listRows(count: 1)],
      ),
      error: (_, _) => const SizedBox.shrink(),
      data: (list) {
        final rows = datasetUsedBy(list, appTitles: appTitles);
        return _DatasetSection(
          title: 'Used by',
          children: rows.isEmpty
              ? [
                  Text(
                    'Nothing uses this dataset',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ]
              : [
                  for (final row in rows)
                    if (row.route case final route?)
                      _ActionRow(
                        label: row.label,
                        icon: Symbols.chevron_right_rounded,
                        onTap: () => context.push(route),
                      )
                    else
                      _PlainRow(label: row.label),
                ],
        );
      },
    );
  }
}

/// Owner, access in words, and the way to change them. The stat is of the
/// dataset's mountpoint; a volume has none, and a failed stat leaves the
/// section out.
class _PermissionsSection extends ConsumerWidget {
  final TrueNasDataset dataset;
  const _PermissionsSection({required this.dataset});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mountpoint = dataset.mountpoint;
    if (mountpoint == null || mountpoint.isEmpty) {
      return const SizedBox.shrink();
    }
    final stat = ref.watch(truenasDatasetStatProvider(mountpoint));
    return stat.when(
      loading: () => _DatasetSection(
        title: 'Permissions',
        children: [AppSkeleton.listRows(count: 2)],
      ),
      error: (_, _) => const SizedBox.shrink(),
      data: (s) => _DatasetSection(
        title: 'Permissions',
        children: [
          TrueNasInfoRow(
            label: 'Owner',
            value: datasetOwnerWord(s),
            machine: true,
          ),
          TrueNasInfoRow(
            label: 'Access',
            value: datasetAccessWord(s.mode, acl: s.acl),
          ),
          _ActionRow(
            label: 'Edit permissions in TrueNAS',
            hint: 'Opens TrueNAS in the browser',
            icon: Symbols.open_in_new_rounded,
            onTap: () => openTrueNasWebUi(
              context,
              ref,
              datasetPermissionsPath(
                dataset.id,
                mountpoint: dataset.mountpoint,
                acl: s.acl,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A titled section: its header, and its rows in one card.
class _DatasetSection extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _DatasetSection({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader.flush(title: title),
        const SizedBox(height: AppSpacing.m),
        AppCard.surfaceOutlined(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
        const SizedBox(height: AppSpacing.l),
      ],
    );
  }
}

/// A row that says one sentence and acts on it: a 44pt target, the label as
/// the whole of what a screen reader hears.
class _ActionRow extends StatelessWidget {
  final String label;
  final String? hint;
  final IconData icon;
  final VoidCallback onTap;
  const _ActionRow({
    required this.label,
    required this.icon,
    required this.onTap,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      container: true,
      excludeSemantics: true,
      label: label,
      hint: hint,
      child: PressableScale(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium!.weight(FontWeight.w600),
                ),
              ),
              Icon(icon, size: DesignTokens.sizeIcon),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row that says a fact and opens nothing.
class _PlainRow extends StatelessWidget {
  final String label;
  const _PlainRow({required this.label});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium!.weight(FontWeight.w600),
        ),
      ),
    );
  }
}
