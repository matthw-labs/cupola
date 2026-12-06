// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/widgets/cross_service_action.dart'
    show capabilityWriteAllowed;
import 'package:cupola/features/activity/domain/fault_words.dart';
import 'package:cupola/features/activity/presentation/widgets/fault_card.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_parts.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/services/presentation/dashboard_sections.dart'
    show DecisionControl, runDecision;
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';

/// The Dismiss way out of a TrueNAS alert shown where it lives ([onDismiss]).
///
/// Gated as the dashboard gates its own Dismiss: the same capability area and
/// the same refusal, raised on the tap, since a secondary way out cannot be
/// dimmed the way a gated button is. The call goes through [runTrueNasAction],
/// so a refused write reads as a refusal and not as a failure.
FaultCardAction trueNasDismissAction(
  BuildContext context,
  WidgetRef ref, {
  required String connectionId,
  required Future<void> Function() onDismiss,
}) => (
  label: 'Dismiss',
  onPressed: () {
    if (!capabilityWriteAllowed(
      context,
      ref,
      service: ServiceKey.truenas,
      connectionId: connectionId,
      resource: TrueNasCapabilityArea.alerts.key,
      blockedMessage: trueNasBlockedMessage('dismiss alerts'),
    )) {
      return;
    }
    runTrueNasAction(
      context,
      ref,
      action: onDismiss,
      successMessage: 'Alert dismissed',
      failureMessage: 'Could not dismiss alert',
    );
  },
  semanticLabel: null,
);

/// A fault's card in Needs you for every kind but a stuck download
/// (`StuckDownloadCard`): its words ([faultWordsOf]) and the kind's own
/// control as the amber fill, gated as the Home's row gates it. A health
/// check failing on several \*arrs opens the first with the fill and each
/// other one with a quieter way out.
///
/// A TrueNAS alert with no route (the Overview's) has no fill: it is shown
/// where it lives, so its way out is [onDismiss], when there is one.
class DecisionFaultCard extends ConsumerWidget {
  const DecisionFaultCard({
    super.key,
    required this.decision,
    this.divided = false,
    this.whole = false,
    this.onDismiss,
  }) : _row = false;

  /// A line of a wide list ([FaultCard.row]).
  const DecisionFaultCard.row({
    super.key,
    required this.decision,
    this.divided = false,
    this.onDismiss,
  }) : whole = false,
       _row = true;

  final DashboardDecision decision;
  final bool divided;

  /// The Needs you page's card: a slab of its own.
  final bool whole;

  /// Dismisses a TrueNAS alert shown where it lives; null draws no Dismiss.
  final Future<void> Function()? onDismiss;

  final bool _row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words = faultWordsOf(decision);
    // A poster is art; a service's glyph on a plate is not, on a card whose
    // first line names the service. A row keeps its plate, which holds its
    // column in a wide list.
    final poster = decision.posterUrl;
    final art = _row || poster.isNotEmpty
        ? HomeRowArt.large(posterUrl: poster, icon: decision.service.icon)
        : null;
    // The alert's own connection, the one its Dismiss gates on. Only a card
    // that has Dismiss reads it, and watches its grant while drawn, so the tap
    // reads an answered grant rather than a probe still loading (writable). A
    // card without Dismiss touches nothing of TrueNAS.
    if (onDismiss != null) {
      ref.watch(capabilityGrantForProvider(decision.instanceId));
    }
    final shownWhereItLives =
        decision.kind == DecisionKind.storageAlert && decision.route == null;
    final primary = shownWhereItLives
        ? null
        : DecisionControl.fill(
            decision: decision,
            label: faultActionLabel(decision),
          );
    return FaultCard.inForm(
      _row
          ? FaultCardForm.row
          : whole
          ? FaultCardForm.whole
          : FaultCardForm.card,
      headline: words.headline,
      explanation: words.explanation,
      source: words.source,
      why: words.why,
      art: art,
      primary: primary,
      secondary: [
        for (final member in decision.members.skip(1))
          (
            label: openHealthCheckLabel(member),
            onPressed: () => runDecision(context, ref, member),
            semanticLabel: null,
          ),
        if (onDismiss case final dismiss?)
          trueNasDismissAction(
            context,
            ref,
            connectionId: decision.instanceId,
            onDismiss: dismiss,
          ),
      ],
      divided: divided,
    );
  }
}
