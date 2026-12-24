import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/proxmox/data/pve_client.dart';
import 'package:cupola/features/proxmox/domain/models/pve_models.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_version.dart';
import 'package:cupola/features/settings/data/connection_providers.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// How far Cupola may go on a connection, by the connection's id.
///
/// Kept on this device only: it is not in the settings that a backup, a paired
/// device or an invitation carries, so nobody receives a connection that is
/// already allowed to change things. It is kept with a mark of the token it was
/// given for, and a connection whose token changed looks again until somebody
/// says otherwise.
class PveControlSetting extends Notifier<PveControl> {
  PveControlSetting(this.connectionId);

  final String connectionId;

  static String _key(String connectionId) => ServiceInstance(
    id: connectionId,
    service: ServiceKey.proxmox,
  ).controlStorageKey;

  /// What the preferences hold when [connection] may go as far as [control]:
  /// for the demo, whose connections nobody was there to allow.
  static (String, String) entryOf(
    ServiceInstance connection,
    PveControl control,
  ) => (_key(connection.id), '${control.name}:${_markOf(connection)}');

  @override
  PveControl build() {
    final mark = ref.watch(_tokenMarkProvider(connectionId));
    if (mark == null) return PveControl.look;
    final held = ref
        .watch(sharedPreferencesProvider)
        .getString(_key(connectionId))
        ?.split(':');
    if (held == null || held.length != 2 || held.last != mark) {
      return PveControl.look;
    }
    return PveControl.fromName(held.first);
  }

  Future<void> allow(PveControl control) async {
    final mark = ref.read(_tokenMarkProvider(connectionId));
    if (mark == null) return;
    final prefs = ref.read(sharedPreferencesProvider);
    if (control == PveControl.look) {
      await prefs.remove(_key(connectionId));
    } else {
      await prefs.setString(_key(connectionId), '${control.name}:$mark');
    }
    if (ref.mounted) state = control;
  }
}

/// A mark of the token a connection uses: enough to tell that it changed, and
/// no way back to it. Null for a connection that is not there.
final _tokenMarkProvider = Provider.family<String?, String>(
  (ref, connectionId) => ref.watch(
    currentSettingsProvider.select((settings) {
      final instance = settings.instanceById(connectionId);
      if (instance == null || instance.service != ServiceKey.proxmox) {
        return null;
      }
      return _markOf(instance);
    }),
  ),
);

String _markOf(ServiceInstance connection) => sha256
    .convert(
      utf8.encode(
        '${connection.id}\n${connection.username.trim()}\n'
        '${connection.credential.trim()}',
      ),
    )
    .toString()
    .substring(0, 16);

final pveControlProvider =
    NotifierProvider.family<PveControlSetting, PveControl, String>(
      PveControlSetting.new,
    );

/// The token this connection signs in with, `user@realm!name`. A name and not
/// a secret: the secret stays with the client.
final pveTokenIdProvider = Provider<String>(
  (ref) => ref.watch(
    activeInstanceProvider(
      ServiceKey.proxmox,
    ).select((instance) => instance?.username.trim() ?? ''),
  ),
);

final _pve = ConnectionProviders<PveClient>.transport(
  ServiceKey.proxmox,
  create: (ref, transport) => PveClient(
    baseUrl: transport.url,
    tokenId: transport.usernameOrNull ?? '',
    secret: transport.secretOrNull ?? '',
    // Part of what the client is: going further builds another one.
    control: ref.watch(pveControlProvider(transport.instanceId)),
    certFingerprint: transport.pin,
    accessHeaders: transport.access.headers(),
    onlyAtHome: transport.onlyAtHomeOf(ServiceKey.proxmox),
  ),
  close: (client) => client.close(),
  retry: noProviderRetry,
);

/// The client of the connection the app is looking through.
final Provider<PveClient> pveClientProvider = _pve.lens;

/// The client of a named connection.
final pveClientForProvider = _pve.forConnection;

/// The id of the connection the rooms look through, empty with none.
final pveConnectionIdProvider = Provider<String>(
  (ref) => ref.watch(
    activeInstanceProvider(
      ServiceKey.proxmox,
    ).select((instance) => instance?.id ?? ''),
  ),
);

/// What the token of a connection may do, asked once for each token.
final pvePermissionsProvider = FutureProvider.family<PvePermissions, String>(
  (ref, connectionId) =>
      ref.watch(pveClientForProvider(connectionId)).getPermissions(),
  retry: noProviderRetry,
);

/// The release of the connection in view: a few of Proxmox's pages came with
/// 9. Null while it is not known, and nothing is hidden on its account then.
final pveVersionProvider = FutureProvider<PveVersion?>(
  (ref) async =>
      PveVersion.parse(await ref.watch(pveClientProvider).getVersion()),
  retry: noProviderRetry,
);

/// Both locks of the connection in view. Until the token's privileges are read
/// nothing is held back on their account: the server answers for itself.
final pveAccessProvider = Provider<PveAccess>((ref) {
  final id = ref.watch(pveConnectionIdProvider);
  return PveAccess(
    control: ref.watch(pveControlProvider(id)),
    permissions: id.isEmpty
        ? null
        : ref.watch(pvePermissionsProvider(id)).value,
  );
});

