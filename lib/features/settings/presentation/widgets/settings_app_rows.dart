import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_breakpoints.dart';
import 'package:cupola/core/app_identity.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/service_ring.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/demo/in_demo.dart';
import 'package:cupola/features/onboarding/data/onboarding_provider.dart';
import 'package:cupola/features/settings/data/donation_service.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/data/whats_new_provider.dart';
import 'package:cupola/features/settings/domain/feedback_diagnostics.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/settings/domain/trademark_notice.dart';
import 'package:cupola/features/settings/presentation/widgets/donation_sheet.dart';
import 'package:cupola/features/settings/presentation/widgets/whats_new_sheet.dart';

/// The rows about the app rather than about the stack: About, Revisit
/// onboarding, Reset app data.
///
/// **One set, two layouts.** They lived only in the phone index
/// (`SettingsHomeScreen`), so on a window wide enough for the rail, where
/// `/settings` is the summary pane and every other row became a rail section:
/// the licence page, the feedback address, the donation sheet, the onboarding
/// replay and Reset had no door at all. None of them is a page, so none belongs
/// on the rail; the pane shows them as cards in its own grammar, and both
/// layouts build the same rows from here so they cannot drift.

final Uri _githubUri = Uri.parse('https://github.com/matthw-labs/cupola');
final Uri _privacyUri = Uri.parse('https://get-seekarr.org/privacy');

/// What's new (when this build has notes), Privacy, GitHub, Send feedback,
/// Support development, Licenses & trademarks: the rows of the About group, in
/// that order. The requester's group has no GitHub: source, issues and releases
/// are for whoever runs the app's servers, and she asks for movies. It has the
/// other rows, and Privacy is for her too.
///
/// [showsWhatsNew] is whether this build has notes, which the caller watches
/// (`whatsNewAvailableProvider`): a row that is not there leaves no gap, where
/// a row that is empty would leave a divider with nothing under it.
List<Widget> settingsAboutRows(
  BuildContext context, {
  Audience audience = Audience.operator,
  bool showsWhatsNew = false,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  return [
    if (showsWhatsNew) const SettingsWhatsNewRow(),
    SettingsCard.grouped(
      leading: const Icon(
        Symbols.privacy_tip_rounded,
        size: DesignTokens.sizeIcon,
      ),
      title: 'Privacy',
      subtitle: 'Nothing leaves your device for us',
      semanticHint: 'opens the privacy page in your browser',
      onTap: () => _launchExternalUri(
        context: context,
        uri: _privacyUri,
        failureMessage: 'Unable to open the privacy page.',
      ),
    ),
    if (audience == Audience.operator)
      SettingsCard.grouped(
        leading: const Icon(Symbols.code_rounded, size: DesignTokens.sizeIcon),
        title: 'GitHub',
        subtitle: 'Source, issues and releases',
        accentColor: colorScheme.onSurfaceVariant,
        semanticHint: 'opens the repository in your browser',
        onTap: () => _launchExternalUri(
          context: context,
          uri: _githubUri,
          failureMessage: 'Unable to open the GitHub repository.',
        ),
      ),
    SettingsFeedbackRow(audience: audience),
    SettingsCard.grouped(
      leading: const Icon(
        Symbols.favorite_rounded,
        size: DesignTokens.sizeIcon,
      ),
      title: 'Support development',
      subtitle: 'Buy us a coffee',
      onTap: () => _openDonation(context),
    ),
    // The only way into the licence page. `main.dart` registers each bundled
    // font's OFL with the registry, and the OFL's one condition on a bundling
    // binary is that its text travels with it, which it did not, in any
    // build, while nothing in the app opened the page.
    SettingsCard.grouped(
      leading: const Icon(Symbols.gavel_rounded, size: DesignTokens.sizeIcon),
      title: 'Licenses & trademarks',
      subtitle: 'Open-source licenses and trademark notices',
      accentColor: colorScheme.onSurfaceVariant,
      onTap: () => showLicensePage(
        context: context,
        applicationName: kAppName,
        applicationVersion: kAppRelease,
        applicationIcon: const Padding(
          padding: EdgeInsets.all(AppSpacing.m),
          child: CupolaMark.sized(56),
        ),
        applicationLegalese: trademarkNotice,
      ),
    ),
  ];
}

/// Opens this release's notes, the same sheet the Home offers once. Built only
/// when the build has notes (`showsWhatsNew`), so its lines are already loaded.
class SettingsWhatsNewRow extends ConsumerWidget {
  const SettingsWhatsNewRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsCard.grouped(
      leading: const Icon(
        Symbols.auto_awesome_rounded,
        size: DesignTokens.sizeIcon,
      ),
      title: "What's new",
      subtitle: kAppRelease,
      semanticHint: 'opens the notes for this release',
      onTap: () {
        final lines = ref.read(whatsNewNotesProvider).value ?? const <String>[];
        if (lines.isEmpty) return;
        showWhatsNewSheet(context, lines);
      },
    );
  }
}

/// Opens the email composer with a subject and the block of
/// `feedbackDiagnostics`: the app, the platform, the theme and the kinds of
/// service. Nothing else about the device or the connections goes in.
class SettingsFeedbackRow extends ConsumerWidget {
  const SettingsFeedbackRow({super.key, this.audience = Audience.operator});

  /// Who the app is for: a requester's mail names no service.
  final Audience audience;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsCard.grouped(
      leading: const Icon(
        Symbols.feedback_rounded,
        size: DesignTokens.sizeIcon,
      ),
      title: 'Send feedback',
      subtitle: 'Email us',
      semanticHint: 'opens your email composer',
      onTap: () => _sendFeedback(context, ref, audience),
    );
  }
}

