import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/connection_reach.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/truenas/data/network_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// What one trial is about: the interface, and the two hosts it moves between.
class TrialRun {
  const TrialRun({
    required this.interfaceName,
    required this.oldHost,
    required this.newHost,
    required this.path,
    required this.sentAt,
  });

  final String interfaceName;

  /// The host Cupola reached TrueNAS at when the trial began.
  final String oldHost;

  /// The host Cupola reconnects at. Equal to [oldHost] when it does not move.
  final String newHost;

  /// What the trial does to the address Cupola reaches TrueNAS at (see
  /// [trialHostFor]).
  final TrialPath path;

  /// When the commit was sent: the start of TrueNAS's countdown.
  final DateTime sentAt;

  bool get moves => newHost != oldHost;
}

/// Where a trial stands. The page reads this; the notifier moves it.
sealed class TrueNasTrial {
  const TrueNasTrial();
}

/// Nothing in flight. [notice] is what the last trial said, in blue, or in
/// amber when [amber]. [reverted] is set once when TrueNAS went back to the
/// old settings: the page then takes the settings TrueNAS holds again.
final class TrialIdle extends TrueNasTrial {
  const TrialIdle({this.notice, this.amber = false, this.reverted = false});
  final String? notice;
  final bool amber;
  final bool reverted;
}

/// Changes are staged in TrueNAS and no trial runs: a trial from the web UI,
/// or an earlier run. The page offers only `Change in TrueNAS`.
final class TrialPending extends TrueNasTrial {
  const TrialPending();
}

/// The commit is sent and the first answer has not come: frame C.
final class TrialTrying extends TrueNasTrial {
  const TrialTrying(this.run);
  final TrialRun run;
}

/// Cupola cannot reach TrueNAS at the new host: frame E, amber, the countdown
/// from the local clock.
final class TrialNotReached extends TrueNasTrial {
  const TrialNotReached(this.run, {this.notice});
  final TrialRun run;
  final String? notice;
}

/// Cupola reached TrueNAS at the new host: frame D. The countdown is
/// TrueNAS's [remaining] seconds, counted from [answeredAt].
final class TrialReached extends TrueNasTrial {
  const TrialReached(
    this.run, {
    required this.remaining,
    required this.answeredAt,
    this.notice,
  });
  final TrialRun run;
  final int remaining;
  final DateTime answeredAt;
  final String? notice;
}

/// TrueNAS has gone back, or is going: Cupola reconnects at the old host.
final class TrialReturning extends TrueNasTrial {
  const TrialReturning(this.run, {required this.since});
  final TrialRun run;
  final DateTime since;
}

/// The old host did not answer for two minutes: amber, nothing to press.
final class TrialUnreachable extends TrueNasTrial {
  const TrialUnreachable(this.run);
  final TrialRun run;
}

/// Kept at a new host. [movable] are the other services at the old host, all
/// to be moved when the person agrees; empty when there are none.
final class TrialKept extends TrueNasTrial {
  const TrialKept(this.run, this.movable);
  final TrialRun run;
  final List<ServiceInstance> movable;
}

/// Why a start was refused before the commit: the server's own sentence.
class TrialStartFailure {
  const TrialStartFailure(this.message);
  final String message;
}

/// What the 25.10 apply would drop, and the live values that keep it: the
/// settings at risk, the readable gateway, the readable name servers among
/// them, and whether the gateway itself is at risk. One read for both the
/// trial's keep step and the review page's sentence, so the two can never
/// disagree about what is kept.
Future<
  ({
    List<String> removed,
    String? gateway,
    Map<String, String> nameservers,
    bool gatewayAtRisk,
  })
>
networkConfigAtRisk(TrueNasNetworkApi api) async {
  final removed = await api.networkConfigToBeRemoved();
  if (removed.isEmpty) {
    return (
      removed: removed,
      gateway: null,
      nameservers: const <String, String>{},
      gatewayAtRisk: false,
    );
  }
  final raw = await api.getConfigMap();
  final live = mapOrNull(raw['state']);
  String? liveValue(String key) =>
      stringOrNull(live?[key]) ?? stringOrNull(raw[key]);
  return (
    removed: removed,
    gateway: liveValue('ipv4gateway'),
    nameservers: {
      for (final key in ['nameserver1', 'nameserver2', 'nameserver3'])
        if (removed.contains(key) && liveValue(key) != null)
          key: liveValue(key)!,
    },
    gatewayAtRisk: removed.contains('ipv4gateway'),
  );
}

