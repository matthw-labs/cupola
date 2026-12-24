import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/data/container_managers.dart';
import 'package:cupola/features/containers/domain/models/container_host.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/services/presentation/services_probe.dart'
    show InstanceRef;
import 'package:cupola/features/settings/data/connection_providers.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Every provider here is keyed by the manager it asks, so one set of rooms
/// serves all four. Widgets check `isServiceConfigured` before they watch any
/// of them: a client with no address throws.
///
/// All carry `noProviderRetry`: a refused Komodo pair is counted by Komodo,
/// and ten retries behind a skeleton would lock the address out.
final Map<ServiceKey, ConnectionProviders<ContainerManagerClient>> _managers = {
  for (final service in containerManagers)
    service: ConnectionProviders<ContainerManagerClient>.transport(
      service,
      create: (ref, transport) => openContainerManager(
        service,
        url: transport.url,
        secret: transport.secretOrNull ?? '',
        username: transport.usernameOrNull ?? '',
        pin: transport.pin,
        accessHeaders: transport.access.headers(),
        onlyAtHome: transport.onlyAtHomeOf(service),
      ),
      close: (client) => client.close(),
      retry: noProviderRetry,
    ),
};

/// The client of the connection the app is looking through.
Provider<ContainerManagerClient> containerClientProvider(ServiceKey service) =>
    _managers[service]!.lens;

/// The client of a named connection of [service].
Provider<ContainerManagerClient> containerClientForProvider(
  ServiceKey service,
  String instanceId,
) => _managers[service]!.forConnection(instanceId);

/// Which of a manager's Docker hosts the room is looking at: its id, or null
/// for whichever one [hostInView] picks.
///
/// The app-bar lens, as Dockge's agents are (decision 41). Back to null when
/// the connection lens moves or the connection is pointed elsewhere: a host's
/// id means nothing to another manager, and the same number may be another
/// machine there.
class ContainerHostLens extends Notifier<String?> {
  ContainerHostLens(this.service);

  final ServiceKey service;

  @override
  String? build() {
    ref.watch(containerConnectionProvider(service));
    return null;
  }

  void select(String hostId) => state = hostId;
}

/// The connection a room looks through and where it points. What is remembered
/// of a host, and what was read from one, mean nothing on another.
typedef ContainerConnection = ({String? id, String? url});

final containerConnectionProvider = Provider.autoDispose
    .family<ContainerConnection, ServiceKey>(
      (ref, service) => ref.watch(
        activeInstanceProvider(
          service,
        ).select((instance) => (id: instance?.id, url: instance?.url)),
      ),
    );

final containerHostLensProvider =
    NotifierProvider.family<ContainerHostLens, String?, ServiceKey>(
      ContainerHostLens.new,
    );

/// The host a manager's room opened on, held while the room or any page over it
/// is open.
///
/// With nothing chosen in the lens a room opens on the first host that answers.
/// Asked again at every poll, that rule moved an open room to another machine
/// the moment its own went off: the page of `cache` on one host became the page
/// of the other host's `cache`, under the same title and the same Stop. So the
/// rule is asked once. A host that goes off afterwards is said to be off, and
/// moving to another one is the lens's to do.
class ContainerRoomHost {
  String? _openedOn;

  /// The host to show out of [hosts]: the one [chosen], else the one the room
  /// opened on, else what [hostInView] picks.
  ContainerHost? of(List<ContainerHost> hosts, String? chosen) {
    final host = hostInView(hosts, chosen ?? _openedOn);
    // Held through a list that comes back empty: the next one has it again.
    if (host != null) _openedOn = host.id;
    return host;
  }
}

/// [ContainerRoomHost] of each manager. Gone with the last page that shows it,
/// so a room opened afresh starts on a host that answers.
final containerRoomHostProvider = Provider.autoDispose
    .family<ContainerRoomHost, ServiceKey>((ref, service) {
      ref.watch(containerConnectionProvider(service));
      return ContainerRoomHost();
    });

/// The hosts a manager looks after.
final containerHostsProvider =
    FutureProvider.family<List<ContainerHost>, ServiceKey>(
      (ref, service) => ref.watch(containerClientProvider(service)).getHosts(),
      retry: noProviderRetry,
    );

/// The host a room opens on: the one [chosen] while the manager still lists
/// it, otherwise the first that answers. A manager whose first host is a laptop
/// that is off opens on the one that is on. An open room asks through
/// [ContainerRoomHost], which does not change its mind.
ContainerHost? hostInView(List<ContainerHost> hosts, String? chosen) =>
    hosts.where((host) => host.id == chosen).firstOrNull ??
    hosts.where((host) => host.answering ?? false).firstOrNull ??
    hosts.where((host) => host.answering == null).firstOrNull ??
    hosts.firstOrNull;

