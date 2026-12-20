import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/status/silence_age.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/npm/domain/models/npm_models.dart';
import 'package:cupola/features/npm/presentation/npm_access.dart';
import 'package:cupola/features/npm/presentation/npm_actions.dart';
import 'package:cupola/features/npm/presentation/npm_capability.dart';
import 'package:cupola/features/npm/presentation/npm_overview_provider.dart'
    show NpmProxyHostRow, npmProxyHostsSubtitle;
import 'package:cupola/features/npm/presentation/npm_provider.dart';
import 'package:cupola/features/npm/presentation/npm_upstream_coverage_line.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';

/// Which part of the old Nginx Proxy Manager dashboard a page lists.
///
/// Public since the tab model: Proxy hosts and Certificates are two entries on
/// NPM's own bar now, so the choice is made by the router rather than by
/// scrolling past one section to reach the other.
enum NpmSection { proxyHosts, certificates, accessLists, auditLog }

/// Nginx Proxy Manager: what the box is fronting, what is broken, and which
/// certificates are about to lapse.
///
/// **It used to be all of that on one page**, one section under the next at
/// `/dashboard/npm`. NPM's bar draws Proxy hosts and Certificates as separate
/// destinations, so the page split; each tab reads only the documents it draws.
///
/// Named constructors rather than a `section:` argument or a boolean, following
/// `lib/core/widgets/AGENTS.md`: a call site says which part it wants in the
/// constructor name.
///
/// **What went where, and why**. The split is a decision, not a cut:
///
///  * The **redirections, 404s and streams** ride the Proxy hosts tab rather
///    than getting one of their own. NPM's own menu files all four kinds under
///    Hosts, the bar has exactly one Hosts entry and this is it, and the list
///    is already fetched; under Certificates it would be nonsense, and dropped
///    it would delete a list the client answers for.
///  * The **permission band and the default-admin warning are shared chrome**,
///    drawn on every variant. The band is not decoration: it is the sentence
///    that explains why a control is attenuated, and *both* tabs carry gated
///    controls: the host menu's Enable/Disable on one, a certificate's Renew
///    on the other. Leaving the controls on two tabs and the explanation on one
///    is exactly the failure `npm_write_gate.dart` exists to prevent. The
///    warning is a fact about the box rather than about a section, it renders
///    at all only on an install that still ships `admin@example.com`, and on
///    that install it outranks everything else on either tab.
///  * The **readouts are not here**. `ServiceKpiPeek` sat on the single page
///    because the single page was the service; under the tab model the Overview
///    is the tab that carries the identity block and the readouts, and
///    repeating them on a section tab would be the same figures twice in one
///    scroll.
///  * A section tab **lists everything it names**: a count drawn short of its
///    total, with nothing saying so, is a figure the reader has no way to doubt.
class NpmScreen extends ConsumerWidget {
  /// The hosts half: NPM's Proxy hosts tab.
  const NpmScreen.proxyHosts({super.key, this.topPadding = 0})
    : section = NpmSection.proxyHosts;

  /// The certificates half: NPM's Certificates tab.
  const NpmScreen.certificates({super.key, this.topPadding = 0})
    : section = NpmSection.certificates;

  const NpmScreen.accessLists({super.key, this.topPadding = 0})
    : section = NpmSection.accessLists;

  const NpmScreen.auditLog({super.key, this.topPadding = 0})
    : section = NpmSection.auditLog;

  /// The tab shell draws the service band and the tab bar above this page, so
  /// it never draws a bar of its own.
  final NpmSection section;

  /// Room those two glass bands take above this page, since they float over it
  /// rather than pushing it down.
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    // Checked **before** any provider is read, not after: `npmClientProvider`
    // throws when NPM is not configured, and a `FutureProvider` that throws is
    // a failed provider: it schedules a retry with backoff for a condition no
    // waiting changes, and surfaces in tests as a pending timer.
    final isConfigured = settings.isServiceConfigured(
      ServiceKey.nginxProxyManager,
    );

    return AmbientScaffold(
      accent: ServiceKey.nginxProxyManager.accent,
      // The tab shell's band above consumes the top inset, so the tab bar sits
      // an inset lower than `topPadding` says.
      body: SafeArea(
        bottom: false,
        child: isConfigured
            // Keyed by section so two variants cannot share one list state:
            // they are separate branches of the service shell and each keeps
            // its own scroll offset.
            ? _NpmSection(
                key: ValueKey(section),
                section: section,
                topPadding: topPadding,
              )
            : NotConfiguredPlaceholder.forService(ServiceKey.nginxProxyManager),
      ),
    );
  }
}

