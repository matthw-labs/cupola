import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/widgets/value_field_dialog.dart';

Future<String?> showEditCategoryDialog(
  BuildContext context, {
  required String currentCategory,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => ValueFieldDialog<String>(
      title: 'Set category',
      initialText: currentCategory,
      labelText: 'Category',
      hintText: 'Leave empty to clear',
      resultOf: (raw) => raw,
    ),
  );
}

Future<List<String>?> showEditTagsDialog(
  BuildContext context, {
  required List<String> currentTags,
}) {
  return showDialog<List<String>>(
    context: context,
    builder: (_) => ValueFieldDialog<List<String>>(
      title: 'Set tags',
      initialText: currentTags.join(', '),
      labelText: 'Tags (comma-separated)',
      hintText: 'e.g. 4k, italian, dubbed',
      resultOf: _tagsOf,
    ),
  );
}

List<String> _tagsOf(String raw) => raw
    .split(',')
    .map((t) => t.trim())
    .where((t) => t.isNotEmpty)
    .toList(growable: false);