/// One read of a manager: its hosts, the one in view, and what runs there.
@immutable
class ContainerReading {
  const ContainerReading({
    required this.hosts,
    required this.host,
    required this.snapshot,
    this.connection,
  });

  /// The connection it was read from, null where a test or a scene made it.
  final ContainerConnection? connection;

  final List<ContainerHost> hosts;

  /// Null for a manager with no host yet, which has nothing to show.
  final ContainerHost? host;

  final ContainerSnapshot snapshot;

  static const _nothing = ContainerSnapshot(stacks: [], containers: []);
}

/// What the three tabs, the stack's page and the container's page all draw:
/// one read, so none of them can disagree with another about a container.
final containerReadingProvider = FutureProvider.autoDispose
    .family<ContainerReading, ServiceKey>((ref, service) async {
      final connection = ref.watch(containerConnectionProvider(service));
      final client = ref.watch(containerClientProvider(service));
      final chosen = ref.watch(containerHostLensProvider(service));
      final room = ref.watch(containerRoomHostProvider(service));
      final hosts = await ref.watch(containerHostsProvider(service).future);
      final host = room.of(hosts, chosen);
      return ContainerReading(
        connection: connection,
        hosts: hosts,
        host: host,
        snapshot: host == null
            ? ContainerReading._nothing
            : await _snapshotOf(client, host),
      );
    }, retry: noProviderRetry);

extension ContainerRoomReading on WidgetRef {
  /// [containerReadingProvider] for a page to draw.
  ///
  /// A page keeps its last answer while the next is read. When the connection
  /// lens moves that answer is another manager's: its rows would stand under
  /// this one's name, and a Stop tapped on one goes by the container's name to
  /// whichever has it here. So it is dropped, and the page waits.
  AsyncValue<ContainerReading> watchContainers(ServiceKey service) {
    final reading = watch(containerReadingProvider(service));
    final from = reading.value?.connection;
    return from == null || from == watch(containerConnectionProvider(service))
        ? reading
        : const AsyncLoading();
  }
}

/// Reads [host], or says that it is the host which does not answer.
///
/// The manager has already said so for one it marks as down, and asking anyway
/// would wait for the same silence. Dockhand finds out by asking, and knows
/// the host by its number alone: the name is added here.
Future<ContainerSnapshot> _snapshotOf(
  ContainerManagerClient client,
  ContainerHost host,
) async {
  if (host.answering == false) {
    throw ContainerHostUnanswered(client.service, host.name);
  }
  try {
    return await client.getSnapshot(host.id);
  } on ContainerHostUnanswered {
    throw ContainerHostUnanswered(client.service, host.name);
  }
}

/// How often an open room reads its host again. The managers themselves read
/// Docker every few seconds; a container that stops should not wait for a
/// pull.
const Duration containerPollInterval = Duration(seconds: 10);

/// The clock id of a manager's poll (`PollClock`).
String containerPollId(ServiceKey service) => 'containers.${service.name}';

/// Keeps an open room current: watched with `watchWhileLive`.
///
/// The hosts are read again too, so a machine that comes back stops being said
/// to be off.
final containerPollingProvider = Provider.autoDispose.family<void, ServiceKey>(
  (ref, service) => ref.gatedPoll(
    id: containerPollId(service),
    interval: containerPollInterval,
    onTick: () => ref.readAgainUnlessInFlight([
      containerHostsProvider(service),
      containerReadingProvider(service),
    ]),
  ),
);

/// Which stack's Compose file.
typedef ContainerStackKey = ({
  ServiceKey service,
  String hostId,
  String stackId,
});

/// A stack's Compose file, null when its manager holds none.
final containerComposeProvider = FutureProvider.autoDispose
    .family<String?, ContainerStackKey>(
      (ref, key) => ref
          .watch(containerClientProvider(key.service))
          .getCompose(key.hostId, key.stackId),
      retry: noProviderRetry,
    );

/// Which container's log.
typedef ContainerLogKey = ({
  ServiceKey service,
  String hostId,
  ContainerRef container,
});

/// The newest lines of a container's log, read when its page opens and again
/// when somebody asks: it does not follow, and the page says so. Null when the
/// host has no container by that name any more.
final containerLogProvider = FutureProvider.autoDispose
    .family<List<LogLine>?, ContainerLogKey>((ref, key) {
      final client = ref.watch(containerClientProvider(key.service));
      return client.followingUpdates<List<LogLine>?>(
        key.hostId,
        key.container,
        (now) => client.getLog(key.hostId, now),
        whenGone: () => null,
      );
    }, retry: noProviderRetry);