final _invalidateAfterAction = <ProviderOrFamily>[
  npmProxyHostsProvider,
  npmCertificatesProvider,
];

/// Re-reads what the section on screen draws, and nothing else.
///
/// A pull on Certificates no longer re-fetches the host list: the two are
/// separate branches now, and refreshing a page the user cannot see is a round
/// trip they did not ask for. Three things are re-read by every section: the
/// account probe behind the permission band, the server info behind the
/// default-admin warning, and the KPI and summary the Dashboard card reads,
/// because all three qualify whatever is on screen.
void _invalidate(WidgetRef ref, NpmSection section) {
  switch (section) {
    case NpmSection.proxyHosts:
      ref.invalidate(npmProxyHostsProvider);
      ref.invalidate(npmOtherHostsProvider);
    case NpmSection.certificates:
      ref.invalidate(npmCertificatesProvider);
    case NpmSection.accessLists:
      ref.invalidate(npmAccessListsProvider);
    case NpmSection.auditLog:
      ref.invalidate(npmAuditLogProvider);
  }
  // The account probe does not ride anything, and a permission changed on the
  // server is exactly the kind of thing a person pulls to refresh for.
  ref.invalidate(npmAccountProvider);
  ref.invalidate(npmServerInfoProvider);
  // The probe too, not only the wrapper around it: `serviceSummaryProvider`
  // delegates to a probe that stays cached, so a Retry that dropped only the
  // wrapper redrew the band from the answer it already had and never asked
  // the server again.
  invalidateServiceReadout(ref, ServiceKey.nginxProxyManager);
}

/// The count, and nothing before the list answers. The probe's coverage is
/// not in the header: it is one sentence under the rows.
String? _proxyHostSubtitle(List<NpmProxyHost>? hosts) {
  if (hosts == null) return null;
  return npmProxyHostsSubtitle(hosts);
}

class _NpmSection extends ConsumerWidget {
  const _NpmSection({
    super.key,
    required this.section,
    required this.topPadding,
  });

  final NpmSection section;
  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaryAsync = ref.watch(
      serviceSummaryProvider(ServiceKey.nginxProxyManager),
    );
    // A failed probe, in its own words: "did not answer" only when nothing did,
    // the refusal and its remedy when the sign-in was refused.
    final failed = summaryAsync.whenOrNull(
      data: (summary) => summary.isOnline ? null : summary,
    );
    // How long the connection has not answered, said only when that is what
    // the probe found: a fault is an answer, and carries no span.
    final silentFor = ref.watchSilence(
      context,
      ServiceKey.nginxProxyManager,
      silent: failed?.didNotAnswer ?? false,
    );

    // What this section has already read, if anything. With nothing to keep
    // the failure is the page; over a read it is a band, and the read stays
    // under it as it was last said.
    final AsyncValue<Object?> read = switch (section) {
      NpmSection.proxyHosts => ref.watch(npmProxyHostsProvider),
      NpmSection.certificates => ref.watch(npmCertificatesProvider),
      NpmSection.accessLists => ref.watch(npmAccessListsProvider),
      NpmSection.auditLog => ref.watch(npmAuditLogProvider),
    };
    if (failed != null && !read.hasValue) {
      return ServiceOfflineState.fromSummary(
        summary: failed,
        since: silentFor,
        onRetry: () => _invalidate(ref, section),
      );
    }
    final banded = failed != null;