/// The capability layer's question, for the words beside `Answering`.
Future<CapabilityGrant> probePveCapability(Ref ref, String connectionId) async {
  try {
    final held = await ref.watch(pvePermissionsProvider(connectionId).future);
    return held.canChangeSomething
        ? const CapabilityGrant.readWrite()
        : const CapabilityGrant.readOnly();
  } catch (_) {
    return const CapabilityGrant.unanswered();
  }
}

/// One look at the cluster: what every tab, a guest's page and a node's page
/// draw, so none can disagree with another.
final pveReadingProvider = FutureProvider.autoDispose<PveReading>(
  (ref) => ref.watch(pveClientProvider).getReading(),
  retry: noProviderRetry,
);

/// [pveReadingProvider] of a named connection, for the Stack's card, the Home
/// and what needs somebody.
final pveReadingForProvider = FutureProvider.autoDispose
    .family<PveReading, String>((ref, connectionId) {
      final lens = ref.watch(pveConnectionIdProvider);
      return connectionId.isEmpty || connectionId == lens
          ? ref.watch(pveReadingProvider.future)
          : ref.watch(pveClientForProvider(connectionId)).getReading();
    }, retry: noProviderRetry);

/// How often an open room reads the cluster again. Proxmox's own figures move
/// every ten seconds or so.
const Duration pvePollInterval = Duration(seconds: 10);

const String pvePollId = 'proxmox.cluster';

/// Keeps an open room current: watched with `watchWhileLive`.
final pvePollingProvider = Provider.autoDispose<void>(
  (ref) => ref.gatedPoll(
    id: pvePollId,
    interval: pvePollInterval,
    onTick: () => ref.readAgainUnlessInFlight([pveReadingProvider]),
  ),
);

/// Keeps a guest's page current: its own figures move faster than the
/// cluster's list.
final pveGuestPollingProvider = Provider.autoDispose.family<void, PveGuestRef>(
  (ref, guest) => ref.gatedPoll(
    id: 'proxmox.guest.${guest.vmid}',
    interval: const Duration(seconds: 5),
    onTick: () => ref.readAgainUnlessInFlight([
      pveReadingProvider,
      pveGuestStatusProvider(guest),
    ]),
  ),
);

final pveGuestStatusProvider = FutureProvider.autoDispose
    .family<PveGuestStatus, PveGuestRef>(
      (ref, guest) async => PveGuestStatus.fromJson(
        await ref.watch(pveClientProvider).read('${guest.path}/status/current'),
      ),
      retry: noProviderRetry,
    );

/// A read any page can make: a path under `/api2/json` and its parameters.
///
/// The administration of Proxmox is some sixty lists and forms over one shape
/// of answer. They share one provider rather than have sixty that would only
/// differ in the path.
@immutable
class PveQuery {
  const PveQuery(this.path, [this.parameters = const {}]);

  final String path;
  final Map<String, String> parameters;

  @override
  bool operator ==(Object other) =>
      other is PveQuery &&
      other.path == path &&
      mapEquals(other.parameters, parameters);

  @override
  int get hashCode => Object.hash(
    path,
    Object.hashAllUnordered([
      for (final entry in parameters.entries) '${entry.key}=${entry.value}',
    ]),
  );

  @override
  String toString() => 'PveQuery($path)';
}

final pveReadProvider = FutureProvider.autoDispose.family<Object?, PveQuery>(
  (ref, query) =>
      ref.watch(pveClientProvider).read(query.path, query: query.parameters),
  retry: noProviderRetry,
);

/// The commands under way, by [pveCommandKey], with the word the row shows
/// meanwhile (`Starting`). App-wide, so it outlives the page that asked.
class PveCommands extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  /// Marks [key] with [word] while [run] lasts and until the cluster has been
  /// read again, whatever the outcome: taken off before that, the row would go
  /// back to its old state, with its old button, for as long as the read takes.
  Future<void> during(
    String key,
    String word,
    Future<void> Function() run,
  ) async {
    state = {...state, key: word};
    try {
      await run();
    } finally {
      await _readAgain();
      if (ref.mounted) state = {...state}..remove(key);
    }
  }

  Future<void> _readAgain() async {
    if (!ref.mounted || !ref.exists(pveReadingProvider)) return;
    ref.invalidate(pveReadingProvider);
    final hold = ref.listen(pveReadingProvider, (_, _) {});
    try {
      await ref.read(pveReadingProvider.future);
    } catch (_) {
      // Said by the room.
    } finally {
      if (ref.mounted) hold.close();
    }
  }
}

final pveCommandsProvider = NotifierProvider<PveCommands, Map<String, String>>(
  PveCommands.new,
);

/// Names something among the commands under way. The connection is part of it:
/// two servers can each have a VM 100.
String pveCommandKey(String connectionId, Object thing) =>
    '$connectionId/$thing';

/// Everything the rooms read: what a pull and a Retry ask again.
List<ProviderOrFamily> get pveSources => [
  pveReadingProvider,
  pveReadingForProvider,
  pveGuestStatusProvider,
  pveReadProvider,
];
