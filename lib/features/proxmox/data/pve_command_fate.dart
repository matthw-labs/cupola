import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';

/// How far a command sent to a machine had gone when it failed.
enum PveCommandFate {
  /// It never ran: sending it again is safe.
  notRun,

  /// Nothing says whether it ran.
  unknown,

  /// It ran, and only how it ended is missing.
  started,
}

/// A command the machine took on as [pid], whose end could not be read.
class PveCommandUnfollowed implements Exception {
  const PveCommandUnfollowed(this.pid, this.cause);

  final int pid;
  final Object cause;

  @override
  String toString() => 'PveCommandUnfollowed($pid, $cause)';
}

PveCommandFate pveCommandFate(Object error) => switch (error) {
  PveCommandUnfollowed() => PveCommandFate.started,
  PveRefused(:final message) when _tookTooLong(message) =>
    PveCommandFate.unknown,
  _ =>
    writeMayHaveLanded(error) ? PveCommandFate.unknown : PveCommandFate.notRun,
};

/// `VM 100 qga command 'guest-exec' failed - got timeout`: Proxmox answered,
/// and the machine it had passed the command to did not. A `guest-ping` is
/// only Proxmox looking for the agent first.
bool _tookTooLong(String message) {
  final match = RegExp(
    r"command '([^']+)' failed - got timeout",
  ).firstMatch(message);
  return match != null && match.group(1) != 'guest-ping';
}