    return RefreshIndicator(
      onRefresh: () async {
        _invalidate(ref, section);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          left: ServiceTabWell.insetOf(context),
          right: ServiceTabWell.insetOf(context),
          bottom: FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          if (topPadding > 0) SizedBox(height: topPadding),
          if (failed != null)
            FaultBand.fromSummary(
              summary: failed,
              since: silentFor,
              onRetry: () => _invalidate(ref, section),
            ),
          const NpmDefaultAdminWarning(),
          NpmCapabilityBannerSlot(
            resources: switch (section) {
              NpmSection.proxyHosts => const {NpmResource.proxyHosts},
              NpmSection.certificates => const {NpmResource.certificates},
              // No writes on these two: the banner speaks only when the
              // account can change nothing at all.
              NpmSection.accessLists || NpmSection.auditLog => null,
            },
          ),
          const SizedBox(height: AppSpacing.m),
          ...switch (section) {
            NpmSection.proxyHosts => _hostChildren(ref, banded: banded),
            NpmSection.certificates => _certificateChildren(
              ref,
              banded: banded,
            ),
            NpmSection.accessLists => _accessListChildren(ref, banded: banded),
            NpmSection.auditLog => _auditChildren(ref, banded: banded),
          },
        ],
      ),
    );
  }

  List<Widget> _hostChildren(WidgetRef ref, {required bool banded}) {
    final hostsAsync = lastReadUnderBand(
      ref.watch(npmProxyHostsProvider),
      banded: banded,
    );
    final report = ref.watch(npmUpstreamReportProvider).asData?.value;
    return [
      SectionHeader(
        title: 'Proxy hosts',
        showChevron: false,
        subtitle: _proxyHostSubtitle(hostsAsync.asData?.value),
      ),
      const SizedBox(height: AppSpacing.x2s),
      _ProxyHostList(hostsAsync: hostsAsync),
      // The probe is partial by design: without this sentence a verdict column
      // that answered for eight rows and stayed blank for fifteen would read as
      // fifteen healthy hosts.
      NpmUpstreamCoverageLine(
        report: report,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.xs,
          AppSpacing.gutter,
          0,
        ),
      ),
      const SizedBox(height: AppSpacing.m),
      const SectionHeader(
        title: 'Redirections, 404s and streams',
        showChevron: false,
      ),
      const SizedBox(height: AppSpacing.x2s),
      _SimpleHostList(
        hostsAsync: lastReadUnderBand(
          ref.watch(npmOtherHostsProvider),
          banded: banded,
        ),
      ),
    ];
  }

  List<Widget> _certificateChildren(WidgetRef ref, {required bool banded}) => [
    const SectionHeader(title: 'Certificates', showChevron: false),
    const SizedBox(height: AppSpacing.x2s),
    _CertificateList(
      certsAsync: lastReadUnderBand(
        ref.watch(npmCertificatesProvider),
        banded: banded,
      ),
    ),
  ];

  List<Widget> _accessListChildren(WidgetRef ref, {required bool banded}) => [
    const SectionHeader(title: 'Access lists', showChevron: false),
    const SizedBox(height: AppSpacing.x2s),
    _AccessListList(
      listsAsync: lastReadUnderBand(
        ref.watch(npmAccessListsProvider),
        banded: banded,
      ),
    ),
  ];

  List<Widget> _auditChildren(WidgetRef ref, {required bool banded}) {
    final account = ref.watch(npmAccountProvider).asData?.value;
    return [
      const SectionHeader(title: 'Audit log', showChevron: false),
      const SizedBox(height: AppSpacing.x2s),
      if (account != null && !account.isAdmin)
        const _NpmCapabilityNote(
          message:
              'Nginx Proxy Manager exposes its audit log to administrators only.',
        )
      else
        _AuditLogList(
          entriesAsync: lastReadUnderBand(
            ref.watch(npmAuditLogProvider),
            banded: banded,
          ),
        ),
    ];
  }
}

class _NpmCapabilityNote extends StatelessWidget {
  const _NpmCapabilityNote({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.gutter),
    child: Text(
      message,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _AccessListList extends ConsumerWidget {
  const _AccessListList({required this.listsAsync});
  final AsyncValue<List<NpmAccessList>> listsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) => listsAsync.when(
    data: (lists) => lists.isEmpty
        ? const _NpmCapabilityNote(message: 'No access lists configured.')
        : Column(
            children: lists
                .map((list) {
                  final hosts = list.proxyHostCount;
                  final detail = [
                    if (hosts != null)
                      '$hosts ${hosts == 1 ? 'host' : 'hosts'}',
                    '${list.clients.length} IP ${list.clients.length == 1 ? 'rule' : 'rules'}',
                    if (list.passAuth) 'basic auth',
                  ].join(dotSeparator);
                  return _NpmReadOnlyTile(
                    icon: Symbols.shield_rounded,
                    title: list.name,
                    detail: detail,
                  );
                })
                .toList(growable: false),
          ),
    loading: () => const ListRowsShimmer(count: 3),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.nginxProxyManager,
        error,
        consequence: 'the access lists are not shown',
      ),
      error: error,
      service: ServiceKey.nginxProxyManager,
      onRetry: () => ref.invalidate(npmAccessListsProvider),
    ),
  );
}