/// How the trial reaches TrueNAS: a probe client for an address and its
/// certificate pin and access, built per probe and closed after it.
typedef TrueNasProbeFactory =
    TrueNasWsClient Function(ConnectionReach reach, String apiKey);

/// The probe: a fresh client for one attempt, with a short call timeout so a
/// silent address is a miss within seconds, not a minute.
final truenasProbeFactoryProvider = Provider<TrueNasProbeFactory>(
  (ref) =>
      (reach, apiKey) => TrueNasWsClient(
        baseUrl: reach.url,
        apiKey: apiKey,
        certFingerprint: reach.pin,
        accessHeaders: reach.access.headers(),
        callTimeout: const Duration(seconds: 5),
      ),
);

/// The clock the trial counts with: `DateTime.now` in the app, a fixed one in
/// tests.
final truenasTrialClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

final truenasInterfaceTrialProvider =
    NotifierProvider<TrueNasInterfaceTrial, TrueNasTrial>(
      TrueNasInterfaceTrial.new,
    );

/// How often the page polls the trial while it is on screen, or null when
/// there is nothing to poll.
Duration? truenasTrialPollEvery(TrueNasTrial trial) => switch (trial) {
  TrialTrying() ||
  TrialNotReached() ||
  TrialReached() ||
  TrialReturning() => TrueNasInterfaceTrial.pollEvery,
  _ => null,
};

/// Stages, commits and follows one interface change under TrueNAS's own trial.
///
/// The notifier holds no timer. The page's visibility gate calls [poll] once a
/// second while it is on screen; a probe runs at most every
/// [TrueNasInterfaceTrial.probeEvery]. Nothing reads while the page is covered,
/// and the trial itself is server-side, so a page left open or closed is
/// settled on its next look ([attach], then [poll]).
class TrueNasInterfaceTrial extends Notifier<TrueNasTrial> {
  static const pollEvery = Duration(seconds: 1);
  static const probeEvery = Duration(seconds: 3);
  static const returnWindow = Duration(minutes: 2);

  /// After the commit TrueNAS is reconfiguring, and the first probes usually
  /// fail: a failure inside this window is still trying, not amber.
  static const graceAfterCommit = Duration(seconds: 15);

  /// The blue line after TrueNAS went back by itself or on `Go back now`.
  static const wentBackNotice = 'TrueNAS went back to the old settings.';
  static const _keptNotice = 'TrueNAS keeps the new settings.';
  static const _notConfirmed = 'TrueNAS did not confirm. Press Keep again.';
  static const _unread =
      'Cupola could not read the interface back. Check it in TrueNAS.';

  bool _busy = false;
  DateTime? _lastProbe;

  /// What the trial asked for: the DHCP flag and, when static, the address and
  /// prefix. A read-back compares TrueNAS's interface with it.
  ({bool dhcp, String? address, int? prefix})? _asked;

  /// The connection the trial runs on: its id, key, and the reach it began at.
  String? _instanceId;
  String? _apiKey;
  ConnectionReach? _oldReach;

  TrueNasNetworkApi get _mainApi => ref.read(truenasNetworkApiProvider);

  DateTime _now() => ref.read(truenasTrialClockProvider)();

  @override
  TrueNasTrial build() => const TrialIdle();

  /// The page opened. A trial still waiting on the device is picked up: changes
  /// staged in TrueNAS show as [TrialPending]; a trial that gave up for the
  /// moment resumes its return to the old host.
  Future<void> attach() async {
    final current = state;
    if (current is TrialIdle) {
      final pending = await _readPending();
      if (pending == true && ref.mounted && state is TrialIdle) {
        state = const TrialPending();
      }
    } else if (current is TrialPending) {
      if (await _readPending() == false && ref.mounted) {
        state = const TrialIdle();
      }
    } else if (current is TrialUnreachable) {
      state = TrialReturning(current.run, since: _now());
      _lastProbe = null;
    }
  }

