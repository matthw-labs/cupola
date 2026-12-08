import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

final truenasDatasetTreeProvider =
    FutureProvider.autoDispose<List<TrueNasDataset>>((ref) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasDatasetApiProvider).getDatasetTree();
    }, retry: noProviderRetry);

final truenasDatasetProvider = FutureProvider.autoDispose
    .family<TrueNasDataset?, String>((ref, id) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasDatasetApiProvider).getDataset(id);
    }, retry: noProviderRetry);

final truenasSnapshotsProvider = FutureProvider.autoDispose
    .family<List<TrueNasSnapshot>, String>((ref, dataset) async {
      ref.watch(truenasClientProvider);
      final namespace = await ref.watch(
        truenasSnapshotNamespaceProvider.future,
      );
      return ref
          .watch(truenasDatasetApiProvider)
          .getSnapshots(dataset, namespace: namespace);
    }, retry: noProviderRetry);

/// One snapshot's used space and creation date, read row by row as the list
/// draws it. A failure is the row's own `used —`; the list still reads.
final truenasSnapshotDetailProvider = FutureProvider.autoDispose
    .family<TrueNasSnapshot?, String>((ref, id) async {
      ref.watch(truenasClientProvider);
      final namespace = await ref.watch(
        truenasSnapshotNamespaceProvider.future,
      );
      return ref
          .watch(truenasDatasetApiProvider)
          .getSnapshotDetail(id, namespace: namespace);
    }, retry: noProviderRetry);

/// What uses a dataset. A failure leaves the page's "Used by" section out; the
/// rest of the page still reads.
final truenasDatasetAttachmentsProvider = FutureProvider.autoDispose
    .family<List<TrueNasDatasetAttachment>, String>((ref, id) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasDatasetApiProvider).getAttachments(id);
    }, retry: noProviderRetry);

/// The stat of a dataset's mountpoint, for the Permissions section.
final truenasDatasetStatProvider = FutureProvider.autoDispose
    .family<TrueNasFileStat, String>((ref, path) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasDatasetApiProvider).statPath(path);
    }, retry: noProviderRetry);
