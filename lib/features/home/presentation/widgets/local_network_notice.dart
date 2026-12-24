import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/platform/local_network_access.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/home/presentation/widgets/needs_you_banner.dart';
import 'package:cupola/features/requests/data/my_requests_provider.dart';
import 'package:cupola/features/services/presentation/dashboard_retry.dart';
import 'package:cupola/features/settings/data/local_network_standing.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/shell/domain/shell_audience.dart';
import 'package:cupola/features/shell/domain/stack_health.dart';

/// The OS is keeping Cupola off the local network, said at the top of the Home
/// with the button that lets it back on.
///
/// Its own line and not one of Needs you's: that module can be hidden, the
/// requester has none, and what it would say instead is a red wall of servers
/// that did not answer, every one of them fine. Amber, a fault of this device.
///
/// Absent while the permission is not known to be refused, and while no
/// connection is kept silent by it: one that answers at its address away needs
/// nothing.
class LocalNetworkNotice extends ConsumerWidget {
  const LocalNetworkNotice({super.key});

  /// What the button does, by its result: Android's dialog or its settings,
  /// the settings everywhere else.
  static String get action =>
      LocalNetworkPermission.readsWithoutDialling ? 'Allow' : 'Open Settings';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requester = ref.watch(shellAudienceProvider) == Audience.requester;
    // On Apple's systems the silence is the moment to ask.
    if (LocalNetworkPermission.platformMayGate &&
        !LocalNetworkPermission.readsWithoutDialling) {
      if (requester) {
        ref.listen(requesterHomeFailureProvider, (before, now) {
          if (before == null && now != null) _silence(ref);
        });
      } else {
        ref.listen(unreachableServicesProvider, (before, now) {
          if (!listEquals(before, now) && now.isNotEmpty) _silence(ref);
        });
      }
    }
    // Let on: everything that lives at home is asked again at once, not at the
    // next poll.
    ref.listen(localNetworkStandingProvider, (before, now) {
      if (!now.isOpen || (before?.isOpen ?? false)) return;
      if (before?.access != LocalNetworkAccess.denied &&
          now.access != LocalNetworkAccess.justGranted) {
        return;
      }
      if (requester) {
        retryRequesterHome(ref);
        return;
      }
      final settings = ref.read(currentSettingsProvider);
      retryDashboardServices(ref, {
        for (final service in ServiceKey.values)
          if (settings
              .configuredInstancesOf(service)
              .any((instance) => now.atHome.contains(instance.id)))
            service,
      });
    });

    if (ref.watch(localNetworkBlockedProvider.select((ids) => ids.isEmpty))) {
      return const SizedBox.shrink();
    }
    final line = failureHeadline(
      ServiceFailureReason.localNetworkBlocked,
      subject: '',
    );
    return HomeNoticeLine(
      icon: Symbols.wifi_lock_rounded,
      tone: StatusTone.warning,
      line: line,
      action: action,
      spoken: '$line. $action',
      onTap: () => unawaited(_repair(context)),
    );
  }

  static void _silence(WidgetRef ref) =>
      ref.read(localNetworkKeeperProvider).onSilence();

  static Future<void> _repair(BuildContext context) async {
    final offered = await LocalNetworkPermission.repair();
    if (!offered && context.mounted) {
      SnackBarHelper.info(context, '${LocalNetworkPermission.route}.');
    }
  }
}
