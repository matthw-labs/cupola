// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cupola/core/app_identity.dart';
import 'package:cupola/demo/in_demo.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/data/whats_new_provider.dart';
import 'package:cupola/features/settings/domain/whats_new.dart';
import 'package:cupola/features/settings/presentation/widgets/whats_new_sheet.dart';

/// Offers this release's notes once, on the Home's first frame.
///
/// Wraps the Home. The offer waits for the Home to be the route on top, so it
/// never lands over a sheet or a dialog; it is never made over onboarding and
/// never in the demo, where nothing is stored. A build is recorded before its
/// sheet opens, so a sheet that is dismissed or interrupted is not offered
/// again.
class WhatsNewOnHome extends ConsumerStatefulWidget {
  const WhatsNewOnHome({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<WhatsNewOnHome> createState() => _WhatsNewOnHomeState();
}

class _WhatsNewOnHomeState extends ConsumerState<WhatsNewOnHome> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _offer();
    });
  }

  bool get _onTop => ModalRoute.of(context)?.isCurrent ?? true;

  Future<void> _offer() async {
    if (ref.read(inDemoProvider)) return;
    if (!ref.read(onboardingCompletedProvider)) return;
    if (!_onTop) return;
    final prefs = _preferencesOrNull();
    if (prefs == null) return;

    final notes = await ref.read(whatsNewNotesProvider.future);
    if (!mounted || !_onTop) return;

    final step = whatsNewOnHome(
      seenBuild: prefs.getInt(kWhatsNewSeenBuildKey),
      build: kAppBuild,
      hasNotes: notes.isNotEmpty,
      onboardedAtStartup: ref.read(initialOnboardingCompletedProvider),
    );
    if (step == WhatsNewStep.nothing) return;
    await prefs.setInt(kWhatsNewSeenBuildKey, kAppBuild);
    if (step != WhatsNewStep.show || !mounted) return;
    await showWhatsNewSheet(context, notes);
  }

  SharedPreferences? _preferencesOrNull() {
    try {
      return ref.read(sharedPreferencesProvider);
    } catch (_) {
      // No preferences in this run (a widget test's container): nothing is
      // recorded, so nothing is offered either.
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
