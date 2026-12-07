import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/platform/browser_opener.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_system_lines.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_diagnostics_screen.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_power_card.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_services_providers.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

/// The System tab: every setting of the server as one line each, in the order
/// TrueNAS's own web UI keeps them. A row shows the value it has read, or its
/// description while that value loads or when its read fails. The page behind
/// a row shows the failure, never this list.
///
/// Four pages have no line on this list and open in TrueNAS's web UI instead
/// (`trueNasWebUiUri`): the app has no page for them yet.
class TrueNasSystemHubScreen extends ConsumerWidget {
  const TrueNasSystemHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = updateLine(
      ref.watch(truenasUpdateStatusProvider).asData?.value,
    );
    final services = servicesLine(
      ref.watch(truenasServicesProvider).asData?.value,
    );
    final general = generalLine(
      ref.watch(truenasGeneralConfigProvider).asData?.value,
    );
    final network = networkLine(
      config: ref.watch(truenasNetworkConfigProvider).asData?.value,
      interfaces: ref.watch(truenasInterfacesProvider).asData?.value,
    );
    final usersAndGroups = usersAndGroupsLine(
      users: ref.watch(truenasUsersProvider).asData?.value,
      groups: ref.watch(truenasGroupsProvider).asData?.value,
    );
    final certificates = certificatesLine(
      ref.watch(truenasCertificatesProvider).asData?.value,
    );
    final email = emailLine(ref.watch(truenasMailConfigProvider).asData?.value);
    final alerts = alertServicesLine(
      ref.watch(truenasAlertServicesProvider).asData?.value,
    );
    final timeServers = timeServersLine(
      ref.watch(truenasNtpServersProvider).asData?.value,
    );