/// A manager's figures over **all** its hosts, for the Stack's card: that card
/// stands for the connection, where the room's own rail stands for the host in
/// view.
@immutable
class ContainerCensus {
  const ContainerCensus({
    required this.hosts,
    required this.asked,
    required this.answered,
    required this.stacks,
    required this.runningStacks,
    required this.containers,
    required this.upContainers,
    required this.faults,
  });

  factory ContainerCensus.of(
    List<ContainerSnapshot> snapshots, {
    required int hosts,
    int? asked,
  }) {
    int sum(int Function(ContainerSnapshot) of) =>
        snapshots.fold(0, (total, snapshot) => total + of(snapshot));
    return ContainerCensus(
      hosts: hosts,
      asked: asked ?? hosts,
      answered: snapshots.length,
      stacks: sum((s) => s.stacks.length),
      runningStacks: sum(
        (s) => s.stacks
            .where((stack) => stack.condition == StackCondition.running)
            .length,
      ),
      containers: sum((s) => s.containers.length),
      upContainers: sum((s) => s.upCount),
      faults: sum((s) => s.faults.length),
    );
  }

  final int hosts;

  /// The hosts that were asked: all of them up to [kContainerCensusHosts].
  final int asked;

  /// The hosts these figures were read from.
  final int answered;

  /// Whether a host is missing from the figures, asked or not: they are then
  /// the least there is and never a total.
  bool get isFloor => answered < hosts;

  final int stacks;
  final int runningStacks;
  final int containers;
  final int upContainers;
  final int faults;
}

/// How many hosts a card reads. Past this the figures are of the first ones,
/// written as floors (`40+`), and the hosts figure says how many were read.
const int kContainerCensusHosts = 12;

/// [ContainerCensus] of a connection: the lens's for an empty id.
///
/// A host that is off is left out and shows in `answered`. Only a manager none
/// of whose hosts could be read fails, with the first reason.
final containerCensusProvider = FutureProvider.autoDispose
    .family<ContainerCensus, InstanceRef>((ref, key) async {
      final client = ref.watch(
        containerClientForProvider(key.service, key.instanceId),
      );
      final hosts = await client.getHosts();
      final asked = hosts.take(kContainerCensusHosts).toList();
      Object? failure;
      StackTrace? trace;
      final read = await Future.wait([
        for (final host in asked)
          _snapshotOf(client, host).then<ContainerSnapshot?>(
            (snapshot) => snapshot,
            onError: (Object error, StackTrace at) {
              failure ??= error;
              trace ??= at;
              return null;
            },
          ),
      ]);
      final snapshots = read.nonNulls.toList();
      if (snapshots.isEmpty && failure != null) {
        Error.throwWithStackTrace(failure!, trace!);
      }
      return ContainerCensus.of(
        snapshots,
        hosts: hosts.length,
        asked: asked.length,
      );
    }, retry: noProviderRetry);

/// Everything [service]'s surfaces read: what a pull and a Retry ask again.
List<ProviderOrFamily> containerSourcesOf(ServiceKey service) => [
  containerHostsProvider(service),
  containerReadingProvider(service),
  containerCensusProvider,
];

/// The commands under way, by [containerCommandKey], with the word the row
/// shows meanwhile (`Stopping`).
///
/// A manager answers when Docker has finished, and an update downloads images
/// first: minutes in which a row that still said `running` would get a second
/// tap. App-wide, so it outlives the page that asked.
class ContainerCommands extends Notifier<Map<String, String>> {
  ContainerCommands(this.service);

  final ServiceKey service;

  @override
  Map<String, String> build() => const {};

  /// Marks [key] with [word] while [run] lasts and until the host has been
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

  /// Reads the host again when a room is showing it. The read reports its own
  /// failure where the rows are; here it only ends the wait.
  Future<void> _readAgain() async {
    final reading = containerReadingProvider(service);
    if (!ref.mounted || !ref.exists(reading)) return;
    ref.invalidate(reading);
    final hold = ref.listen(reading, (_, _) {});
    try {
      await ref.read(reading.future);
    } catch (_) {
      // Said by the room.
    } finally {
      if (ref.mounted) hold.close();
    }
  }
}

final containerCommandsProvider =
    NotifierProvider.family<ContainerCommands, Map<String, String>, ServiceKey>(
      ContainerCommands.new,
    );

/// Names a stack or a container among the commands under way. The host is part
/// of it: Dockhand calls a stack by its name, and two hosts can each have a
/// `media`. So is the connection: two Dockhands both number their hosts from
/// one.
String containerCommandKey(String connectionId, String hostId, String id) =>
    '$connectionId/$hostId/$id';
