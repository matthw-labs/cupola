import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/platform/browser_opener.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_system_words.dart';
import 'package:cupola/features/unraid/presentation/unraid_overview_provider.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

/// The System tab: the services the box runs and the settings it keeps, read
/// only, in the row shape TrueNAS's System hub uses.
///
/// **Read only is the whole page.** Both schema captures declare
/// `Query.services` and `Query.vars`, and neither declares a service or a
/// `vars` mutation, so there is no control to offer. Each row says `read only`
/// under its value, and the two groups say why once.
///
/// The release is the same `info` the Overview reads, so the two pages cannot
/// disagree about which Unraid answered.
class UnraidSystemScreen extends ConsumerWidget {
  const UnraidSystemScreen({super.key, this.topPadding = 0});

  /// Room the glass band and the tab bar take above this page, since they
  /// float over it rather than pushing it down.
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Checked **before** any provider is read, for the reason every Unraid
    // tab checks it: the client throws when Unraid is not configured, and a
    // throwing `FutureProvider` schedules a retry for a condition no waiting
    // changes.
    final isConfigured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.unraid);

    return AmbientScaffold(
      accent: ServiceKey.unraid.accent,
      body: SafeArea(
        bottom: false,
        child: isConfigured
            ? _SystemBody(topPadding: topPadding)
            : NotConfiguredPlaceholder.forService(ServiceKey.unraid),
      ),
    );
  }
}

class _SystemBody extends ConsumerWidget {
  const _SystemBody({required this.topPadding});

