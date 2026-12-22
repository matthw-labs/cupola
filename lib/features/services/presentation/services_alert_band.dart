/// The conditional outage notice: region 2 of the Dashboard.
///
/// Renders **nothing** while every configured service is answering, which is
/// the whole design: its presence is the signal, so a healthy stack has no
/// alert chrome to learn to ignore. A persistent "16 of 16 online" instrument
/// would be green on almost every open, and a badge that is always green is a
/// badge nobody reads on the day it turns red. The header above it already says
/// the count in words, in neutral, which is where a number belongs.
///
/// It replaces an 8pt dot in the app bar whose only affordance was a `Tooltip`,
/// useless on the phone this app is mostly used on, and which counted against
/// every `ServiceKey.values` entry rather than the configured ones, so a healthy
/// five-service stack reported "5 online, 8 offline".
///
/// ## Why it is a line and not a card
///
/// It used to be a full-width card filled with `error` at 10%, bordered in
/// `error` at 28%, with an error-red glyph, an error-red sentence and an
/// error-red Retry. That is the chrome of something that has just gone wrong,
/// and for a self-hosted stack it mostly has not. A box on a home server is
/// down for an afternoon while you rebuild it, or permanently because you
/// stopped running it and have not removed it from Settings yet; either way the
/// screen shouted the same alarm on every single open.
///
/// So the notice keeps its *presence* as the signal and gives up its volume:
/// no fill, no border, a sentence in `onSurfaceVariant`, and the error tone
/// spent on exactly one 16pt glyph. That glyph is the whole of the alarm now,
/// which is enough: the sentence names the service, and the cards below it
/// have already drained to unlit.
///
/// ## Which services it names
///
/// [unreachableServicesProvider], which is [StackHealth]'s own fold: a service
/// is an offender only when **every** connection of it is dark. It used to pick
/// them off the lensed summary, so with two Radarr and the lens on the dark one
/// the header above said `1 of 1 answering · 1 degraded` and this line said
/// `Radarr did not answer.` about the same service, in the same scroll. One
/// fold, two projections: the header counts it, this names it.
///
/// ## Why it can be dismissed, and why the dismissal is not persisted
///
/// A notice you cannot silence about a service you knowingly left down is just
/// a permanent banner. So it takes an acknowledgement, but scoped to the
/// outage, not to the notice: dismissing names the services currently dark, and
/// anything that goes down *afterwards* raises the band again with only the new
/// names in it.
///
/// The acknowledgement is session-scoped on purpose. Persisting it would mean a
/// service that is still unreachable tomorrow never says so again, which is the
/// failure mode the band exists to prevent. And it self-clears on recovery: a
/// service that comes back drops out of the dismissed set, so the *next* time
/// it fails it is news again.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/service_theme.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';
import 'package:cupola/features/services/presentation/dashboard_retry.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/shell/domain/stack_health.dart';

/// Outages the user has acknowledged this session. See the library docs for why
/// this is deliberately not persisted.
final dismissedOutagesProvider =
    NotifierProvider<DismissedOutagesNotifier, Set<ServiceKey>>(
      DismissedOutagesNotifier.new,
    );

class DismissedOutagesNotifier extends Notifier<Set<ServiceKey>> {
  @override
  Set<ServiceKey> build() => const {};

  void dismiss(Iterable<ServiceKey> services) {
    state = {...state, ...services};
  }

  /// Drops acknowledgements for services that are no longer down.
  ///
  /// This is what makes a dismissal cover *an outage* rather than *a service*:
  /// once Readarr answers again its acknowledgement is spent, and the next time
  /// it stops answering the band has something new to say.
  void retainOnly(Set<ServiceKey> stillOffline) {
    final next = state.intersection(stillOffline);
    if (next.length == state.length) return;
    state = next;
  }
}

