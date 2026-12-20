import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/domain_section.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/onboarding/data/known_candidates_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_candidate.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/presentation/widgets/service_connection_row.dart';
import 'package:cupola/features/settings/presentation/widgets/settings_master_detail.dart';
import 'package:cupola/features/settings/presentation/widgets/test_all_connections_button.dart';
import 'package:cupola/features/shell/domain/shell_audience.dart';

/// Every service Cupola can talk to, and the state of each connection.
///
/// This is the one place a service's setup lives. The settings home used to
/// list configured services with their status while a second screen listed all
/// thirteen with a delete button and no status: two doors to the same room,
/// neither of them complete.
class SettingsConnectionsScreen extends ConsumerStatefulWidget {
  const SettingsConnectionsScreen({super.key});

  @override
  ConsumerState<SettingsConnectionsScreen> createState() =>
      _SettingsConnectionsScreenState();
}

class _SettingsConnectionsScreenState
    extends ConsumerState<SettingsConnectionsScreen> {
  final _scroll = ScrollController();

  /// The `Add a service` group: the readout's foot row brings it into view.
  final _addKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Read without a router above the screen, which some hosts draw it under.
      final focus = GoRouter.maybeOf(
        context,
      )?.routeInformationProvider.value.uri.queryParameters['focus'];
      if (focus == 'add') _revealAdd();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls the add group to the top of the list. The whole list is built, so
  /// the group's context exists from the first frame.
  void _revealAdd() {
    final target = _addKey.currentContext;
    if (target != null) Scrollable.ensureVisible(target, alignment: 0);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(currentSettingsProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final operator = ref.watch(shellAudienceProvider) == Audience.operator;

    // A Seerr account that signed out is among the connections, not among
    // the services to set up.
    final configured = ServiceKey.values
        .where(settings.hasServiceConnection)
        .toList(growable: false);
    final available = ServiceKey.values
        .where((service) => !settings.hasServiceConnection(service))
        .toList(growable: false);
    // What the connections that know others say, still to be added: offered
    // first, and simply absent while they have not answered or if they do not.
    final found =
        ref.watch(foundCandidatesProvider).asData?.value ??
        const <ConnectionCandidate>[];

    return AmbientScaffold(
      // No accent: a settings pane has no artwork, so its room is lit by the
      // neutral lamp, the fallback of `AmbientBackground`.
      appBar: const GlassAppBar.inPage(pageTitle: 'Connections'),
      body: SettingsMasterDetail(
        child: SingleChildScrollView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            0,
            AppSpacing.gutter,
            // The nav bar floats over this content and grows with the reading
            // size, so the last row is only reachable if the list reserves for it.
            FloatingNavBarMetrics.getScrollViewBottomPadding(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageTitle.flush('Connections'),
              if (found.isNotEmpty) ...[
                const SectionHeader.flush(
                  title: 'Ready to add',
                  showChevron: false,
                  subtitle:
                      'Your services already know these: the address, and the '
                      'key when they have it, are filled in.',
                ),
                const SizedBox(height: AppSpacing.m),
                SettingsGroupCard(
                  children: [
                    for (final candidate in found)
                      SettingsCard.grouped(
                        leading: Icon(
                          candidate.service.icon,
                          size: DesignTokens.sizeIcon,
                        ),
                        title: 'Add ${candidate.displayName}',
                        subtitle: candidate.knownLine,
                        // The add of the rows under it: this one only comes
                        // filled in.
                        trailing: Icon(
                          Symbols.add_rounded,
                          color: colorScheme.onSurfaceVariant,
                          size: DesignTokens.sizeIcon,
                        ),
                        semanticLabel:
                            'Add ${candidate.displayName}. '
                            '${candidate.knownLine}',
                        semanticHint: 'opens its form, filled in',
                        onTap: () => context.push(
                          ServiceRoutes.addFound(
                            candidate.service,
                            sourceId: candidate.source.connectionId,
                            name: candidate.displayName,
                            alongside: settings.hasServiceConnection(
                              candidate.service,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.x2l),
              ],
              if (configured.isNotEmpty) ...[
                SectionHeader.flushAction(
                  // Not "Answering": this section is what has an address saved,
                  // and one of them being unreachable is exactly why you are here.
                  title: 'Your services',
                  // The count and the command share the trailing slot: the chip
                  // says how much "all" is, and the button is the only way to
                  // re-ask without opening nineteen forms. `.action` is what
                  // keeps the button reachable; the plain header silences its
                  // own subtree, which would have left a nested control unnamed.
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CountChip(count: configured.length),
                      const SizedBox(width: AppSpacing.m),
                      const TestAllConnectionsButton(),
                    ],
                  ),
                  semanticLabel:
                      '${configured.length} of ${ServiceKey.values.length} '
                      'services set up',
                ),
                for (final domain in ServiceDomain.values)
                  ..._domainGroup(context, domain, configured),
                const SizedBox(height: AppSpacing.x2l),
              ],
              KeyedSubtree(
                key: _addKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SectionHeader.flush(
                      title: available.isEmpty
                          ? 'Everything is set up'
                          : 'Add a service',
                      showChevron: false,
                      subtitle: available.isEmpty
                          ? 'All ${ServiceKey.values.length} services Cupola supports '
                                'have an address saved.'
                          : 'Cupola talks straight to your instance. Nothing is stored '
                                'anywhere but this device.',
                    ),
                    if (available.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.m),
                      SettingsGroupCard(
                        children: [
                          for (final service in available)
                            ServiceConnectionRow(
                              service: service,
                              onTap: () => _open(context, service),
                            ),
                        ],
                      ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.m),
                        child: Icon(
                          Symbols.check_circle_rounded,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              // The shortest way to a second device: its own group, since it is
              // not a service. The operator's: a requester has nothing to copy
              // onto this device from another.
              if (operator) ...[
                const SizedBox(height: AppSpacing.x2l),
                SettingsGroupCard(
                  children: [
                    SettingsCard.grouped(
                      leading: const Icon(
                        Symbols.qr_code_scanner_rounded,
                        size: DesignTokens.sizeIcon,
                      ),
                      title: 'Copy from another device',
                      subtitle: 'Add what another device has',
                      semanticHint: 'opens the code of another device',
                      onTap: () => context.push(ServiceRoutes.welcomePair),
                    ),
                  ],
                ),
              ],
              // Omitted rather than shown empty: trust is per origin, so an
              // origin can outlive every service that once used it, but with
              // nothing ever trusted there is nothing this row could find.
              if (settings.trustedCertificates.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.x2l),
                SettingsGroupCard(
                  children: [
                    SettingsCard.grouped(
                      leading: const Icon(
                        Symbols.verified_user_rounded,
                        size: DesignTokens.sizeIcon,
                      ),
                      title: 'Trusted certificates',
                      subtitle: settings.trustedCertificates.length == 1
                          ? '1 self-signed certificate trusted'
                          : '${settings.trustedCertificates.length} self-signed '
                                'certificates trusted',
                      onTap: () => context.push('/settings/certificates'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _domainGroup(
    BuildContext context,
    ServiceDomain domain,
    List<ServiceKey> configured,
  ) {
    final services = configured
        .where((service) => service.domain == domain)
        .toList(growable: false);
    if (services.isEmpty) return const [];

    return [
      DomainSectionHeader(
        label: domain.label,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xs,
          AppSpacing.gutter,
          AppSpacing.xs,
          AppSpacing.m,
        ),
      ),
      SettingsGroupCard(
        children: [
          for (final service in services)
            ServiceConnectionRow(
              service: service,
              onTap: () => _open(context, service),
            ),
        ],
      ),
    ];
  }

  void _open(BuildContext context, ServiceKey service) {
    context.push('/settings/service/${service.routeParam}');
  }
}

/// The number of connected services, sized as a label rather than a figure:
/// it qualifies the heading, it is not a readout in its own right.
class _CountChip extends StatelessWidget {
  const _CountChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Text(
        '$count of ${ServiceKey.values.length}',
        style: AppTheme.chrome(context, color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}
