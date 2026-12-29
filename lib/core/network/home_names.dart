import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show TextEditingController;

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/local_network_target.dart';
import 'package:cupola/core/utils/url_utils.dart';

/// The names on a real domain that lead to the home network: split-horizon
/// DNS, where `radarr.example.com` is 192.168.1.10 at home and something else,
/// or nothing, anywhere else (issue 22).
///
/// The name alone cannot say so ([localNetworkHostVerdict] answers null), and
/// a new address takes `http://` only on the home network, so a field that
/// judged by the name refused a setup that never leaves the house. Asking DNS
/// settles it, and settles it **for now**: from another network the same name
/// can lead outside, with the key in the clear. So there are two answers here:
///
///  * a name that DNS was **seen** to lead home ([look]) is one the address
///    fields take over `http://`, through `UrlUtils.cleartextWarning`;
///  * a name an address was **saved** with on that answer is **held** ([hold]):
///    every plain http connection to it is checked where it lands, before a
///    byte is sent, and closed when that is not home ([openHttpConnection]).
///
/// What was seen lives in memory. What is held is kept by the settings, or a
/// start away from home would not know to check. An `http://` address saved
/// before the fields refused any is not held, and goes on as it did.
abstract final class HomeNames {
  static final Set<String> _seen = {};
  static Set<String> _held = const {};
  static final Map<String, Future<void>> _looking = {};
  static final ValueNotifier<int> _changes = ValueNotifier(0);

  /// Told when a name starts or stops leading home, for a field to redraw.
  static Listenable get changes => _changes;

  /// How a name is resolved. A test answers without a resolver.
  @visibleForTesting
  static HostLookup lookup = InternetAddress.lookup;

  /// Whether an address field may take `http://` for [host]: it was seen to
  /// lead home, or it is held, so a connection to it can go nowhere else.
  static bool allowsHttp(String host) {
    final name = host.toLowerCase();
    return _seen.contains(name) || _held.contains(name);
  }

  /// Whether a plain http connection to [uri] is checked where it lands.
  static bool isGuarded(Uri uri) =>
      isUndecided(uri) && _held.contains(uri.host.toLowerCase());

  /// The names to hold from now on, the settings' own list.
  static void hold(Iterable<String> names) =>
      _held = Set.unmodifiable(names.map((name) => name.toLowerCase()));

  /// The names to hold once [addresses] are the saved ones: those held
  /// already that an address still uses, and those [added] with a name that
  /// leads home.
  static Set<String> namesToHold({
    required Iterable<String> addresses,
    required Iterable<String> added,
  }) => {
    for (final address in addresses)
      if (_hostToLookUp(address) case final host? when _held.contains(host))
        host,
    for (final address in added)
      if (_hostToLookUp(address) case final host? when _seen.contains(host))
        host,
  };

  /// Whether [rawUrl] is an `http://` address only a lookup can judge.
  static bool needsLook(String rawUrl) => _hostToLookUp(rawUrl) != null;

  /// Looks up the host of [rawUrl] when only that can judge it, and keeps the
  /// answer. Does nothing for any other address. Never throws: a name that
  /// does not resolve does not lead home.
  static Future<void> look(String rawUrl) {
    final host = _hostToLookUp(rawUrl);
    if (host == null) return Future.value();
    return _looking[host] ??= _look(host).whenComplete(() {
      // A block, not an arrow: the removed future must not be awaited here.
      _looking.remove(host);
    });
  }

  static Future<void> _look(String host) async {
    final home = await leadsHomeNow(host);
    if (home ? _seen.add(host) : _seen.remove(host)) _changes.value++;
  }

  /// Asks DNS whether [host] leads to the home network and nowhere else: one
  /// address outside is enough for a connection to go there.
  static Future<bool> leadsHomeNow(String host) async {
    try {
      final addresses = await lookup(
        host,
      ).timeout(const Duration(milliseconds: 1500));
      return addresses.isNotEmpty && addresses.every(isHome);
    } catch (_) {
      return false;
    }
  }

