import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';
import 'package:cupola/features/truenas/domain/truenas_dataset_words.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';
import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_form_sheet.dart';

/// Creates a dataset. With [parentId], asks for a child name and creates
/// `parentId/child`; without it, asks for a full `pool/dataset` path.
Future<void> createDatasetFlow(
  BuildContext context,
  WidgetRef ref, {
  required String? parentId,
}) async {
  final values = await showTrueNasFormSheet(
    context: context,
    title: parentId == null ? 'New dataset' : 'New child dataset',
    subtitle: parentId,
    submitLabel: 'Create',
    fields: [
      TrueNasFormField(
        key: 'name',
        label: parentId == null ? 'Full name (pool/dataset)' : 'Name',
        required: true,
        hint: parentId == null ? 'tank/media' : 'documents',
      ),
      const TrueNasFormField(key: 'comments', label: 'Comment (optional)'),
    ],
  );
  if (values == null || !context.mounted) return;

  final rawName = values['name'] as String;
  final fullName = parentId == null ? rawName : '$parentId/$rawName';
  final payload = <String, dynamic>{
    'name': fullName,
    'type': 'FILESYSTEM',
    if (values['comments'] != null) 'comments': values['comments'],
  };

  await runTrueNasAction(
    context,
    ref,
    action: () => ref.read(truenasDatasetApiProvider).createDataset(payload),
    successMessage: 'Created $fullName',
    failureMessage: 'Could not create dataset',
    invalidate: [truenasDatasetTreeProvider],
  );
}

/// Edits mutable properties (comment, quota, compression) of a dataset.
Future<void> editDatasetFlow(
  BuildContext context,
  WidgetRef ref,
  TrueNasDataset dataset,
) async {
  final values = await showTrueNasFormSheet(
    context: context,
    title: 'Edit ${dataset.shortName}',
    submitLabel: 'Save',
    fields: [
      TrueNasFormField(
        key: 'comments',
        label: 'Comment',
        initialValue: dataset.comments,
      ),
      TrueNasFormField(
        key: 'compression',
        label: 'Compression (e.g. LZ4, ZSTD, OFF)',
        initialValue: dataset.compression,
      ),
    ],
  );
  if (values == null || !context.mounted) return;

  final patch = truenasDatasetPatch(
    dataset,
    comments: values['comments'] as String?,
    compression: values['compression'] as String?,
  );
  if (patch.isEmpty) return;

  await runTrueNasAction(
    context,
    ref,
    action: () =>
        ref.read(truenasDatasetApiProvider).updateDataset(dataset.id, patch),
    successMessage: 'Updated ${dataset.shortName}',
    failureMessage: 'Could not update dataset',
    invalidate: [
      truenasDatasetTreeProvider,
      truenasDatasetProvider(dataset.id),
    ],
  );
}

/// What an edit of [dataset] sends: only what changed. A setting sent back as
/// it was stops being inherited, and no longer follows its parent. The form
/// gives null for a field left empty, which for the comment is taking it off.
@visibleForTesting
Map<String, dynamic> truenasDatasetPatch(
  TrueNasDataset dataset, {
  required String? comments,
  required String? compression,
}) => {
  if ((comments ?? '') != (dataset.comments ?? '')) 'comments': comments ?? '',
  if (compression != null &&
      compression.toUpperCase() != dataset.compression?.toUpperCase())
    'compression': compression.toUpperCase(),
};

/// Whether [id] has children, or null when the check itself failed. A
/// failed check is not "no children": the caller says so and stops, rather
/// than quietly shrinking the delete the user is offered.
Future<bool?> _hasChildDatasets(WidgetRef ref, String id) async {
  try {
    return await ref.read(truenasDatasetApiProvider).hasChildDatasets(id);
  } on Object {
    return null;
  }
}

/// How long the delete's question waits to name what uses the dataset. Past it
/// the question opens anyway and says that it could not read the names.
const _usedByWait = Duration(seconds: 10);

/// What uses [id], or null when it could not be read. The page that offers the
/// delete has usually read it already.
Future<List<TrueNasDatasetAttachment>?> _usedBy(
  WidgetRef ref,
  String id,
) async {
  final provider = truenasDatasetAttachmentsProvider(id);
  if (ref.exists(provider)) {
    if (ref.read(provider).asData case final read?) return read.value;
  }
  try {
    return await ref
        .read(truenasDatasetApiProvider)
        .getAttachments(id)
        .timeout(_usedByWait);
  } on Object {
    return null;
  }
}

/// Deletes a dataset after confirmation. Returns true if deleted.
///
/// One question and no option: the server takes a dataset with everything in
/// it or refuses, so the question says all that goes.
Future<bool> deleteDatasetFlow(
  BuildContext context,
  WidgetRef ref,
  TrueNasDataset dataset,
) async {
  // The page's dataset is read without its children, so one that reaches
  // here from the page asks the server with a single cheap read.
  final (hasChildren, usedBy) = await (
    dataset.children.isNotEmpty
        ? Future<bool?>.value(true)
        : _hasChildDatasets(ref, dataset.id),
    _usedBy(ref, dataset.id),
  ).wait;
  if (!context.mounted) return false;
  if (hasChildren == null) {
    SnackBarHelper.error(context, 'Could not check for child datasets');
    return false;
  }
  final apps = ref.exists(truenasAppsProvider)
      ? ref.read(truenasAppsProvider).asData?.value ?? const <TrueNasApp>[]
      : const <TrueNasApp>[];
  final question = datasetDeleteQuestion(
    dataset,
    hasChildren: hasChildren,
    attachments: usedBy,
    appTitles: {for (final app in apps) app.name: app.title},
  );
  final result = await showAppConfirmDialog(
    context: context,
    title: question.title,
    message: question.message,
    confirmLabel: question.confirmLabel,
  );
  if (!result.confirmed || !context.mounted) return false;

  return runTrueNasAction(
    context,
    ref,
    action: () => ref.read(truenasDatasetApiProvider).deleteDataset(dataset.id),
    successMessage: 'Deleted ${dataset.shortName}',
    failureMessage: 'Could not delete dataset',
    invalidate: [truenasDatasetTreeProvider],
  );
}

Future<void> createSnapshotFlow(
  BuildContext context,
  WidgetRef ref,
  String dataset,
) async {
  final values = await showTrueNasFormSheet(
    context: context,
    title: 'New snapshot',
    subtitle: dataset,
    submitLabel: 'Create',
    fields: [
      const TrueNasFormField(
        key: 'name',
        label: 'Snapshot name',
        required: true,
        hint: 'manual-2025-01-01',
      ),
      const TrueNasFormField(
        key: 'recursive',
        label: 'Recursive',
        boolField: true,
      ),
    ],
  );
  if (values == null || !context.mounted) return;

  await runTrueNasAction(
    context,
    ref,
    action: () async {
      final namespace = await ref.read(truenasSnapshotNamespaceProvider.future);
      await ref
          .read(truenasDatasetApiProvider)
          .createSnapshot(
            dataset,
            values['name'] as String,
            namespace: namespace,
            recursive: values['recursive'] == true,
          );
    },
    successMessage: 'Snapshot created',
    failureMessage: 'Could not create snapshot',
    invalidate: [truenasSnapshotsProvider(dataset)],
  );
}
