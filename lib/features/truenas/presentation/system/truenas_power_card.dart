import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';

/// Restart and Shut down, the last row of the System page's "This machine"
/// group (decision 38).
///
/// The two controls in the app that end the session they are issued from, and
/// the only two nothing in Cupola can undo: once the host is down, the app
/// cannot wake it. Only the physical power button or IPMI can. That asymmetry
/// is what the confirm has to carry, and why it asks for the hostname typed out
/// rather than a Yes: a tap is reversible muscle memory, a hostname is not
/// something you supply by accident on a scrolling page.
///
/// It draws no card of its own: the group it sits in carries the surface, and
/// the buttons are outlined, never amber, since nothing is wrong at rest. Past
/// the 130% reading size the two buttons stack, full width, so a label never
/// breaks inside a word.
class TrueNasPowerCard extends ConsumerWidget {
  const TrueNasPowerCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final info = ref.watch(truenasSystemInfoProvider);
    // The hostname is what the confirm asks to be typed. Without it the row
    // still draws, and the confirm falls back to the service's own name as
    // the phrase.
    final hostname = info.asData?.value?.hostname;

    final restart = _restartButton(context, ref, hostname: hostname);
    final shutdown = _shutdownButton(context, ref, hostname: hostname);
    final stacked = MediaQuery.textScalerOf(context).scale(14) > 14 * 1.3;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.l,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The hostname is what the confirm asks to be typed. Without it the
          // caption still reads as a sentence: "—" is an unknown figure, not a
          // name, so it is not shown in its place.
          Text(
            hostname == null
                ? 'Both end this connection.'
                : 'Both end this connection to $hostname.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.l),
          if (stacked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                restart,
                const SizedBox(height: AppSpacing.m),
                shutdown,
              ],
            )
          else
            Row(
              children: [
                Expanded(child: restart),
                const SizedBox(width: AppSpacing.m),
                Expanded(child: shutdown),
              ],
            ),
        ],
      ),
    );
  }

  // Gated on the probe alone: these two never see a reply, so they cannot
  // learn a refusal, and both are `FULL_ADMIN`-only, which the probe reads
  // without ambiguity. Gated at the tap that opens the typed confirmation,
  // never after the name is typed.
  Widget _restartButton(
    BuildContext context,
    WidgetRef ref, {
    required String? hostname,
  }) => trueNasGatedButton(
    ref: ref,
    area: TrueNasCapabilityArea.power.key,
    verbPhrase: 'restart this server',
    onTap: () =>
        _confirmThenFire(context, ref, hostname: hostname, restart: true),
    builder: (context, onPressed, annotate) => OutlinedButton(
      onPressed: onPressed,
      child: annotate(
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.restart_alt_rounded, size: DesignTokens.sizeIcon),
            SizedBox(width: AppSpacing.m),
            Flexible(child: Text('Restart…')),
          ],
        ),
      ),
    ),
  );

  Widget _shutdownButton(
    BuildContext context,
    WidgetRef ref, {
    required String? hostname,
  }) => trueNasGatedButton(
    ref: ref,
    area: TrueNasCapabilityArea.power.key,
    verbPhrase: 'shut down this server',
    onTap: () =>
        _confirmThenFire(context, ref, hostname: hostname, restart: false),
    // Neutral, like Restart beside it. Nothing in this app can power the
    // host back on, and the typed confirmation says so in words; red means
    // unreachable and nothing else.
    builder: (context, onPressed, annotate) => OutlinedButton(
      onPressed: onPressed,
      child: annotate(
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Symbols.power_settings_new_rounded,
              size: DesignTokens.sizeIcon,
            ),
            SizedBox(width: AppSpacing.m),
            Flexible(child: Text('Shut down…')),
          ],
        ),
      ),
    ),
  );

  Future<void> _confirmThenFire(
    BuildContext context,
    WidgetRef ref, {
    required String? hostname,
    required bool restart,
  }) async {
    final phrase = hostname ?? 'TrueNAS';
    final ok = await showAppTypedConfirmDialog(
      context,
      icon: restart
          ? Symbols.restart_alt_rounded
          : Symbols.power_settings_new_rounded,
      title: restart ? 'Restart $phrase?' : 'Shut down $phrase?',
      // The drawn copy. It enumerates instead of generalising because "this
      // will stop the server" is a sentence people read past; "the SMB · NFS ·
      // iSCSI shares and this connection" is one they picture.
      message: restart
          ? 'Everything on this host stops while it restarts: apps, instances, '
                'the SMB\u00A0· NFS\u00A0· iSCSI shares and this connection. Cupola will '
                'not know when it is back, reopen this page to find out.'
          : 'Everything on this host stops: apps, instances, the SMB\u00A0· NFS\u00A0· '
                'iSCSI shares and this connection. Nothing in Cupola can bring '
                'it back, only the power button or IPMI can.',
      phrase: phrase,
      confirmLabel: restart ? 'Restart server' : 'Shut down server',
    );
    if (!ok || !context.mounted) return;

    final api = ref.read(truenasSystemApiProvider);
    runTrueNasDetachedAction(
      context,
      action: restart ? api.reboot : api.shutdown,
      // Present tense, always. The socket dies before the host can confirm, so
      // "Restarted" would be a claim nothing here is in a position to make.
      message: restart ? 'Restarting $phrase…' : 'Shutting down $phrase…',
    );
  }
}