  /// Whether plain http to [address] stays off the internet: this device, the
  /// local network, or a tailnet, which encrypts it.
  static bool isHome(InternetAddress address) =>
      address.isLoopback ||
      addressIsOnLocalNetwork(address) ||
      UrlUtils.isTailnetHost(address.address);

  static String? _hostToLookUp(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    return uri != null && isUndecided(uri) ? uri.host.toLowerCase() : null;
  }

  /// Whether [uri] is plain http to a name that does not say where it leads.
  static bool isUndecided(Uri uri) =>
      uri.isScheme('http') &&
      uri.host.contains('.') &&
      localNetworkHostVerdict(uri.host) == null &&
      !UrlUtils.isTailnetHost(uri.host);

  /// Test-only: this is process-wide state, not scoped to a container.
  @visibleForTesting
  static void reset({HostLookup lookup = InternetAddress.lookup}) {
    _seen.clear();
    _held = const {};
    _looking.clear();
    HomeNames.lookup = lookup;
  }
}

/// Keeps [HomeNames] asked about the addresses being typed in [fields]: at
/// once for what they open with, then when the typing pauses.
///
/// Owned by the widget that draws the fields, which redraws on
/// [HomeNames.changes] and waits for [settle] before it judges an address.
class HomeNamesTyped {
  HomeNamesTyped(this.fields) {
    for (final field in fields) {
      field.addListener(_typed);
    }
    unawaited(settle());
  }

  final List<TextEditingController> fields;
  Timer? _pause;
  Set<String> _asked = const {};

  Set<String> get _addresses => {
    for (final field in fields)
      if (HomeNames.needsLook(field.text)) field.text.trim(),
  };

  // A controller also notifies for the caret alone.
  void _typed() {
    final addresses = _addresses;
    if (setEquals(addresses, _asked)) return;
    _asked = addresses;
    _pause?.cancel();
    if (addresses.isEmpty) return;
    _pause = Timer(const Duration(milliseconds: 400), settle);
  }

  /// Whether an address as it stands is one only DNS can judge.
  bool get needsLook => _addresses.isNotEmpty;

  /// Asks about every address as it stands, and ends when all are answered.
  Future<void> settle() {
    _pause?.cancel();
    _asked = _addresses;
    return Future.wait(_asked.map(HomeNames.look));
  }

  void dispose() {
    _pause?.cancel();
    for (final field in fields) {
      field.removeListener(_typed);
    }
  }
}

/// A plain http connection to a name that led off the home network, closed
/// before anything was sent on it.
///
/// Away from home this is the ordinary case, the name's public answer, so it
/// reads as every address that works only at home does
/// ([ServiceFailureReason.onlyAtHome]). A [SocketException], because no
/// connection was made that anything could use: a connection with an address
/// away moves to it, as when the one at home does not answer.
class NameLedOutside extends SocketException implements HasFailureReason {
  NameLedOutside(String host)
    : super('$host leads off the home network, and http:// stays on it');

  @override
  ServiceFailureReason get reason => ServiceFailureReason.onlyAtHome;
}

/// Opens the plain http connection `dart:io` would open for [uri], and lets
/// only one that stays home through when the name is held
/// ([HomeNames.isGuarded]).
///
/// Judged by the address the socket landed on, not by a lookup before it, so
/// there is no second answer to slip in between. Behind a proxy the socket
/// lands on the proxy, and the name is looked up instead.
Future<ConnectionTask<Socket>> openHttpConnection(
  Uri uri,
  String? proxyHost,
  int? proxyPort,
) async {
  final guarded = HomeNames.isGuarded(uri);
  if (proxyHost != null) {
    if (guarded && !await HomeNames.leadsHomeNow(uri.host)) {
      throw NameLedOutside(uri.host);
    }
    return Socket.startConnect(proxyHost, proxyPort ?? uri.port);
  }
  final task = await Socket.startConnect(uri.host, uri.port);
  if (!guarded) return task;
  return ConnectionTask.fromSocket(
    task.socket.then((socket) {
      if (HomeNames.isHome(socket.remoteAddress)) return socket;
      socket.destroy();
      throw NameLedOutside(uri.host);
    }),
    task.cancel,
  );
}