  Future<bool?> _readPending() async {
    try {
      return await _mainApi.hasPendingInterfaceChanges();
    } on Object {
      return null;
    }
  }

  /// Dismisses the notice an outcome left.
  void dismiss() {
    if (state is TrialIdle) state = const TrialIdle();
  }

  /// Stages [iface]'s new address (or DHCP), commits it under TrueNAS's trial,
  /// and starts following it. Returns the refusal when TrueNAS will not take
  /// the change before the commit, or null when the trial started.
  Future<TrialStartFailure?> start({
    required TrueNasInterface iface,
    required bool ipv4Dhcp,
    required Ipv4Cidr? address,
  }) async {
    if (_busy || state is! TrialIdle && state is! TrialPending) return null;
    final instance = ref.read(activeInstanceProvider(ServiceKey.truenas));
    final reach = instance == null
        ? null
        : ref.read(connectionReachProvider(instance.id));
    final route = instance == null
        ? null
        : ref.read(connectionRouteProvider(instance.id));
    final configured = iface.configuredAliases;
    final oldHost = reach == null ? null : reachedHost(reach.url);
    if (instance == null || reach == null || oldHost == null) {
      return const TrialStartFailure('Cupola has no address for TrueNAS.');
    }
    if (configured == null) {
      return const TrialStartFailure(
        'TrueNAS did not send the addresses of this interface, so Cupola '
        'cannot write them. Change them in TrueNAS.',
      );
    }
    if (!ipv4Dhcp && address == null) {
      return const TrialStartFailure(
        'Enter an address, such as 192.168.1.20/24.',
      );
    }

    final aliases = ipv4Dhcp || address == null
        ? configured
        : aliasesWithFirstIpv4(
            configured,
            TrueNasAlias(
              type: 'INET',
              address: address.address,
              netmask: address.prefix,
            ),
          );
    final target = trialHostFor(
      oldHost: oldHost,
      dhcpAfter: ipv4Dhcp,
      onHome: route == ConnectionRoute.home,
      iface: iface,
      newAddress: address?.address,
    );

    _busy = true;
    // Set once the change is staged, so a failure after that point undoes it
    // instead of leaving it staged in TrueNAS with nobody told.
    TrueNasNetworkApi? stagedApi;
    try {
      final api = _mainApi;
      final version = await _versionOrNull();
      // Fail closed: an unread version must not read as pre-25.10, because
      // then the keep step below is skipped on exactly the servers that
      // need it, and the apply can wipe the gateway and name servers
      // mid-trial.
      if (version == null) {
        return const TrialStartFailure(
          'Could not read the TrueNAS version. Retry.',
        );
      }
      await api.updateInterface(
        iface.name,
        ipv4Dhcp: ipv4Dhcp,
        aliases: aliases,
      );
      stagedApi = api;
      if (version >= const TrueNasVersion(25, 10)) {
        final refusal = await _keepNetworkConfig(api);
        if (refusal != null) {
          await _rollbackQuietly(api);
          return TrialStartFailure(refusal);
        }
      }
      final sentAt = _now();
      try {
        await api.commitInterfaces();
      } on TrueNasRpcException catch (error) {
        await _rollbackQuietly(api);
        return TrialStartFailure(error.message);
      } on Object {
        // A commit whose reply never came: the old address may be gone under
        // it. That is trying, not failing: the probes decide.
      }
      _instanceId = instance.id;
      _apiKey = instance.credential;
      _oldReach = reach;
      _asked = (
        dhcp: ipv4Dhcp,
        address: address?.address,
        prefix: address?.prefix,
      );
      _lastProbe = null;
      state = TrialTrying(
        TrialRun(
          interfaceName: iface.name,
          oldHost: oldHost,
          newHost: target.host,
          path: target.path,
          sentAt: sentAt,
        ),
      );
      return null;
    } on TrueNasRpcException catch (error) {
      if (stagedApi case final api?) await _rollbackQuietly(api);
      return TrialStartFailure(error.message);
    } on Object {
      if (stagedApi case final api?) await _rollbackQuietly(api);
      return const TrialStartFailure(
        'Could not reach TrueNAS to change the interface. Retry.',
      );
    } finally {
      _busy = false;
    }
  }