  final double topPadding;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(unraidInfoProvider);
    ref.invalidate(unraidServicesProvider);
    ref.invalidate(unraidVarsProvider);
    await Future<void>.delayed(AppAnimation.durationMd);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final well = ServiceTabWell.insetOf(context);
    final services = ref.watch(unraidServicesProvider);
    final vars = ref.watch(unraidVarsProvider);
    final info = ref.watch(unraidInfoProvider);
    final column = EdgeInsets.symmetric(horizontal: AppSpacing.gutter + well);

    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          column.left,
          topPadding,
          column.right,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          const SectionHeader.flush(title: 'This machine', showChevron: false),
          const SizedBox(height: AppSpacing.m),
          AsyncValueWidget<UnraidInfo>.section(
            value: info,
            service: ServiceKey.unraid,
            consequence: 'its release is not shown',
            loadingLabel: 'Loading the release',
            skeleton: const ListRowsShimmer(count: 1),
            onRetry: () => ref.invalidate(unraidInfoProvider),
            data: (info) => SettingsGroupCard.choices(
              children: [
                _ReadOnlyRow(
                  title: 'Release',
                  value: [
                    info.distro,
                    info.version,
                  ].where((part) => part.trim().isNotEmpty).join(' ').trim(),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.gutter),
          SectionHeader.flush(
            title: 'Services',
            subtitle: 'Read only in Cupola: Unraid declares no service write.',
            showChevron: false,
          ),
          const SizedBox(height: AppSpacing.m),
          AsyncValueWidget<List<UnraidService>>.section(
            value: services,
            service: ServiceKey.unraid,
            consequence: 'its services are not shown',
            loadingLabel: 'Loading the services',
            skeleton: const ListRowsShimmer(count: 3),
            onRetry: () => ref.invalidate(unraidServicesProvider),
            isEmpty: (list) => list.isEmpty,
            emptyBuilder: const AppEmptyState(
              icon: Symbols.dns_rounded,
              title: 'No services',
              message: 'Unraid reports no services on this server.',
            ),
            data: (list) => SettingsGroupCard.choices(
              children: [
                for (final service in list)
                  _ReadOnlyRow(
                    title: service.name,
                    value: unraidServiceLine(service),
                    // Green for a service that is up; a service that is not
                    // is backlog, not a fault: somebody may have stopped it.
                    tone: service.online == true
                        ? StatusTone.success
                        : StatusTone.neutral,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.gutter),
          SectionHeader.flush(
            title: 'Settings',
            subtitle:
                'Read only in Cupola: Unraid declares no write for these.',
            showChevron: false,
          ),
          const SizedBox(height: AppSpacing.m),
          AsyncValueWidget<UnraidVars>.section(
            value: vars,
            service: ServiceKey.unraid,
            consequence: 'its settings are not shown',
            loadingLabel: 'Loading the settings',
            skeleton: const ListRowsShimmer(count: 4),
            onRetry: () => ref.invalidate(unraidVarsProvider),
            data: (vars) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsGroupCard.choices(
                  children: [
                    _ReadOnlyRow(
                      title: 'Hostname',
                      value: vars.hostname,
                      machine: true,
                    ),
                    _ReadOnlyRow(title: 'Time zone', value: vars.timeZone),
                    _ReadOnlyRow(
                      title: 'Time servers',
                      value: unraidNtpWord(vars),
                      machine: true,
                    ),
                    _ReadOnlyRow(
                      title: 'Start array',
                      value: unraidStartArrayWord(vars.startArray),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.gutter),
                const SectionHeader.flush(title: 'Network', showChevron: false),
                const SizedBox(height: AppSpacing.m),
                SettingsGroupCard.choices(
                  children: [
                    _ReadOnlyRow(
                      title: 'HTTP port',
                      value: unraidPortWord(vars.httpPort),
                    ),
                    _ReadOnlyRow(
                      title: 'HTTPS port',
                      value: unraidPortWord(vars.httpsPort),
                    ),
                    _ReadOnlyRow(
                      title: 'SSL',
                      value: unraidSwitchWord(vars.useSsl),
                    ),
                    _ReadOnlyRow(
                      title: 'SSH',
                      value: unraidSwitchWord(vars.useSsh, port: vars.sshPort),
                    ),
                    _ReadOnlyRow(
                      title: 'Telnet',
                      value: unraidSwitchWord(
                        vars.useTelnet,
                        port: vars.telnetPort,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.gutter),
          const SectionHeader.flush(
            title: 'Only in Unraid',
            showChevron: false,
          ),
          const SizedBox(height: AppSpacing.m),
          SettingsGroupCard.choices(
            children: [
              SettingsCard.grouped(
                title: 'Open in Unraid',
                subtitle: 'The box\'s own web interface',
                trailing: ExcludeSemantics(
                  child: Icon(
                    Symbols.open_in_new_rounded,
                    size: DesignTokens.sizeIcon,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                onTap: () => openUnraidWebUi(context, ref),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One setting or fact: its name, and its value followed by `read only`.
///
/// The value is the subtitle the way TrueNAS's hub draws a row's line; the
/// trailing eye says the page cannot change it without colour, and the words
/// say it for anyone who cannot see the eye.
class _ReadOnlyRow extends StatelessWidget {
  const _ReadOnlyRow({
    required this.title,
    required this.value,
    this.tone,
    this.machine = false,
  });

  final String title;

  /// The line under the name, or an empty string when Unraid sent nothing:
  /// the dash stands in for a figure nobody sent.
  final String? value;

  /// The dot's tone, when the row's value is a state (a service up or not).
  final StatusTone? tone;

  /// Whether the value is a machine string (a hostname, a server name) and
  /// sets in the mono face.
  final bool machine;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final figure = value == null || value!.trim().isEmpty
        ? Lexicon.noFigure
        : value!.trim();
    return SettingsCard.grouped(
      title: title,
      subtitle: [figure, 'read only'].join(dotSeparator),
      // A machine string is held still (a host name, a NTP server) and never
      // sets the sentence around it in mono: the two are one Text, so the
      // face is chosen for the reader, not for the figure.
      subtitleMaxLines: 3,
      subtitleLeading: tone == null
          ? null
          : Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: statusToneColor(
                  colorScheme,
                  tone!,
                  surface: colorScheme.surfaceContainer,
                ),
                shape: BoxShape.circle,
              ),
            ),
      trailing: ExcludeSemantics(
        child: Icon(
          machine ? Symbols.terminal_rounded : Symbols.visibility_rounded,
          fill: machine ? 1 : 0,
          size: DesignTokens.sizeIcon,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Opens Unraid's own web UI in the browser, at the address the connection
/// reaches now. A SnackBar when nothing opens.
Future<void> openUnraidWebUi(BuildContext context, WidgetRef ref) async {
  final instance = ref.read(activeInstanceProvider(ServiceKey.unraid));
  final reached = instance == null
      ? null
      : ref.read(connectionReachProvider(instance.id))?.url;
  final uri = unraidWebUiUri(reached ?? '');
  var opened = false;
  if (uri != null) {
    try {
      opened = await ref.read(browserOpenerProvider).open(uri);
    } catch (_) {
      opened = false;
    }
  }
  if (!opened && context.mounted) {
    SnackBarHelper.error(context, "Could not open Unraid's web UI");
  }
}

/// The origin of [reachedUrl], as a browser opens it. Null when it is not an
/// address the browser can open.
///
/// Only the origin is kept: Unraid's web UI is the root of the address its
/// API answers on, so the path, the query and any user part are dropped.
Uri? unraidWebUiUri(String reachedUrl) {
  final reached = Uri.tryParse(reachedUrl);
  if (reached == null || reached.host.isEmpty) return null;
  final scheme = switch (reached.scheme.toLowerCase()) {
    'http' || 'ws' => 'http',
    'https' || 'wss' => 'https',
    _ => null,
  };
  if (scheme == null) return null;
  return Uri(
    scheme: scheme,
    host: reached.host,
    port: reached.hasPort ? reached.port : null,
    path: '/',
  );
}
