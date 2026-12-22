import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/app_spacing.dart';

/// The `Update` chip beside a row's name, when the server says a newer image or
/// package is waiting.
///
/// **A notice, not a control.** Blue, because an update waiting is information
/// and nothing is wrong: the tone rule keeps amber for faults and red for a
/// server that did not answer. The word is the same on every service that has
/// one (TrueNAS's apps, Unraid's containers), so a person learns it once.
///
/// On Unraid it is all there is: `updateContainer` is not in the API at the
/// floor (4.25.3), so the update cannot be started from the app. A badge that
/// only says so is honest; a button whose document the server rejects is not.
class UpdateBadge extends StatelessWidget {
  const UpdateBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s,
        vertical: AppSpacing.x2s,
      ),
      decoration: ShapeDecoration(
        color: statusToneColor(
          colorScheme,
          StatusTone.info,
        ).withValues(alpha: 0.16),
        shape: RoundedSuperellipseBorder(
          borderRadius: BorderRadius.circular(AppRadius.thumb),
        ),
      ),
      child: Text(
        'Update',
        style: Theme.of(context).textTheme.labelSmall!
            .weight(FontWeight.w600)
            // The ink walks against the tint it sits on, not against the page.
            .copyWith(
              color: statusToneColor(
                colorScheme,
                StatusTone.info,
                surface: colorScheme.surface,
              ),
            ),
      ),
    );
  }
}
