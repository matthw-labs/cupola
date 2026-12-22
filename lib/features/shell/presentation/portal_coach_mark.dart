/// The Portal's coach mark: a pill above the nav bar, shown when the user has
/// made [PortalHintsState.coachJourneyThreshold] manual switches without ever
/// opening the Portal: the moment of demonstrated need, not first launch.
///
/// Its × is the Settings → Hints → Portal switch (which turns it back on);
/// opening the Portal resets the need-counter and the pill retires by itself.
/// When it appears, the bar plays one demo bounce so the words and the physics
/// arrive together, except under Reduce Motion, where it only fades in.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_elevation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/shell/domain/portal_hints.dart';
import 'package:cupola/features/shell/presentation/service_portal.dart';

class PortalCoachMark extends ConsumerStatefulWidget {
  const PortalCoachMark({super.key, required this.controller});

  final ServicePortalController controller;

  @override
  ConsumerState<PortalCoachMark> createState() => _PortalCoachMarkState();
}

class _PortalCoachMarkState extends ConsumerState<PortalCoachMark> {
  bool _wasVisible = false;

  @override
  Widget build(BuildContext context) {
    final visible = ref.watch(
      portalHintsProvider.select((s) => s.coachVisible),
    );
    // Reduce Motion, read the way the shell's own demo bounce reads it: the
    // words still arrive, but nothing lifts: no bounce of the bar, and the
    // pill fades in place instead of sliding up into it.
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // A screen reader skips the bounce too, as the shell does: the bar moving
    // on its own shows nothing to someone who cannot see it, and moves the
    // focus rectangle under their finger.
    final screenReader = MediaQuery.accessibleNavigationOf(context);
    if (visible && !_wasVisible && !reduceMotion && !screenReader) {
      // The invitation arrives with the words: one bounce, not a loop.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.controller.playDemoBounce();
      });
    }
    _wasVisible = visible;

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = colorScheme.brightness == Brightness.dark;

    // Just above the bar. Inside a body with `extendBody: true` the Scaffold
    // hands down a MediaQuery whose padding.bottom ALREADY includes the whole
    // bottomNavigationBar (bar + safe area): that figure IS the bar's top
    // edge: do not add the bar's own metrics on top of it.
    return Positioned(
      left: 0,
      right: 0,
      bottom: MediaQuery.paddingOf(context).bottom + AppSpacing.m,
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedBuilder(
            // The coach does not talk over the Portal: as soon as t rises, it goes.
            animation: widget.controller.portal,
            builder: (context, child) => Opacity(
              opacity: (1 - widget.controller.portal.value * 3).clamp(0.0, 1.0),
              child: child,
            ),
            child: AnimatedSlide(
              offset: visible || reduceMotion
                  ? Offset.zero
                  : const Offset(0, 0.35),
              duration: AppAnimation.durationSm,
              curve: AppAnimation.emphasizedCurve,
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: AppAnimation.durationSm,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.only(left: AppSpacing.gutter),
                    decoration: ShapeDecoration(
                      color: colorScheme.surfaceContainerHigh,
                      shadows: AppElevation.level2(colorScheme),
                      shape: RoundedSuperellipseBorder(
                        borderRadius: AppRadius.borderRadiusButton,
                        side: BorderSide(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.12)
                              : colorScheme.outline,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Flexible: at 200% the hint wraps inside the mark
                        // rather than running 53pt out of the screen.
                        Flexible(
                          child: Text(
                            'Swipe up to open the Portal',
                            style: theme.textTheme.labelLarge?.weight(
                              FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        IconButton(
                          icon: Icon(
                            Symbols.close_rounded,
                            size: DesignTokens.sizeIcon,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            // The same switch as Settings → Hints → Portal.
                            ref
                                .read(portalHintsProvider.notifier)
                                .setEnabled(false);
                          },
                          tooltip: 'Turn this hint off',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
