/// The words a container's own page is drawn with.
///
/// Pure functions, so the sentences are tested without a widget. Sizes go
/// through the shared byte ladder in `byte_format.dart`; a port is a machine
/// figure and stays one, never a number this file rounds.
library;

import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';

/// The host side of a published port (`8080`), or null when the container
/// publishes nothing.
String? unraidPortHostWord(UnraidContainerPort port) {
  final host = port.publicPort;
  return host == null ? null : '$host';
}

/// The container side and the protocol (`80 · TCP`), or null when Unraid sent
/// neither.
///
/// The two halves a page draws around [unraidPortHostWord] are what TrueNAS's
/// container page shows, so a port reads the same on both servers: host, an
/// arrow, container, protocol.
String? unraidPortContainerWord(UnraidContainerPort port) {
  final container = port.privatePort;
  final parts = [
    if (container != null) '$container',
    if (port.protocol.isNotEmpty) port.protocol,
  ];
  return parts.isEmpty ? null : parts.join(dotSeparator);
}

/// The container's filesystem size (`sizeRootFs`), or null when Unraid sent
/// none: a size nobody sent is not zero bytes.
String? unraidContainerSizeWord(int? bytes) =>
    bytes == null ? null : formatBytes(bytes);
