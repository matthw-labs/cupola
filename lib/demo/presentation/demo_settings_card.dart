import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/demo/demo_door.dart';
import 'package:cupola/demo/demo_session.dart';

/// The first thing in Settings while the demo runs: where the visitor is,
/// and the way out. Nothing outside the demo.
///
/// Leaving asks nothing: nothing real is lost, and the app starts again on
/// the onboarding it left.
class DemoSettingsCard extends ConsumerWidget {
  const DemoSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(demoRunningProvider)) return const SizedBox.shrink();
    final door = ref.watch(demoDoorProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsGroupCard(
          children: [
            const SettingsCard.grouped(
              leading: Icon(
                Symbols.cottage_rounded,
                size: DesignTokens.sizeIcon,
              ),
              title: "You're exploring a demo home",
              subtitle:
                  'Its servers are made up, and nothing you do here is kept.',
              subtitleMaxLines: 4,
            ),
            SettingsCard.grouped(
              leading: const Icon(
                Symbols.logout_rounded,
                size: DesignTokens.sizeIcon,
              ),
              title: 'Leave demo',
              subtitle: 'Back to the start, to set up your own',
              subtitleMaxLines: 2,
              semanticHint: 'ends the demo and opens the welcome',
              onTap: door?.leave,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.x2l),
      ],
    );
  }
}
