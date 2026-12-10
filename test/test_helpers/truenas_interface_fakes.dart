import 'dart:async';

import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';

/// The fakes of the interface trial: a TrueNAS on the wire (the main client
/// and the probes that reach it at any address), driven by a clock the test
/// moves. Offline and deterministic: nothing here opens a socket.

/// The interface the trial tests change: enp3s0 with its address and IPv6, as
/// TrueNAS holds it before a trial.
const trialInterfaceJson = <String, Object?>{
  'name': 'enp3s0',
  'type': 'PHYSICAL',
  'ipv4_dhcp': false,
  'ipv6_auto': false,
  'mtu': 1500,
  'aliases': [
    {'type': 'INET', 'address': '192.168.1.10', 'netmask': 24},
    {'type': 'INET6', 'address': 'fe80::10', 'netmask': 64},
  ],
  'state': {
    'link_state': 'LINK_STATE_UP',
    'aliases': [
      {'type': 'INET', 'address': '192.168.1.10', 'netmask': 24},
      {'type': 'INET6', 'address': 'fe80::10', 'netmask': 64},
    ],
  },
};

/// The clock the trial counts with. Moved by the test, never by the wall.
class TrialClock {
  DateTime now = DateTime(2026, 12, 9, 10);
  void advance(int seconds) => now = now.add(Duration(seconds: seconds));
}

/// What TrueNAS does on the wire, shared by the main client and the probes:
/// the hosts that reach it now, the interface's configuration, the trial's
/// countdown, and whether a change is staged. A host in [blocked] refuses
/// Cupola although TrueNAS is there.
class TrialDevice {
  TrialDevice(this.clock, {required this.oldHost, Set<String>? live})
    : live = live ?? {oldHost};

  final TrialClock clock;
  final String oldHost;
  Set<String> live;
  final Set<String> blocked = {};

  /// A name answers whatever address it resolves to; it does not move with
  /// the trial.
  final Set<String> names = {};
  final List<String> probed = [];
  DateTime? revertAt;
  bool pending = false;

  /// The configuration TrueNAS runs now, and the one it goes back to.
  Map<String, Object?> config = _staticConfig('192.168.1.10', 24);
  final Map<String, Object?> _old = _staticConfig('192.168.1.10', 24);

  /// Replies the device loses, consumed once: `true` when the call still took
  /// effect (the reply is what was lost), `false` when it did not.
  final Map<String, bool> lost = {};

  static Map<String, Object?> _staticConfig(String address, int prefix) => {
    'ipv4_dhcp': false,
    'aliases': [
      {'type': 'INET', 'address': address, 'netmask': prefix},
      {'type': 'INET6', 'address': 'fe80::10', 'netmask': 64},
    ],
  };

  /// The interface as `interface.query` answers it now.
  Map<String, Object?> interfaceJson() => {
    'name': 'enp3s0',
    'type': 'PHYSICAL',
    'ipv4_dhcp': config['ipv4_dhcp'],
    'ipv6_auto': false,
    'mtu': 1500,
    'aliases': config['aliases'],
    // The live state carries what is configured, as TrueNAS reports it.
    'state': {'link_state': 'LINK_STATE_UP', 'aliases': config['aliases']},
  };

  /// TrueNAS goes back by itself once its countdown has run out.
  void expire() {
    final at = revertAt;
    if (at != null && !clock.now.isBefore(at)) {
      live = {oldHost};
      config = Map.of(_old);
      revertAt = null;
      pending = false;
    }
  }

  int? waitingSeconds() {
    expire();
    return revertAt?.difference(clock.now).inSeconds;
  }

  void commit(String host, {Map<String, Object?>? config}) {
    live = {host};
    if (config != null) this.config = config;
    revertAt = clock.now.add(const Duration(seconds: trueNasTrialSeconds));
    pending = true;
  }

  /// Keeps the trial: the countdown is cleared, the configuration stays.
  void checkin() {
    revertAt = null;
    pending = false;
  }

  void rollback() {
    live = {oldHost};
    config = Map.of(_old);
    revertAt = null;
    pending = false;
  }
}

