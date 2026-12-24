import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/network/local_network_target.dart';
import 'package:cupola/core/platform/local_network_access.dart';
import 'package:cupola/demo/in_demo.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/connection_reach.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

/// Whether the OS lets Cupola onto the local network, and which connections
/// that decides for.
@immutable
class LocalNetworkStanding {
  const LocalNetworkStanding({
    this.access = LocalNetworkAccess.unknown,
    this.atHome = const {},
  });

  final LocalNetworkAccess access;

  /// The connections, by id, whose address at home is on the local network.
  final Set<String> atHome;

  bool get isOpen =>
      access == LocalNetworkAccess.granted ||
      access == LocalNetworkAccess.justGranted;

  @override
  bool operator ==(Object other) =>
      other is LocalNetworkStanding &&
      other.access == access &&
      setEquals(other.atHome, atHome);

  @override
  int get hashCode => Object.hash(access, Object.hashAllUnordered(atHome));
}

/// The permission as it was last read. Moved only by [LocalNetworkKeeper].
final localNetworkStandingProvider =
    NotifierProvider<LocalNetworkStandingNotifier, LocalNetworkStanding>(
      LocalNetworkStandingNotifier.new,
    );

class LocalNetworkStandingNotifier extends Notifier<LocalNetworkStanding> {
  @override
  LocalNetworkStanding build() => const LocalNetworkStanding();

  void set(LocalNetworkStanding standing) => state = standing;
}

/// The connections a refused permission keeps silent, by id: the ones reached
/// at an address on the local network. One that answers at its address away is
/// not among them. Empty while the permission is not known to be refused.
final localNetworkBlockedProvider = Provider<Set<String>>((ref) {
  final standing = ref.watch(localNetworkStandingProvider);
  if (standing.access != LocalNetworkAccess.denied) return const {};
  final settings = ref.watch(currentSettingsProvider);
  final routes = ref.watch(connectionRoutesProvider);
  return {
    for (final instance in settings.instances)
      if (instance.isConfigured &&
          standing.atHome.contains(instance.id) &&
          (instance.away == null ||
              routes[instance.id] != ConnectionRoute.away))
        instance.id,
  };
});

/// Whether the refused permission is why [ServiceKey] answers nowhere: every
/// connection it has is one of [localNetworkBlockedProvider].
final localNetworkExplainsProvider = Provider.family<bool, ServiceKey>((
  ref,
  service,
) {
  final blocked = ref.watch(localNetworkBlockedProvider);
  if (blocked.isEmpty) return false;
  final ids = [
    for (final instance
        in ref.watch(currentSettingsProvider).configuredInstancesOf(service))
      instance.id,
  ];
  return ids.isNotEmpty && ids.every(blocked.contains);
});

/// Asks the OS for the local network when a connection needs it, and keeps
/// [localNetworkStandingProvider] true to what the person answered.
///
/// The permission is what the whole app stands on, and its absence looks like
/// every server being down at once. So where the OS can be asked outright
/// (Android) it is asked as the app opens with a connection at home, before the
/// person reads a wall of silence. Somebody who already refused is not asked
/// again on every launch: the Home says it, and its button asks.
///
/// On Apple's systems asking can only be done by looking, so it waits until a
/// connection at home stayed silent ([onSilence]): by then the dial itself has
/// raised the alert.
///
/// Never asked with no connection on the local network, nor in the demo.
class LocalNetworkKeeper {
  LocalNetworkKeeper(this._ref);

  final Ref _ref;
  var _looking = false;

  /// What was wanted while a look was under way: whether to ask, or null for
  /// nothing.
  bool? _missed;
  var _disposed = false;

  void _start() {
    if (!LocalNetworkPermission.platformMayGate) return;
    _ref.listen(
      currentSettingsProvider.select(_homeSignature),
      (_, _) =>
          unawaited(_look(ask: LocalNetworkPermission.readsWithoutDialling)),
      fireImmediately: true,
    );
  }

  /// A connection at home did not answer. Only worth asking about where the OS
  /// could not be asked before.
  void onSilence() {
    if (LocalNetworkPermission.readsWithoutDialling ||
        !LocalNetworkPermission.platformMayGate) {
      return;
    }
    unawaited(_look(ask: true));
  }

  /// Back on screen, maybe from the page with the toggle.
  void onResume() {
    if (!LocalNetworkPermission.platformMayGate) return;
    final refused =
        _ref.read(localNetworkStandingProvider).access ==
        LocalNetworkAccess.denied;
    unawaited(
      _look(
        ask: refused && !LocalNetworkPermission.readsWithoutDialling,
        // Nobody is reading an alert here: a refusal still standing is said
        // at once.
        timeout: const Duration(seconds: 5),
      ),
    );
  }

  Future<void> _look({
    required bool ask,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (_disposed) return;
    if (_looking) {
      _missed = ask || (_missed ?? false);
      return;
    }
    _looking = true;
    try {
      final atHome = await _connectionsAtHome();
      if (_disposed) return;
      if (atHome.isEmpty) {
        _set(const LocalNetworkStanding());
        return;
      }
      final access = ask
          ? await LocalNetworkPermission.resolve(
              askAgain: false,
              // On Android the wait is a person in front of a dialog.
              timeout: LocalNetworkPermission.readsWithoutDialling
                  ? const Duration(minutes: 2)
                  : timeout,
            )
          : await LocalNetworkPermission.check();
      if (_disposed) return;
      // Having looked and seen no refusal takes a refusal back: it is all a
      // Mac can say of a permission granted since. Not having looked takes
      // nothing back.
      final before = _ref.read(localNetworkStandingProvider).access;
      _set(
        LocalNetworkStanding(
          access: !ask && access == LocalNetworkAccess.unknown
              ? before
              : access,
          atHome: atHome,
        ),
      );
    } finally {
      _looking = false;
      // The connections changed, or the app came back, while this one waited.
      if (_missed case final ask?) {
        _missed = null;
        unawaited(_look(ask: ask));
      }
    }
  }

  Future<Set<String>> _connectionsAtHome() async {
    if (_ref.read(inDemoProvider)) return const {};
    final settings = _ref.read(currentSettingsProvider);
    final configured = [
      for (final instance in settings.instances)
        if (instance.isConfigured) instance,
    ];
    final local = await Future.wait([
      for (final instance in configured)
        targetIsOnLocalNetwork(
          reachOf(settings, instance, ConnectionRoute.home).url,
        ),
    ]);
    return {
      for (final (index, instance) in configured.indexed)
        if (local[index]) instance.id,
    };
  }

  void _set(LocalNetworkStanding standing) =>
      _ref.read(localNetworkStandingProvider.notifier).set(standing);

  void dispose() => _disposed = true;
}

/// Which connections there are and where they live at home: what makes the
/// question worth asking again.
String _homeSignature(SettingsModel settings) => [
  for (final instance in settings.instances)
    if (instance.isConfigured)
      '${instance.id} ${reachOf(settings, instance, ConnectionRoute.home).url}',
].join('\n');

/// The app's [LocalNetworkKeeper], started by the app's root and alive for the
/// run.
final localNetworkKeeperProvider = Provider<LocalNetworkKeeper>((ref) {
  final keeper = LocalNetworkKeeper(ref).._start();
  final listener = AppLifecycleListener(onResume: keeper.onResume);
  ref.onDispose(() {
    listener.dispose();
    keeper.dispose();
  });
  return keeper;
});