  /// 25.10 only: keeps the gateway and name servers the next apply would wipe.
  /// Returns a refusal sentence when they cannot be kept, or null when nothing
  /// needs keeping or it was kept. The gateway only has to be readable when
  /// it is itself at risk: a server whose only risk is a name server, and
  /// which holds no gateway to read, can still change its interface.
  Future<String?> _keepNetworkConfig(TrueNasNetworkApi api) async {
    final atRisk = await networkConfigAtRisk(api);
    if (atRisk.removed.isEmpty) return null;
    if (atRisk.gatewayAtRisk && atRisk.gateway == null) {
      return 'TrueNAS would drop settings Cupola cannot keep. Change them in TrueNAS.';
    }
    await api.saveNetworkConfig(
      ipv4gateway: atRisk.gateway,
      nameservers: atRisk.nameservers,
    );
    return null;
  }

  Future<void> _rollbackQuietly(TrueNasNetworkApi api) async {
    try {
      await api.rollbackInterfaces();
    } on Object {
      // The staged change is still undone by TrueNAS on its own, or at the
      // next open, which reads has_pending_changes.
    }
  }

  Future<TrueNasVersion?> _versionOrNull() async {
    try {
      return await ref.read(truenasVersionProvider.future);
    } on Object {
      return null;
    }
  }

  /// One step of the trial, called by the page once a second while it is on
  /// screen. Probes at most every [probeEvery]; moves the state on the
  /// countdown's end and on the answers.
  Future<void> poll() async {
    if (_busy) return;
    final current = state;
    final now = _now();
    switch (current) {
      case TrialTrying(:final run) || TrialNotReached(:final run):
        if (now.difference(run.sentAt) >=
            const Duration(seconds: trueNasTrialSeconds)) {
          state = TrialReturning(run, since: now);
          _lastProbe = null;
          await _probeReturning();
        } else if (_probeDue(now)) {
          await _probeNew(run);
        }
      case TrialReached(:final run, :final remaining, :final answeredAt):
        if (remaining - now.difference(answeredAt).inSeconds <= 0) {
          state = TrialReturning(run, since: now);
          _lastProbe = null;
          await _probeReturning();
        } else if (_probeDue(now)) {
          await _probeNew(run);
        }
      case TrialReturning():
        await _probeReturning();
      default:
    }
  }

  bool _probeDue(DateTime now) =>
      _lastProbe == null || now.difference(_lastProbe!) >= probeEvery;

  /// The connection to a host of this trial: the old reach with [host] in place
  /// of its host, its pin and access kept.
  ConnectionReach? _reachFor(String host) {
    final reach = _oldReach;
    if (reach == null) return null;
    return (
      url: movedUrl(reach.url, host),
      access: reach.access,
      pin: reach.pin,
    );
  }

  /// Runs [body] on a fresh probe to [host]. Reached is whether the server
  /// answered the call at all; a refused or lost call is not reached.
  Future<({bool reached, T? value})> _probe<T>(
    String host,
    Future<T> Function(TrueNasNetworkApi api) body,
  ) async {
    final reach = _reachFor(host);
    final key = _apiKey;
    if (reach == null || key == null) return (reached: false, value: null);
    final client = ref.read(truenasProbeFactoryProvider)(reach, key);
    try {
      final value = await body(TrueNasNetworkApi(client));
      return (reached: true, value: value);
    } on Object {
      return (reached: false, value: null);
    } finally {
      try {
        await client.close();
      } on Object {
        // A closed socket that refuses to close is already gone.
      }
    }
  }

