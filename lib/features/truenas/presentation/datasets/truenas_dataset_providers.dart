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
