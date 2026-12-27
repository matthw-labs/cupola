import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/presentation/widgets/cert_trust_content.dart';
import 'package:cupola/features/settings/presentation/widgets/settings_master_detail.dart';

/// Every self-signed certificate trusted inside Cupola (ADR-6), independent
/// of any one service's settings screen.
///
/// Trust is scoped to an origin, not to a service. The per-service form
/// shows the pin for *its own* address and can forget it, but nothing there
/// finds a pin whose services have all since been removed, or shows the one
/// decision covering three services at once. This screen is that one place.
class TrustedCertificatesScreen extends ConsumerWidget {
  static const _title = 'Trusted certificates';

  const TrustedCertificatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    final origins = settings.trustedCertificates.keys.toList()..sort();

    return AmbientScaffold(
      // No accent: a settings pane has no artwork, so its room is lit by the
      // neutral lamp, the fallback of `AmbientBackground`.
      appBar: const GlassAppBar.inPage(pageTitle: _title),
      body: SettingsMasterDetail(
        child: origins.isEmpty
            ? const TitledBody(
                title: _title,
                child: AppEmptyState(
                  icon: Symbols.verified_user_rounded,
                  title: 'Nothing trusted yet',
                  message:
                      'A self-signed certificate you choose to trust, for a '
                      'service behind a home-made reverse proxy, say, shows up '
                      'here, and can be revoked from here even after every '
                      'service that used it is gone.',
                ),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  0,
                  AppSpacing.gutter,
                  FloatingNavBarMetrics.getScrollViewBottomPadding(context),
                ),
                children: [
                  const PageTitle.flush(_title),
                  // The doctrine was written down only on the empty state,
                  // which is the one screen where nobody needs it. A user
                  // arrives here with three pins and one question: why is this
                  // list of *addresses* rather than of services, and the
                  // answer is ADR-6.
                  _PinnedOriginsHeader(count: origins.length),
                  const SizedBox(height: AppSpacing.gutter),
                  for (final origin in origins) ...[
                    _TrustedOriginCard(
                      origin: origin,
                      fingerprint: settings.trustedCertificates[origin]!,
                      services: settings.servicesSharingOriginOf(origin),
                    ),
                    const SizedBox(height: AppSpacing.l),
                  ],
                ],
              ),
      ),
    );
  }
}

/// The count, and why the list counts origins rather than services.
class _PinnedOriginsHeader extends StatelessWidget {
  const _PinnedOriginsHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      header: true,
      label: count == 1 ? '1 pinned origin' : '$count pinned origins',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Text(
              count == 1 ? '1 pinned origin' : '$count pinned origins',
              style: AppTheme.panelHeader(theme.brightness),
            ),
          ),
          const SizedBox(height: AppSpacing.m),
          Text(
            'A self-signed certificate you trust belongs to a server address, '
            'not to one service: every service you reach at that address uses '
            'it, and you can remove it here even after those services are gone.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrustedOriginCard extends ConsumerWidget {
  const _TrustedOriginCard({
    required this.origin,
    required this.fingerprint,
    required this.services,
  });

  final String origin;
  final String fingerprint;

  /// Every configured service currently reaching [origin]. Empty is a real,
  /// expected state: it means every service that once used this pin has
  /// been removed, and this card is the only remaining way to find it.
  final List<ServiceKey> services;

  Future<void> _forget(BuildContext context, WidgetRef ref) async {
    final result = await showAppConfirmDialog(
      context: context,
      icon: Symbols.gpp_bad_rounded,
      title: 'Forget this certificate?',
      message: services.isEmpty
          ? 'No service currently uses this address. Forgetting it just '
                'clears the record.'
          : 'The next connection from '
                '${services.map((s) => s.title).join(', ')} will need to be '
                'trusted again.',
      // Reversible: the next connection re-offers the trust prompt, so no
      // "cannot be undone" sentence.
      confirmLabel: 'Forget certificate',
    );
    if (!result.confirmed || !context.mounted) return;

    final updated = ref
        .read(currentSettingsProvider)
        .copyWithTrustedCertificate(url: origin, fingerprint: '');
    await ref.read(settingsProvider.notifier).updateSettings(updated);
    if (!context.mounted) return;
    SnackBarHelper.info(context, 'Certificate forgotten');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AppCard.surfaceOutlined(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Symbols.verified_user_rounded,
                size: DesignTokens.sizeIcon,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.m),
              Expanded(
                child: Text(
                  displayOrigin(origin),
                  style: theme.textTheme.titleSmall,
                ),
              ),
              TextButton(
                onPressed: () => _forget(context, ref),
                child: Text(
                  'Forget',
                  semanticsLabel:
                      'Forget the certificate of ${displayOrigin(origin)}',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.m),
          Text(
            'SHA-256',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          SelectableText(
            _displayFingerprint(fingerprint),
            style: theme.textTheme.bodySmall?.mono,
          ),
          const SizedBox(height: AppSpacing.m),
          Text(
            services.isEmpty
                ? 'No configured service currently uses this address.'
                : 'Used by ${services.map((s) => s.title).join(', ')}.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// Uppercased, colon-grouped hex, matching
  /// [ServerCertificate.displayFingerprint]; storage keeps the raw lowercase
  /// hex, so it needs the same formatting to read the way the trust prompt
  /// that created it did.
  static String _displayFingerprint(String rawHex) {
    final upper = rawHex.toUpperCase();
    final pairs = <String>[
      for (var i = 0; i + 2 <= upper.length; i += 2) upper.substring(i, i + 2),
    ];
    return pairs.join(':');
  }
}