/// An audit entry's object type in words: `proxy-host` reads `proxy host`.
@visibleForTesting
String npmAuditObjectType(String raw) => raw.replaceAll(RegExp('[-_]'), ' ');

String _capitalised(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

class _AuditLogList extends ConsumerWidget {
  const _AuditLogList({required this.entriesAsync});
  final AsyncValue<List<NpmAuditEntry>> entriesAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) => entriesAsync.when(
    data: (entries) => entries.isEmpty
        ? const _NpmCapabilityNote(message: 'No audit entries reported.')
        : Column(
            children: entries
                .map((entry) {
                  // NPM's own words are its API's: `deleted`, `proxy-host`.
                  // Said as a sentence here: `Deleted · jellyfin.lan` over
                  // `Proxy host · 7 min ago`.
                  final type = npmAuditObjectType(entry.objectType);
                  final target = entry.summary.isEmpty
                      ? '$type${entry.objectId == null ? '' : ' #${entry.objectId}'}'
                      : entry.summary;
                  final time = entry.createdOn == null
                      ? null
                      : formatRelativeDateTime(entry.createdOn!);
                  return _NpmReadOnlyTile(
                    icon: Symbols.history_rounded,
                    title: '${_capitalised(entry.action)}\u00A0· $target',
                    detail: [_capitalised(type), ?time].join(dotSeparator),
                  );
                })
                .toList(growable: false),
          ),
    loading: () => const ListRowsShimmer(count: 4),
    error: (error, _) => InlineErrorRetry(
      message: sectionFailureMessage(
        ServiceKey.nginxProxyManager,
        error,
        consequence: 'the audit log is not shown',
      ),
      error: error,
      service: ServiceKey.nginxProxyManager,
      onRetry: () => ref.invalidate(npmAuditLogProvider),
    ),
  );
}

class _NpmReadOnlyTile extends StatelessWidget {
  const _NpmReadOnlyTile({
    required this.icon,
    required this.title,
    required this.detail,
  });
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: '$title, $detail',
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.xs,
        ),
        child: ListTile(
          shape: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          leading: Icon(
            icon,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            size: DesignTokens.sizeIcon,
          ),
          title: Text(title),
          subtitle: Text(detail),
        ),
      ),
    ),
  );
}

/// Warns when the install is old enough to still ship NPM's hard-coded default
/// administrator.
///
/// Not scaremongering: `admin@example.com` / `changeme` existed as a real
/// working login up to 2.12, and on this service that account can rewrite every
/// route on the box. If the user has one of those versions, saying so is worth
/// more than anything else on this screen.
///
/// **Public because it is shared chrome, not a section.** It is a fact about
/// the box rather than about a list, so every NPM surface draws it: this page
/// in all three of its shapes and `NpmOverviewScreen`, and a second copy of
/// the card written next door is a second copy that drifts.
/// `NpmCapabilityBannerSlot` travels with it for the same reason.
class NpmDefaultAdminWarning extends ConsumerWidget {
  const NpmDefaultAdminWarning({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(npmServerInfoProvider).asData?.value;
    if (info == null || !info.hasDefaultAdminRisk) {
      return const SizedBox.shrink();
    }
    final colorScheme = Theme.of(context).colorScheme;
    // Through `statusToneColor`, not the raw palette constant it used to paint:
    // `AppColors.warning` is yellow-400, which on the light theme's near-white
    // card measures well under 3:1 and drew this card's icon and border as a
    // pale smear. The tone walk is what keeps amber legible in both themes.
    final tone = statusToneColor(
      colorScheme,
      StatusTone.warning,
      surface: colorScheme.surface,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.m,
        AppSpacing.gutter,
        0,
      ),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.l),
        decoration: ShapeDecoration(
          color: tone.withValues(alpha: 0.12),
          shape: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
            side: BorderSide(color: tone.withValues(alpha: 0.45)),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Symbols.gpp_maybe_rounded,
              color: tone,
              size: DesignTokens.sizeIcon,
            ),
            const SizedBox(width: AppSpacing.row),
            Expanded(
              child: Text(
                'Version ${info.version} still ships the default '
                'admin@example.com / changeme login. If it has not been '
                'changed, anyone who can reach this box has full control of '
                'every route on it.',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProxyHostList extends ConsumerWidget {
  const _ProxyHostList({required this.hostsAsync});

  final AsyncValue<List<NpmProxyHost>> hostsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return hostsAsync.when(
      data: (hosts) {
        if (hosts.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.gutter,
              vertical: AppSpacing.l,
            ),
            child: Text('No proxy hosts configured.'),
          );
        }
        // Broken first, then disabled, then the rest. A control-room screen
        // should not make you scroll to find the thing that is down.
        final ordered = [...hosts]
          ..sort((a, b) {
            int rank(NpmProxyHost h) =>
                h.hasConfigError ? 0 : (h.enabled ? 2 : 1);
            final byRank = rank(a).compareTo(rank(b));
            return byRank != 0
                ? byRank
                : a.primaryDomain.compareTo(b.primaryDomain);
          });
        return Column(
          children: ordered
              .map((host) => _ProxyHostTile(host: host))
              .toList(growable: false),
        );
      },
      loading: () => const ListRowsShimmer(count: 3),
      error: (error, _) => InlineErrorRetry(
        message: sectionFailureMessage(
          ServiceKey.nginxProxyManager,
          error,
          consequence: 'the proxy hosts are not shown',
        ),
        error: error,
        service: ServiceKey.nginxProxyManager,
        onRetry: () => ref.invalidate(npmProxyHostsProvider),
      ),
    );
  }
}

class _ProxyHostTile extends ConsumerWidget {
  const _ProxyHostTile({required this.host});

