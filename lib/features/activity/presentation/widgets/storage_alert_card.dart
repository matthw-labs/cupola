// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/cross_service_action.dart';
import 'package:cupola/core/widgets/failure_remedy.dart';
import 'package:cupola/features/activity/data/storage_alert_pool.dart';
import 'package:cupola/features/activity/domain/fault_words.dart';
import 'package:cupola/features/activity/domain/storage_fault.dart';
import 'package:cupola/features/activity/presentation/widgets/decision_fault_card.dart';
import 'package:cupola/features/activity/presentation/widgets/fault_card.dart';
import 'package:cupola/features/home/presentation/widgets/home_module_parts.dart';
import 'package:cupola/features/services/domain/dashboard_decision.dart';
import 'package:cupola/features/services/presentation/dashboard_sections.dart'
    show bringUnderLens;
import 'package:cupola/features/settings/domain/connection_presentation.dart'
    show writeFailureReason;
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/storage_api.dart';
import 'package:cupola/features/truenas/domain/models/pool.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// A TrueNAS alert about a disk, on its card in Needs you: what the errors
/// mean for the disk's pool, and the scrub that repairs it.
///
/// The pool is read on the TrueNAS that raised the alert. Scrub tank asks
/// first, then the card says how far the scrub has got, read again every
/// minute while it runs. Open alert is beside it when the alert has a route
/// (an alert shown where it lives, with no route, has none). An alert that
/// names no disk, or a disk no pool holds, is the plain card with Open alert.
class StorageAlertCard extends ConsumerStatefulWidget {
  const StorageAlertCard({
    super.key,
    required this.decision,
    this.divided = false,
    this.whole = false,
    this.onDismiss,
  }) : _row = false;

  /// A line of a wide list ([FaultCard.row]).
  const StorageAlertCard.row({
    super.key,
    required this.decision,
    this.divided = false,
    this.onDismiss,
  }) : whole = false,
       _row = true;

  final DashboardDecision decision;
  final bool divided;

  /// The Needs you page's card: a slab of its own, the pool's evidence.
  final bool whole;

  /// Dismisses an alert shown where it lives (the Overview's); null draws no
  /// Dismiss. Passed on to the plain card as well.
  final Future<void> Function()? onDismiss;

  final bool _row;

  @override
  ConsumerState<StorageAlertCard> createState() => _StorageAlertCardState();
}

class _StorageAlertCardState extends ConsumerState<StorageAlertCard> {
  bool _starting = false;

  @override
  Widget build(BuildContext context) {
    final decision = widget.decision;
    final disk = decision.subject;
    final plain = widget._row
        ? DecisionFaultCard.row(
            decision: decision,
            divided: widget.divided,
            onDismiss: widget.onDismiss,
          )
        : DecisionFaultCard(
            decision: decision,
            divided: widget.divided,
            whole: widget.whole,
            onDismiss: widget.onDismiss,
          );
    if (disk == null) return plain;
    final key = (instanceId: decision.instanceId, disk: disk);
    final pool = ref.watch(storageAlertPoolProvider(key)).value;
    // Read again every minute while a scan runs, and only then.
    if (pool?.isScanning ?? false) {
      ref.watchWhileLive(context, storageScanPollProvider(key));
    }
    if (pool == null) return plain;

    final words = faultWordsOf(decision);
    final source = '${words.source}\u00A0· pool ${pool.name}';
    final running = pool.isScanning
        ? (
            text: scanningLine(pool),
            progress: pool.scanPercentage == null
                ? null
                : pool.scanPercentage! / 100,
          )
        : null;
    final openAlert = (
      label: 'Open alert',
      onPressed: _openAlert,
      semanticLabel: 'Open the alert in TrueNAS',
    );
    final connectionId = decision.instanceId.isNotEmpty
        ? decision.instanceId
        : capabilityConnectionId(ref, ServiceKey.truenas);
    final scrub = CapabilityGatedAction.builder(
      service: ServiceKey.truenas,
      connectionId: connectionId,
      resource: TrueNasCapabilityArea.scrubRun.key,
      hint: trueNasCapabilityHint,
      blockedMessage: trueNasBlockedMessage('start a scrub'),
      onTap: () => _scrub(pool),
      builder: (context, onPressed, annotate) => SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _starting ? null : onPressed,
          style: remedyFillStyle(context),
          icon: const Icon(
            Icons.cleaning_services_rounded,
            size: DesignTokens.sizeIcon,
          ),
          label: annotate(
            Text(scrubLabel(pool), semanticsLabel: scrubSpoken(pool)),
          ),
        ),
      ),
    );

    return FaultCard.inForm(
      widget._row
          ? FaultCardForm.row
          : widget.whole
          ? FaultCardForm.whole
          : FaultCardForm.card,
      headline: words.headline,
      explanation: diskErrorsExplanation(disk, pool),
      source: source,
      why: words.why,
      // A row keeps the service's plate, which holds its column in a list.
      art: widget._row
          ? HomeRowArt.large(posterUrl: '', icon: decision.service.icon)
          : null,
      facts: poolEvidence(disk, pool),
      primary: scrub,
      running: running,
      // An alert with no route is shown where it lives: nothing to open.
      secondary: [
        if (decision.route != null) openAlert,
        if (widget.onDismiss case final dismiss?)
          trueNasDismissAction(
            context,
            ref,
            connectionId: decision.instanceId,
            onDismiss: dismiss,
          ),
      ],
      divided: widget.divided,
    );
  }

  Future<void> _scrub(TrueNasPool pool) async {
    final ask = scrubConfirmation(pool);
    final answer = await showAppConfirmDialog(
      context: context,
      title: ask.title,
      message: ask.message,
      confirmLabel: ask.confirm,
      icon: Icons.cleaning_services_rounded,
    );
    if (!answer.confirmed || !mounted) return;
    setState(() => _starting = true);
    final decision = widget.decision;
    try {
      await TrueNasStorageApi(
        ref.read(truenasClientForProvider(decision.instanceId)),
      ).runScrub(pool.name);
    } catch (error) {
      if (mounted) {
        SnackBarHelper.error(
          context,
          'Could not start a scrub of ${pool.name}. '
          '${writeFailureReason(ServiceKey.truenas, error)}',
          cause: error,
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _starting = false);
    }
    ref.invalidate(
      storageAlertPoolProvider((
        instanceId: decision.instanceId,
        disk: decision.subject!,
      )),
    );
  }

  Future<void> _openAlert() async {
    await bringUnderLens(ref, ServiceKey.truenas, widget.decision.instanceId);
    if (!mounted) return;
    context.go(ServiceRoutes.truenasOverview);
  }
}