  Future<void> _probeNew(TrialRun run) async {
    _busy = true;
    _lastProbe = _now();
    try {
      final result = await _probe(run.newHost, (api) => api.checkinWaiting());
      if (!ref.mounted) return;
      final now = _now();
      if (!result.reached) {
        // Trying stays neutral through the grace window: TrueNAS is still
        // reconfiguring, and only a failure after it is amber.
        if (state is TrialTrying &&
            now.difference(run.sentAt) <
                TrueNasInterfaceTrial.graceAfterCommit) {
          return;
        }
        state = TrialNotReached(run);
        return;
      }
      final left = result.value;
      if (left == null) {
        state = TrialReturning(run, since: now);
        _lastProbe = null;
        return;
      }
      state = TrialReached(run, remaining: left, answeredAt: now);
    } finally {
      _busy = false;
    }
  }

  /// What a read-back finds at a host: whether a change still waits, and the
  /// interface as TrueNAS holds it now (null when it could not be read).
  Future<({bool pending, TrueNasInterface? iface})> _readBack(
    TrueNasNetworkApi api,
    TrialRun run,
  ) async {
    final pending = await api.hasPendingInterfaceChanges();
    TrueNasInterface? iface;
    try {
      iface = await api.interfaceNamed(run.interfaceName);
    } on Object {
      iface = null;
    }
    return (pending: pending, iface: iface);
  }

  /// Whether [iface] holds what the trial asked for: the DHCP flag, and when
  /// static, the first IPv4 alias's address and prefix.
  bool _holdsAsked(TrueNasInterface iface) {
    final asked = _asked;
    if (asked == null) return false;
    if ((iface.ipv4Dhcp ?? false) != asked.dhcp) return false;
    if (asked.dhcp) return true;
    final first = firstIpv4Alias(iface.configuredAliases ?? const []);
    return first != null &&
        first.address == asked.address &&
        first.netmask == asked.prefix;
  }

  /// Settles a read-back at [host]. Pending: the trial is open in TrueNAS.
  /// Unread: the interface cannot say, so Cupola says so. Otherwise the
  /// interface decides: what was asked is kept, anything else went back.
  Future<void> _judge(
    TrialRun run,
    ({bool pending, TrueNasInterface? iface}) read,
  ) async {
    if (read.pending) {
      state = const TrialPending();
      return;
    }
    final iface = read.iface;
    if (iface == null) {
      state = const TrialIdle(notice: _unread, amber: true);
      return;
    }
    if (_holdsAsked(iface)) {
      await _kept(run);
      return;
    }
    state = const TrialIdle(notice: wentBackNotice, reverted: true);
    ref.invalidate(truenasInterfacesProvider);
  }

  Future<void> _probeReturning() async {
    final current = state;
    if (current is! TrialReturning) return;
    final run = current.run;
    if (!_probeDue(_now()) && _lastProbe != null) return;
    _busy = true;
    _lastProbe = _now();
    try {
      // TrueNAS's own clock may run a second or two behind this one: while
      // Cupola waits for the return, a trial still pending is a reason to ask
      // again, not an answer. Past the window it is one (TrialPending).
      final waiting = _now().difference(current.since) < returnWindow;
      final old = await _probe(run.oldHost, (api) => _readBack(api, run));
      if (!ref.mounted || state is! TrialReturning) return;
      if (old.reached) {
        if (old.value!.pending && waiting) return;
        await _judge(run, old.value!);
        return;
      }
      // A keep that landed while its reply was lost leaves TrueNAS at the new
      // address, so the new host is read as well.
      if (run.moves) {
        final fresh = await _probe(run.newHost, (api) => _readBack(api, run));
        if (!ref.mounted || state is! TrialReturning) return;
        if (fresh.reached) {
          if (fresh.value!.pending && waiting) return;
          await _judge(run, fresh.value!);
          return;
        }
      }
      if (_now().difference(current.since) >= returnWindow) {
        state = TrialUnreachable(run);
      }
    } finally {
      _busy = false;
    }
  }

  /// The trial kept: TrueNAS's address moves to the new host (the connection
  /// editor's path), and the other services at the old host are offered.
  Future<void> _kept(TrialRun run) async {
    final id = _instanceId;
    if (run.moves && id != null) {
      final movable = ref
          .read(currentSettingsProvider)
          .instancesSharingHostOf(run.oldHost, exceptId: id);
      await _move(id, run.newHost);
      state = movable.isEmpty
          ? const TrialIdle(notice: _keptNotice)
          : TrialKept(run, movable);
    } else {
      state = const TrialIdle(notice: _keptNotice);
    }
    ref.invalidate(truenasInterfacesProvider);
  }