class ServicesAlertBand extends ConsumerWidget {
  const ServicesAlertBand({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = ref.watch(unreachableServicesProvider);
    final dismissed = ref.watch(dismissedOutagesProvider);

    // In a listener rather than in `build`: pruning is a write, and a provider
    // written to while it is being read is a loop waiting to happen.
    ref.listen<List<ServiceKey>>(unreachableServicesProvider, (_, next) {
      ref.read(dismissedOutagesProvider.notifier).retainOnly(next.toSet());
    });

    final unacknowledged = offline
        .where((service) => !dismissed.contains(service))
        .toList(growable: false);
    if (unacknowledged.isEmpty) return const SizedBox.shrink();

    return _AlertBandBody(
      services: unacknowledged,
      scope: ref.watch(stackSilenceProvider).scopeOf(unacknowledged),
      // Only the offenders, and everything on the page that reads them: the
      // probe alone came back answering while every region kept the failure
      // its sources were still holding.
      onRetry: () => retryDashboardServices(ref, unacknowledged),
      onDismiss: () =>
          ref.read(dismissedOutagesProvider.notifier).dismiss(unacknowledged),
      onOpenSettings: () => context.go('/settings/connections'),
    );
  }
}

class _AlertBandBody extends StatelessWidget {
  const _AlertBandBody({
    required this.services,
    required this.scope,
    required this.onRetry,
    required this.onDismiss,
    required this.onOpenSettings,
  });

  final List<ServiceKey> services;

  /// Where they were asked, which the sentence says.
  final SilenceScope scope;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final titles = services.map((s) => s.title).toList(growable: false);
    final message = servicesAlertBandMessage(titles, scope: scope);
    // The second sentence is the consequence, and it is what a wide surface has
    // room for: a dark SABnzbd does not merely fail to answer, it takes its
    // share of every figure on this page with it. The phone prints the first
    // sentence only: there is one line of room, and the name of the service is
    // the half that cannot be dropped.
    final wide = MediaQuery.sizeOf(context).width >= 600;

    // The one place the error tone is still spent. Through `onTint` with no
    // tint (the composite is the scaffold surface itself), because the raw
    // error red measures around 3:1 on the light background and this is a 16pt
    // glyph, which owes 3:1 as a graphical object and has no text beside it in
    // the same colour to lean on.
    final alarm = ServiceTheme.onTint(
      colorScheme.error,
      surface: colorScheme.surface,
      tintAlpha: 0,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.xs,
        AppSpacing.m,
        AppSpacing.xs,
      ),
      child: Semantics(
        key: const ValueKey('services-alert-band'),
        container: true,
        // The retry and the dismiss stay reachable as their own controls; this
        // node only owns the sentence.
        explicitChildNodes: true,
        // Announced when it appears, which is the moment it matters. It is not
        // routed through `announce()` as well: that would read it twice.
        liveRegion: true,
        // The same string the band paints: see `servicesAlertBandMessage`.
        label: message,
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Symbols.cloud_off_rounded,
                size: DesignTokens.sizeIconXs,
                color: alarm,
              ),
            ),
            const SizedBox(width: AppSpacing.m),
            Expanded(
              child: ExcludeSemantics(
                child: Text(
                  wide ? '$message $servicesAlertBandDetail' : message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                // Brand primary, never the error tone. A "try again" is an
                // ordinary action; painting it red makes the recovery look as
                // alarming as the fault.
                foregroundColor: colorScheme.primary,
                // 44pt on iOS / 48dp on Android is the floor, and this button
                // shares its row with body text that would otherwise size it.
                minimumSize: const Size(56, 44),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
              ),
              child: Text(
                servicesRetryLabel(services.length),
                style: theme.textTheme.labelLarge
                    ?.weight(FontWeight.w600)
                    .copyWith(color: colorScheme.primary),
              ),
            ),
            // The second half of "the action is the fix". Retry re-probes; when
            // the address itself is what changed, no number of retries will help
            // and the only thing that will is one tap away. It is a text action
            // rather than a glyph because there is no icon for "the address is
            // wrong", and it is the primary ink for the same reason Retry is:
            // painting the recovery in the fault's own tone makes the cure look
            // as alarming as the disease.
            TextButton(
              onPressed: onOpenSettings,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.primary,
                minimumSize: const Size(56, 44),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
              ),
              child: Text(
                'Settings',
                style: theme.textTheme.labelLarge
                    ?.weight(FontWeight.w600)
                    .copyWith(color: colorScheme.primary),
              ),
            ),
            IconButton(
              onPressed: onDismiss,
              icon: const Icon(
                Symbols.close_rounded,
                size: DesignTokens.sizeIcon,
              ),
              color: colorScheme.onSurfaceVariant,
              tooltip: servicesDismissAlertLabel(titles, scope: scope),
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                shape: RoundedSuperellipseBorder(
                  borderRadius: AppRadius.borderRadiusChip,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