  final NpmProxyHost host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    // NPM answered and told us this host's config is refused: a fault, not
    // silence. Red on this screen belongs to an NPM that did not answer.
    final upstream =
        ref.watch(npmUpstreamReportProvider).asData?.value.forHost(host.id) ??
        NpmUpstream.unchecked;
    // The same row the Overview draws, so the tone, the glyph and the words
    // (the state, what the probe saw and from where, then TLS and access list)
    // cannot disagree between the two places a host is listed.
    final row = NpmProxyHostRow(host: host, upstream: upstream);
    final tone = statusToneColor(colorScheme, row.tone);
    final glyph = row.icon;
    final detail = row.detail;

    final hasFault = host.errorText.isNotEmpty;
    final detailText = host.errorText.isNotEmpty ? host.errorText : detail;

    return Semantics(
      container: true,
      label: [host.primaryDomain, detailText].join(', '),
      // The actions menu is the only control on the row and has to stay on the
      // screen reader's path, so the subtree is explicit rather than excluded.
      explicitChildNodes: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.xs,
        ),
        child: Material(
          color: colorScheme.surface,
          shape: RoundedSuperellipseBorder(
            borderRadius: AppRadius.borderRadiusControl,
          ),
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.l),
            decoration: ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                borderRadius: AppRadius.borderRadiusControl,
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: ShapeDecoration(
                    color: tone.withValues(alpha: 0.12),
                    shape: RoundedSuperellipseBorder(
                      borderRadius: AppRadius.borderRadiusChip,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: ExcludeSemantics(
                    child: Icon(
                      glyph,
                      size: DesignTokens.sizeIcon,
                      color: tone,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.row),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          host.primaryDomain,
                          style: Theme.of(
                            context,
                          ).textTheme.bodyMedium!.weight(FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          detailText,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: hasFault
                                    ? statusToneColor(
                                        colorScheme,
                                        StatusTone.warning,
                                        surface: colorScheme.surface,
                                      )
                                    : colorScheme.onSurfaceVariant,
                              ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                _ProxyHostMenu(host: host),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProxyHostMenu extends ConsumerWidget {
  const _ProxyHostMenu({required this.host});

  final NpmProxyHost host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connectionId = capabilityConnectionId(
      ref,
      ServiceKey.nginxProxyManager,
    );
    bool allowed() => capabilityWriteAllowed(
      context,
      ref,
      service: ServiceKey.nginxProxyManager,
      connectionId: connectionId,
      resource: NpmResource.proxyHosts.key,
      blockedMessage: npmBlockedMessage(NpmResource.proxyHosts),
    );
    // Dimmed, never removed. Taking the item out would take the *fact* out with
    // it: the user would be left wondering where Disable went rather than
    // learning that this account cannot use it. And never `enabled: false`: a
    // disabled item drops off the screen reader's path, taking the explanation
    // with it.
    Widget label(String text) => CapabilityGatedMenuLabel(
      service: ServiceKey.nginxProxyManager,
      connectionId: connectionId,
      resource: NpmResource.proxyHosts.key,
      text: text,
      hint: npmCapabilityHint,
    );

    return PopupMenuButton<String>(
      icon: const Icon(Symbols.more_vert_rounded, size: DesignTokens.sizeIcon),
      tooltip: 'Actions for ${host.primaryDomain}',
      onSelected: (value) {
        switch (value) {
          case 'enable':
            // Switching a host back **on** is the recoverable direction: it can
            // only restore service, and nginx refusing the config is reported
            // rather than hidden. No typed confirmation for that.
            if (!allowed()) return;
            runNpmAction(
              context,
              ref,
              resource: NpmResource.proxyHosts,
              action: (c) => c.setProxyHostEnabled(host.id, true),
              successMessage: '${host.primaryDomain} enabled',
              failureMessage: 'Could not enable ${host.primaryDomain}',
              invalidate: _invalidateAfterAction,
            );
          case 'disable':
            if (!allowed()) return;
            _confirmDisable(context, ref, host);
          case 'advanced':
            // Opening the editor is a read; the save inside it is what the role
            // gate and the typed confirm guard. A view-only account can and
            // should be able to look at the block.
            context.push(ServiceRoutes.npmAdvanced(host.id));
        }
      },
      itemBuilder: (context) => [
        if (host.enabled)
          PopupMenuItem(value: 'disable', child: label('Disable…'))
        else
          PopupMenuItem(value: 'enable', child: label('Enable')),
        PopupMenuItem(
          value: 'advanced',
          child: Text(
            host.advancedConfigLines > 0
                ? 'Advanced\u00A0· ${host.advancedConfigLines} lines'
                : 'Advanced Nginx config…',
          ),
        ),
      ],
    );
  }
}

Future<void> _confirmDisable(
  BuildContext context,
  WidgetRef ref,
  NpmProxyHost host,
) async {
  final confirmed = await confirmByTyping(
    context,
    title: 'Stop serving ${host.primaryDomain}?',
    message:
        'Disabling this proxy host stops Nginx Proxy Manager serving that '
        'hostname. Anyone using it, not just this device, gets a connection '
        'error immediately, and nothing on the server warns them.',
    phrase: host.primaryDomain,
    confirmLabel: 'Stop serving',
  );
  if (!confirmed || !context.mounted) return;

  await runNpmAction(
    context,
    ref,
    resource: NpmResource.proxyHosts,
    action: (c) => c.setProxyHostEnabled(host.id, false),
    successMessage: '${host.primaryDomain} is no longer served',
    failureMessage: 'Could not disable ${host.primaryDomain}',
    invalidate: _invalidateAfterAction,
  );
}

class _CertificateList extends ConsumerWidget {
  const _CertificateList({required this.certsAsync});

  final AsyncValue<List<NpmCertificate>> certsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return certsAsync.when(
      data: (certs) {
        if (certs.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.gutter,
              vertical: AppSpacing.l,
            ),
            child: Text('No certificates.'),
          );
        }
        final now = DateTime.now();
        final ordered = [...certs]
          ..sort((a, b) {
            final aDays = a.daysUntilExpiry(now) ?? 1 << 30;
            final bDays = b.daysUntilExpiry(now) ?? 1 << 30;
            return aDays.compareTo(bDays);
          });
        return Column(
          children: ordered
              .map((cert) => _CertificateTile(cert: cert, now: now))
              .toList(growable: false),
        );
      },
      loading: () => const ListRowsShimmer(count: 3),
      error: (error, _) => InlineErrorRetry(
        message: sectionFailureMessage(
          ServiceKey.nginxProxyManager,
          error,
          consequence: 'the certificates are not shown',
        ),
        error: error,
        service: ServiceKey.nginxProxyManager,
        onRetry: () => ref.invalidate(npmCertificatesProvider),
      ),
    );
  }
}

class _CertificateTile extends ConsumerWidget {
  const _CertificateTile({required this.cert, required this.now});