/// The main client: the TrueNAS the connection reaches at home. Records every
/// method, and the arguments of the ones the tests read back.
class TrialMainClient extends TrueNasWsClient {
  TrialMainClient(
    this.device, {
    required this.version,
    this.removed = const [],
    this.gatewayKnown = true,
    this.updateGate,
  }) : super(baseUrl: 'https://192.168.1.10', apiKey: 'k');

  /// Held open until the test completes it: a start in flight, on purpose.
  final Completer<void>? updateGate;

  final TrialDevice device;
  final String version;
  final List<String> removed;

  /// False: TrueNAS holds no gateway at all, so a 25.10 save has none to keep.
  final bool gatewayKnown;
  final List<String> calls = [];
  final Map<String, Object> failures = {};
  final Map<String, Object?> saved = {};
  String? stagedHost;
  Map<String, Object?>? _staged;

  static const _gateway = {
    'hostname': 'nas',
    'domain': 'local',
    'ipv4gateway': '192.168.1.1',
    'nameserver1': '192.168.1.1',
    'nameserver2': '',
    'nameserver3': '',
    'state': {
      'ipv4gateway': '192.168.1.1',
      'nameserver1': '192.168.1.1',
      'nameserver2': '',
      'nameserver3': '',
    },
  };

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    device.expire();
    calls.add(method);
    final failure = failures[method];
    if (failure != null) throw failure;
    switch (method) {
      case 'system.version':
        return version;
      case 'interface.query':
        return [device.interfaceJson()];
      case 'network.configuration.config':
        if (gatewayKnown) return _gateway;
        return {
          ..._gateway,
          'ipv4gateway': '',
          'state': {..._gateway['state'] as Map, 'ipv4gateway': ''},
        };
      case 'interface.update':
        if (updateGate != null) await updateGate!.future;
        final data = params[1] as Map;
        final aliases = data['aliases'] as List;
        final first = aliases.cast<Map>().firstWhere(
          (a) => a['type'] == 'INET',
          orElse: () => const {},
        );
        _staged = {'ipv4_dhcp': data['ipv4_dhcp'], 'aliases': aliases};
        stagedHost = data['ipv4_dhcp'] == true
            ? device.oldHost
            : first['address'] as String?;
        return null;
      case 'interface.network_config_to_be_removed':
        return removed;
      case 'interface.save_network_config':
        saved.addAll(params.first as Map<String, Object?>);
        return null;
      case 'interface.commit':
        device.commit(
          stagedHost ?? device.oldHost,
          config: _staged ?? device.config,
        );
        return null;
      case 'interface.has_pending_changes':
        return device.pending;
      case 'interface.rollback':
        device.rollback();
        return null;
    }
    throw StateError('unexpected main call $method');
  }
}

/// One probe: a fresh client for an address, which answers only while the
/// address is live on the device.
class TrialProbe extends TrueNasWsClient {
  TrialProbe(this.device, String url, String apiKey)
    : super(baseUrl: url, apiKey: apiKey);

  final TrialDevice device;

  String get _host => Uri.parse(baseUrl).host;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    device.expire();
    device.probed.add(_host);
    final reachable =
        device.live.contains(_host) || device.names.contains(_host);
    if (!reachable || device.blocked.contains(_host)) {
      throw StateError('no route to $_host');
    }
    final landed = device.lost.remove(method);
    if (landed == null) return _answer(method);
    // The reply is lost: the call took effect only when it landed.
    if (landed) _answer(method);
    throw TimeoutException('reply lost', const Duration(seconds: 5));
  }

  dynamic _answer(String method) {
    switch (method) {
      case 'interface.checkin_waiting':
        return device.waitingSeconds();
      case 'interface.checkin':
        device.checkin();
        return null;
      case 'interface.rollback':
        device.rollback();
        return null;
      case 'interface.has_pending_changes':
        return device.pending;
      case 'interface.query':
        return [device.interfaceJson()];
    }
    throw StateError('unexpected probe call $method');
  }

  @override
  Future<void> close() async {}
}