  /// Keeps the trial's settings (frame D). A reply that never came may still
  /// have landed: the read-back at the new host decides, never a guess.
  Future<void> keep() async {
    final current = state;
    if (current is! TrialReached || _busy) return;
    final run = current.run;
    _busy = true;
    try {
      final kept = await _probe(run.newHost, (api) => api.checkinInterfaces());
      if (!ref.mounted) return;
      if (kept.reached) {
        await _kept(run);
        return;
      }
      final waiting = await _probe(run.newHost, (api) => api.checkinWaiting());
      if (!ref.mounted) return;
      if (!waiting.reached) {
        state = TrialNotReached(
          run,
          notice: 'Cupola lost TrueNAS before it could keep the settings.',
        );
        return;
      }
      final left = waiting.value;
      if (left != null) {
        state = TrialReached(
          run,
          remaining: left,
          answeredAt: _now(),
          notice: _notConfirmed,
        );
        return;
      }
      final read = await _probe(run.newHost, (api) => _readBack(api, run));
      if (!ref.mounted) return;
      if (!read.reached) {
        state = TrialReturning(run, since: _now());
        _lastProbe = null;
        return;
      }
      await _judge(run, read.value!);
    } finally {
      _busy = false;
    }
  }

  /// Undoes the trial now (frame D's `Go back now`): TrueNAS goes back to the
  /// old settings, and Cupola returns to the old host.
  Future<void> goBackNow() async {
    final current = state;
    if (current is! TrialReached || _busy) return;
    final run = current.run;
    _busy = true;
    try {
      final result = await _probe(
        run.newHost,
        (api) => api.rollbackInterfaces(),
      );
      if (!ref.mounted) return;
      state = result.reached
          ? TrialReturning(run, since: _now())
          : TrialNotReached(run);
      _lastProbe = null;
    } finally {
      _busy = false;
    }
  }

  /// Moves the other services named in [ids] to the new host of the trial, and
  /// closes the sheet. Each keeps its port, scheme and pin.
  Future<void> moveOthers(List<String> ids) async {
    final current = state;
    if (current is! TrialKept) return;
    final host = current.run.newHost;
    final oldHost = current.run.oldHost;
    final notifier = ref.read(settingsProvider.notifier);
    await notifier.update((settings) {
      var next = settings;
      for (final id in ids) {
        final prior = next.instanceById(id);
        if (prior == null) continue;
        next = _relocated(next, prior, host);
      }
      return next;
    });
    if (ref.mounted) {
      final count = ids.length;
      state = TrialIdle(
        notice: count == 0 || oldHost == host
            ? null
            : 'Moved ${count == 1 ? '1 service' : '$count services'} to $host.',
      );
    }
  }

  /// Not now: the sheet closes, the other services stay where they are.
  void skipOthers() {
    if (state is TrialKept) state = const TrialIdle();
  }

  Future<void> _move(String id, String host) async {
    final notifier = ref.read(settingsProvider.notifier);
    await notifier.update((settings) {
      final prior = settings.instanceById(id);
      if (prior == null) return settings;
      return _relocated(settings, prior, host);
    });
  }

  /// [prior] with its home address on [host]: the one path that moves an
  /// address, as the connection editor does it. Its pin moves with it, and a
  /// pin the old address no longer needs is forgotten.
  SettingsModel _relocated(
    SettingsModel settings,
    ServiceInstance prior,
    String host,
  ) {
    final newUrl = movedUrl(prior.url, host);
    final pin = settings.pinForUrl(prior.url);
    var next = settings.copyWithInstance(prior.atAddress(newUrl));
    if (pin != null) {
      next = next.copyWithTrustedCertificate(url: newUrl, fingerprint: pin);
    }
    return next.copyWithoutUnusedCertificatesOf(prior);
  }
}
