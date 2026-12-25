/// What the four managers share because Docker is underneath: the container
/// list entry, and the log as the Docker API frames it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';

/// The label a Swarm stack puts on its containers, where Compose puts
/// [composeProjectLabel].
const String _swarmStackLabel = 'com.docker.stack.namespace';

/// Reads one entry of a container list: Docker's own (`Id`, `Names`, `State`),
/// which Portainer passes through, or the lower-cased copies Dockhand, Arcane
/// and Komodo make of it.
///
/// Null for an entry with no id: nothing could be asked of it.
ManagedContainer? containerFromWire(
  Map<String, dynamic> json, {
  bool Function(String image)? isManager,
}) {
  final id = stringOrNull(json['Id'] ?? json['id']);
  if (id == null) return null;
  final names = json['Names'] ?? json['names'];
  final name =
      stringOrNull(json['name']) ??
      (names is List && names.isNotEmpty ? stringOrNull(names.first) : null) ??
      _shortId(id);
  final labels = json['Labels'] ?? json['labels'];
  final health = json['Health'] ?? json['health'];
  final image = stringOrNull(json['Image'] ?? json['image']) ?? '';
  final update = json['updateInfo'];
  return ManagedContainer.fromDocker(
    id: id,
    name: name,
    state: stringOrNull(json['State'] ?? json['state']) ?? '',
    status: stringOrNull(json['Status'] ?? json['status']) ?? '',
    health: stringOrNull(health is Map ? health['Status'] : health),
    image: image,
    project:
        stringOrNull(json['compose_project']) ??
        dockerLabel(labels, composeProjectLabel) ??
        dockerLabel(labels, _swarmStackLabel),
    composeService: dockerLabel(labels, composeServiceLabel),
    ports: ContainerPort.listFrom(json['Ports'] ?? json['ports']),
    updateAvailable:
        json['updateAvailable'] == true ||
        (update is Map && update['hasUpdate'] == true),
    isManagerItself:
        json['ownContainer'] == true || (isManager?.call(image) ?? false),
  );
}

/// Docker's own short form of an id.
String _shortId(String id) => id.length <= 12 ? id : id.substring(0, 12);

/// Splits a log that arrived as text, one entry a line. The last line is empty
/// when the text ends in a newline, and is dropped.
List<LogLine> logLinesOf(String text) {
  final lines = const LineSplitter().convert(text);
  return [for (final line in lines) LogLine.stamped(line)];
}

/// A log whose two streams came one after the other, back in the order they
/// were written, which their times say. Lines of the same instant keep the
/// order they came in, and one with no time stays after the line above it.
List<LogLine> inWrittenOrder(List<LogLine> lines) {
  DateTime? last;
  final timed = [
    for (final (index, line) in lines.indexed)
      (index: index, at: last = line.timestamp ?? last, line: line),
  ];
  timed.sort((a, b) {
    final (first, second) = (a.at, b.at);
    if (first == null || second == null) {
      return first == second ? a.index - b.index : (first == null ? -1 : 1);
    }
    final order = first.compareTo(second);
    return order != 0 ? order : a.index - b.index;
  });
  return [for (final entry in timed) entry.line];
}

/// Reads a log as Docker's API sends it: frames of an eight-byte header (the
/// stream, three zeros, the length of what follows) and then the text, with
/// stdout and stderr interleaved in the order they were written.
///
/// A container with a terminal attached (`tty: true`) has no frames at all,
/// and its log is plain text. The two cannot be told apart from the outside, so
/// the first header is checked: a stream number of 0 to 2 and three zeros,
/// which no line of text starts with.
List<LogLine> logLinesOfFrames(List<int> bytes) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  if (!_isFrameHeader(data, 0)) {
    return logLinesOf(utf8.decode(data, allowMalformed: true));
  }
  final view = ByteData.sublistView(data);
  final text = BytesBuilder(copy: false);
  var at = 0;
  while (at + 8 <= data.length) {
    final length = view.getUint32(at + 4);
    final end = at + 8 + length;
    text.add(
      Uint8List.sublistView(
        data,
        at + 8,
        end > data.length ? data.length : end,
      ),
    );
    at = end;
  }
  return logLinesOf(utf8.decode(text.takeBytes(), allowMalformed: true));
}

bool _isFrameHeader(Uint8List data, int at) =>
    data.length >= at + 8 &&
    data[at] <= 2 &&
    data[at + 1] == 0 &&
    data[at + 2] == 0 &&
    data[at + 3] == 0;