Future<void> _sendFeedback(
  BuildContext context,
  WidgetRef ref,
  Audience audience,
) {
  final settings = ref.read(currentSettingsProvider);
  final os = kIsWeb ? null : Platform.operatingSystem;
  final mobile = os == 'ios' || os == 'android';
  final width = MediaQuery.sizeOf(context).width;
  final body = feedbackDiagnostics(
    release: kAppRelease,
    build: kAppBuild,
    operatingSystem: os,
    operatingSystemVersion: kIsWeb ? null : Platform.operatingSystemVersion,
    deviceClass: mobile
        ? (width >= AppBreakpoints.touchRail ? 'tablet' : 'phone')
        : null,
    theme: settings.themeMode,
    services: feedbackServiceCounts(settings),
    demo: ref.read(inDemoProvider),
    householdMember: audience == Audience.requester,
  );
  return _launchExternalUri(
    context: context,
    uri: feedbackMailUri(body),
    failureMessage: 'Unable to open the email composer.',
  );
}

/// The way to the code another device copies this one's services from. Built
/// for the operator with at least one connection to hand over: the requester
/// has none, and a device with nothing set up has nothing to copy.
///
/// One row for both layouts, like the rows around it: the phone's index puts
/// it in the group before About and the window's summary in its Onboarding
/// card, the last group before About on either.
///
/// [SettingsAnotherDeviceRow.offeredFor] is when to build it.
class SettingsAnotherDeviceRow extends StatelessWidget {
  const SettingsAnotherDeviceRow({super.key});

  /// Whether [settings] has a connection to hand over: one set up, or a Seerr
  /// account that signed out and keeps its address and login. What the
  /// Welcome's own gate asks (`showsWelcome`).
  static bool offeredFor(SettingsModel settings) =>
      ServiceKey.values.any(settings.hasServiceConnection);

  @override
  Widget build(BuildContext context) {
    return SettingsCard.grouped(
      leading: const Icon(
        Symbols.qr_code_2_rounded,
        size: DesignTokens.sizeIcon,
      ),
      title: 'Set up another device',
      subtitle: 'Copy everything to a new phone',
      semanticHint: 'opens a code the other device copies from',
      onTap: () => context.push(ServiceRoutes.settingsAnotherDevice),
    );
  }
}

/// Opens the Welcome again, after asking: nothing set up is touched.
class SettingsRevisitOnboardingRow extends ConsumerWidget {
  const SettingsRevisitOnboardingRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsCard.grouped(
      leading: const Icon(Symbols.replay_rounded, size: DesignTokens.sizeIcon),
      title: 'Revisit onboarding',
      subtitle: 'See the Welcome again',
      semanticHint: 'opens the Welcome',
      onTap: () => _confirmRevisitOnboarding(context, ref),
    );
  }

  Future<void> _confirmRevisitOnboarding(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result = await showAppConfirmDialog(
      context: context,
      icon: Symbols.replay_rounded,
      title: 'Revisit onboarding?',
      message:
          "You'll see the Welcome again. Nothing about your services or "
          'settings is changed or removed.',
      confirmLabel: 'Revisit onboarding',
      enterConfirms: true,
    );

    if (!result.confirmed) return;
    if (!context.mounted) return;
    // Pushed, so Back returns here: the Welcome is never redirected away
    // from, and nothing about the connections or the flag changes.
    context.push(ServiceRoutes.welcome);
  }
}

/// Clears every service, credential and preference, behind its confirmation,
/// on both layouts.
class SettingsResetAppDataRow extends ConsumerWidget {
  const SettingsResetAppDataRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SettingsCard.grouped(
      leading: const Icon(
        Symbols.restart_alt_rounded,
        size: DesignTokens.sizeIcon,
      ),
      title: 'Reset app data',
      subtitle: 'Clear all services, settings, and restart onboarding',
      // The row's default accent, like every other settings row: red means
      // unreachable and nothing else, and the confirmation says what goes.
      onTap: () => _confirmReset(context, ref),
    );
  }

  Future<void> _confirmReset(BuildContext context, WidgetRef ref) async {
    final result = await showAppConfirmDialog(
      context: context,
      icon: Symbols.restart_alt_rounded,
      title: 'Reset all data?',
      message:
          'This clears all saved services, credentials, and preferences. '
          'Onboarding will restart. This cannot be undone.',
      confirmLabel: 'Reset app data',
    );

    if (!result.confirmed) return;

    try {
      await ref.read(settingsProvider.notifier).resetSettings();
      await markOnboardingIncomplete(ref);
    } catch (e) {
      if (!context.mounted) return;
      SnackBarHelper.error(context, "Could not reset app data.", detail: e);
    }
  }
}

Future<void> _openDonation(BuildContext context) async {
  if (DonationService.usesIAP) {
    final useFallback = await AppBottomSheet.show<bool>(
      context: context,
      title: 'Support Cupola',
      icon: Symbols.favorite_rounded,
      builder: (_) => const DonationSheet(),
    );
    // Sheet returned true when IAP products aren't available: open Ko-fi.
    if (useFallback == true && context.mounted) {
      final launched = await DonationService.launchKofi();
      if (!launched && context.mounted) {
        SnackBarHelper.info(context, 'Unable to open the donation page.');
      }
    }
  } else {
    final launched = await DonationService.launchKofi();
    if (!launched && context.mounted) {
      SnackBarHelper.info(context, 'Unable to open the donation page.');
    }
  }
}

Future<void> _launchExternalUri({
  required BuildContext context,
  required Uri uri,
  required String failureMessage,
}) async {
  final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!launched && context.mounted) {
    SnackBarHelper.info(context, failureMessage);
  }
}
