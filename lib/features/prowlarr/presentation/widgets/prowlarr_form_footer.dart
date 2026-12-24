import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/features/prowlarr/presentation/widgets/prowlarr_field_inputs.dart';

/// The end of a Prowlarr form: Test and Save side by side and, for a thing that
/// is already there, the way to delete it.
class ProwlarrFormFooter extends StatelessWidget {
  const ProwlarrFormFooter({
    super.key,
    required this.testing,
    required this.saving,
    required this.isNew,
    required this.onTest,
    required this.onSave,
    required this.deleteLabel,
  });

  final bool testing;
  final bool saving;
  final bool isNew;
  final VoidCallback onTest;
  final VoidCallback onSave;
  final String deleteLabel;

  static const _working = SizedBox(
    width: 16,
    height: 16,
    child: CircularProgressIndicator(strokeWidth: 2),
  );

  @override
  Widget build(BuildContext context) {
    final busy = testing || saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: busy ? null : onTest,
                icon: testing
                    ? _working
                    : const Icon(
                        Symbols.network_check_rounded,
                        size: DesignTokens.sizeIcon,
                      ),
                label: const Text('Test'),
              ),
            ),
            const SizedBox(width: AppSpacing.m),
            Expanded(
              child: FilledButton.icon(
                onPressed: busy ? null : onSave,
                icon: saving
                    ? _working
                    : const Icon(
                        Symbols.save_rounded,
                        size: DesignTokens.sizeIcon,
                      ),
                label: Text(isNew ? 'Add' : 'Save'),
              ),
            ),
          ],
        ),
        if (!isNew) ...[
          const SizedBox(height: AppSpacing.m),
          TextButton.icon(
            onPressed: busy
                ? null
                : () => Navigator.of(
                    context,
                  ).pop(ProwlarrFormOutcome.deleteRequested),
            icon: const Icon(
              Symbols.delete_rounded,
              size: DesignTokens.sizeIconS,
            ),
            // The theme's own text button: red means unreachable and nothing
            // else, and the confirmation this opens says what goes.
            label: Text(deleteLabel),
          ),
        ],
      ],
    );
  }
}
