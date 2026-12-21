import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';

/// What the Label plugin takes for a name, said before it refuses one.
const delugeLabelRule = 'Use letters without accents, digits, dots, - and _';

/// The one label of a torrent: a field to type it, and the labels Deluge holds
/// already as chips under it. Picking a chip writes the field and picking it
/// again empties it, so what the field says is always what will be sent.
///
/// Shared by the Add torrent dialog and the Labels tab's editor.
class DelugeLabelField extends StatelessWidget {
  const DelugeLabelField({
    super.key,
    required this.controller,
    required this.labels,
    required this.onChanged,
    required this.onSubmitted,
    this.errorText,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final List<String> labels;

  /// The text changed, by typing or by a chip: the owner rebuilds.
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final String? errorText;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final current = controller.text.trim().toLowerCase();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const ValueKey('deluge-label-field'),
          controller: controller,
          autofocus: autofocus,
          textInputAction: TextInputAction.done,
          onChanged: (_) => onChanged(),
          onSubmitted: (_) => onSubmitted(),
          decoration: InputDecoration(
            labelText: 'Label (optional)',
            hintText: 'movies',
            errorText: errorText,
          ),
        ),
        if (labels.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.m),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.x2s,
            children: [
              for (final label in labels)
                FilterChip(
                  label: Text(label),
                  selected: current == label,
                  onSelected: (selected) {
                    controller.text = selected ? label : '';
                    onChanged();
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }
}