  final NpmCertificate cert;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final days = cert.daysUntilExpiry(now);
    final expiring = cert.isExpiringSoon(now);
    // `hasExpired`, not `days < 0`: the day count truncates toward zero, so for
    // the twenty-four hours after a certificate lapses it answers 0 and this
    // tile would print "Expires in 0 days" about something already refused.
    final expired = cert.hasExpired(now);
    // An expired certificate and one about to expire are the same kind of
    // fact: the canvas names "expiring" in the amber set, and neither is a
    // connection that did not answer.
    final tone = statusToneColor(
      colorScheme,
      expired || expiring ? StatusTone.warning : StatusTone.success,
    );
    // Let's Encrypt renews from 30 days out, so a short-dated certificate
    // inside that window is one whose renewal has not run. That is the only
    // failed-renewal reason this app can honestly give: NPM keeps no error on
    // the certificate record, and the renew call's own output is never
    // rendered because certbot failures carry the DNS-provider credentials
    // used for the challenge. The amber line says what was found; the dim
    // line under it says why it counts as stalled, so neither is cut on a
    // phone.
    final stalled = cert.renewalNotCompleting(now);
    final detail = [
      if (days == null)
        cert.provider
      else if (expired)
        (-days <= 0 ? 'Expired today' : 'Expired ${-days} days ago')
      else
        'Expires in $days days',
      if (stalled) 'not renewed',
    ].join(dotSeparator);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Material(
        color: colorScheme.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.l),
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusControl,
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Symbols.lock_rounded,
                size: DesignTokens.sizeIcon,
                color: tone,
              ),
              const SizedBox(width: AppSpacing.row),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cert.displayName,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium!.weight(FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      detail,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: expiring || expired
                            ? tone
                            : colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (stalled)
                      Text(
                        "Let's Encrypt renews 30 days ahead.",
                        style: AppType.meta.copyWith(
                          color: CupolaThemeColors.of(context).dimText,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              // Renewal is offered only for Let's Encrypt certificates, and
              // only as a deliberate tap. The call reaches Let's Encrypt, so
              // binding it to anything automatic (a retry, a pull-to-refresh)
              // would burn the account's ACME rate limits and get the user's
              // domain refused for hours in a way they cannot fix from here.
              //
              // Dimmed rather than hidden on a view-only account (decision 34):
              // the control keeps its target and its name, gains the hint, and
              // answers on tap.
              if (cert.isLetsEncrypt)
                CapabilityGatedAction.builder(
                  service: ServiceKey.nginxProxyManager,
                  connectionId: capabilityConnectionId(
                    ref,
                    ServiceKey.nginxProxyManager,
                  ),
                  resource: NpmResource.certificates.key,
                  hint: npmCapabilityHint,
                  blockedMessage: npmBlockedMessage(NpmResource.certificates),
                  onTap: () => runNpmAction(
                    context,
                    ref,
                    resource: NpmResource.certificates,
                    action: (c) => c.renewCertificate(cert.id),
                    successMessage: 'Renewal requested',
                    failureMessage: 'Could not request renewal',
                    invalidate: _invalidateAfterAction,
                  ),
                  builder: (context, onPressed, annotate) => TextButton(
                    onPressed: onPressed,
                    child: annotate(const Text('Renew')),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SimpleHostList extends ConsumerWidget {
  const _SimpleHostList({required this.hostsAsync});

  final AsyncValue<List<NpmSimpleHost>> hostsAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return hostsAsync.when(
      data: (hosts) {
        if (hosts.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.gutter,
              vertical: AppSpacing.l,
            ),
            child: Text('Nothing else configured.'),
          );
        }
        return Column(
          children: hosts
              .map((host) => _SimpleHostTile(host: host))
              .toList(growable: false),
        );
      },
      loading: () => const ListRowsShimmer(count: 3),
      error: (error, _) => InlineErrorRetry(
        message: sectionFailureMessage(
          ServiceKey.nginxProxyManager,
          error,
          consequence: 'the other hosts are not shown',
        ),
        error: error,
        service: ServiceKey.nginxProxyManager,
        onRetry: () => ref.invalidate(npmOtherHostsProvider),
      ),
    );
  }
}

class _SimpleHostTile extends StatelessWidget {
  const _SimpleHostTile({required this.host});

  final NpmSimpleHost host;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Material(
        color: colorScheme.surface,
        shape: RoundedSuperellipseBorder(
          borderRadius: AppRadius.borderRadiusControl,
        ),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.l),
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: AppRadius.borderRadiusControl,
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
          ),
          child: Row(
            children: [
              Icon(
                host.hasConfigError
                    ? Symbols.error_rounded
                    : Symbols.subdirectory_arrow_right_rounded,
                size: DesignTokens.sizeIcon,
                color: host.hasConfigError
                    ? statusToneColor(colorScheme, StatusTone.warning)
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.row),
              Expanded(
                child: Text(
                  host.label,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium!.weight(FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Flexible(
                child: Text(
                  host.detail,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