    final well = ServiceTabWell.insetOf(context);
    return TrueNasSectionScaffold(
      title: 'System',
      capabilityAreas: {TrueNasCapabilityArea.power.key},
      body: RefreshIndicator(
        onRefresh: () => _refreshAll(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg + well,
            AppSpacing.md,
            AppSpacing.lg + well,
            FloatingNavBarMetrics.getScrollViewBottomPadding(context),
          ),
          children: [
            const SectionHeader.flush(
              title: 'This machine',
              showChevron: false,
            ),
            const SizedBox(height: AppSpacing.sm),
            SettingsGroupCard.choices(
              children: [
                _SystemRow(
                  title: 'Update',
                  description: 'Check for a new version',
                  line: update,
                  onTap: () => _open(context, 'update'),
                ),
                _SystemRow(
                  title: 'Services',
                  description: 'Start and stop',
                  line: services,
                  onTap: () => _open(context, 'services'),
                ),
                const TrueNasPowerCard(),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader.flush(title: 'Settings', showChevron: false),
            const SizedBox(height: AppSpacing.sm),
            SettingsGroupCard.choices(
              children: [
                _SystemRow(
                  title: 'General',
                  description: 'Time zone and web UI',
                  line: general,
                  onTap: () => _open(context, 'general'),
                ),
                _SystemRow(
                  title: 'Network',
                  description: 'Interfaces and name servers',
                  line: network,
                  onTap: () => _open(context, 'network'),
                ),
                _SystemRow(
                  title: 'Users and groups',
                  description: 'Who signs in',
                  line: usersAndGroups,
                  onTap: () => _open(context, 'credentials'),
                ),
                _SystemRow(
                  title: 'Certificates',
                  description: 'TLS certificates',
                  line: certificates,
                  onTap: () => _open(context, 'certificates'),
                ),
                _SystemRow(
                  title: 'Email',
                  description: 'How alerts are sent',
                  line: email,
                  onTap: () => _open(context, 'email'),
                ),
                _SystemRow(
                  title: 'Alert services',
                  description: 'Where alerts go',
                  line: alerts,
                  onTap: () => _open(context, 'alert-settings'),
                ),
                _SystemRow(
                  title: 'Time servers',
                  description: 'Keeping the clock right',
                  line: timeServers,
                  onTap: () => _open(context, 'ntp'),
                ),
                _SystemRow(
                  title: 'Advanced',
                  description: 'Console, syslog and sign-in banner',
                  onTap: () => _open(context, 'advanced'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            const SectionHeader.flush(
              title: 'Only in TrueNAS, for now',
              showChevron: false,
            ),
            const SizedBox(height: AppSpacing.sm),
            SettingsGroupCard.choices(
              children: [
                for (final page in _webUiPages)
                  _WebUiRow(
                    title: page.title,
                    onTap: () => _openWebUi(context, ref, page.path),
                  ),
              ],
            ),
            if (kDebugMode) ...[
              const SizedBox(height: AppSpacing.lg),
              // Entry point for inspecting raw JSON-RPC responses. Debug builds
              // only: the screen dumps server payloads verbatim with a copy
              // button, which must never ship to release even while today's
              // probes are limited to non-sensitive methods. It stays
              // route-less on purpose (decision 37): a `go_router` path would
              // be reachable by deep link in a release build, where
              // `kDebugMode` no longer guards anything.
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const TrueNasDiagnosticsScreen(),
                  ),
                ),
                icon: const Icon(
                  Icons.bug_report_rounded,
                  size: DesignTokens.sizeIcon,
                ),
                label: const Text('Diagnostics\u00A0· debug builds only'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context, String section) =>
      context.push(ServiceRoutes.truenasSystemSection(section));

  /// Re-reads every value on the page, so a pull shows the server as it is.
  /// A read that fails leaves its row on its description; the pull never
  /// throws.
  Future<void> _refreshAll(WidgetRef ref) async {
    final reads = <Future<Object?> Function()>[
      () => ref.refresh(truenasSystemInfoProvider.future),
      () => ref.refresh(truenasServicesProvider.future),
      () => ref.refresh(truenasUpdateStatusProvider.future),
      () => ref.refresh(truenasGeneralConfigProvider.future),
      () => ref.refresh(truenasNetworkConfigProvider.future),
      () => ref.refresh(truenasInterfacesProvider.future),
      () => ref.refresh(truenasUsersProvider.future),
      () => ref.refresh(truenasGroupsProvider.future),
      () => ref.refresh(truenasCertificatesProvider.future),
      () => ref.refresh(truenasMailConfigProvider.future),
      () => ref.refresh(truenasAlertServicesProvider.future),
      () => ref.refresh(truenasNtpServersProvider.future),
    ];
    await Future.wait([
      for (final read in reads) read().then<void>((_) {}, onError: (_) {}),
    ]);
  }

  /// Opens TrueNAS's web UI at [path] in the browser, at the address the
  /// connection reaches now. A SnackBar when nothing opens.
  Future<void> _openWebUi(
    BuildContext context,
    WidgetRef ref,
    String path,
  ) async {
    final instance = ref.read(activeInstanceProvider(ServiceKey.truenas));
    final reached = instance == null
        ? null
        : ref.read(connectionReachProvider(instance.id))?.url;
    final uri = trueNasWebUiUri(reached ?? '', path);
    var opened = false;
    if (uri != null) {
      try {
        opened = await ref.read(browserOpenerProvider).open(uri);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && context.mounted) {
      SnackBarHelper.error(context, "Could not open TrueNAS's web UI");
    }
  }
}

/// The pages TrueNAS keeps and this app does not yet, by their web UI path.
const _webUiPages = <({String title, String path})>[
  (title: 'Directory services', path: '/ui/credentials/directory-services'),
  (title: 'Boot environments', path: '/ui/system/boot'),
  (title: 'Audit log', path: '/ui/system/audit'),
  (title: 'Shell', path: '/ui/system/shell'),
];

/// One setting: its title, and its value as the line the page read, or its
/// description. A tone adds a dot and names it, in words, for those who do not
/// see it.
class _SystemRow extends StatelessWidget {
  const _SystemRow({
    required this.title,
    required this.description,
    required this.onTap,
    this.line,
  });

  final String title;
  final String description;
  final TrueNasSystemLine? line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tone = line?.tone;
    return SettingsCard.grouped(
      title: title,
      subtitle: line?.text ?? description,
      subtitleLeading: tone == null
          ? null
          : Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: statusToneColor(
                  colorScheme,
                  tone,
                  surface: colorScheme.surfaceContainer,
                ),
                shape: BoxShape.circle,
              ),
            ),
      subtitleLeadingLabel: tone == null ? null : _toneLabel(tone),
      // A value wraps to a second line at large text sizes rather than
      // being cut with an ellipsis; a third line would be the page's problem.
      subtitleMaxLines: 2,
      onTap: onTap,
    );
  }

  static String _toneLabel(StatusTone tone) => switch (tone) {
    StatusTone.warning => StateWord.needsYou.label,
    StatusTone.info => 'New version',
    _ => 'Notice',
  };
}

/// A page only the web UI has: no line, and the open-in-new glyph where the
/// chevron would be.
class _WebUiRow extends StatelessWidget {
  const _WebUiRow({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SettingsCard.grouped(
      title: title,
      semanticHint: "Opens in TrueNAS's web UI",
      trailing: ExcludeSemantics(
        child: Icon(
          Icons.open_in_new_rounded,
          size: DesignTokens.sizeIcon,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      onTap: onTap,
    );
  }
}
