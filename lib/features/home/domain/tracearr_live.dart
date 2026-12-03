/// The words of the Home's Tracearr Live module: how many streams, which ones
/// are shown first, and what one stream says of its viewer and its cost.
///
/// The rows are Tracearr's own stream list, not Now playing's merged one: a
/// transcode is first because it is the one costing the box something, and
/// everything else keeps the order Tracearr sent so a bitrate moving in place
/// does not reshuffle the list. Pure, so the order and the words are tested
/// without a widget.
library;

import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/utils/arr_activity_display.dart';
import 'package:cupola/core/utils/duration_format.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/features/tracearr/data/tracearr_live_reducer.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_playback.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_stream.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_present.dart';

/// How many streams the module draws before the way to Tracearr's Live.
const tracearrLiveRowLimit = 4;

/// `6 streams · 2 transcodes`: the count, and the ones costing the box
/// something. A quiet box says the count alone, never `0 transcodes`.
String tracearrLiveSummary(TracearrStreams data) => joinDisplayParts([
  countLabel(data.streams.length, 'stream'),
  if (data.summary.transcodes > 0)
    countLabel(data.summary.transcodes, 'transcode'),
]);

/// [streams] with the transcodes first and each group in the order it came.
///
/// A stable partition, not a sort: two direct plays keep the order Tracearr
/// sent on every poll, and the cost is one walk of the list.
List<TracearrStream> tracearrLiveOrdered(Iterable<TracearrStream> streams) {
  final transcodes = <TracearrStream>[];
  final rest = <TracearrStream>[];
  for (final stream in streams) {
    (stream.quality.isTranscode ? transcodes : rest).add(stream);
  }
  return [...transcodes, ...rest];
}

/// The initial on the row's disc: the first letter of who is watching.
String tracearrLiveInitial(TracearrStream stream) {
  final who = stream.person.name.trim();
  return who.isEmpty ? '?' : String.fromCharCode(who.runes.first).toUpperCase();
}

/// The device a stream plays on, as the sheet names it: the product first,
/// then the player, the device or the platform behind it. Empty when Tracearr
/// named none.
String tracearrLiveDeviceOf(TracearrStream stream) => joinDisplayParts([
  stream.device.product,
  stream.device.player ?? stream.device.device ?? stream.device.platform,
], distinct: true);

/// `Anna · Living Room TV`: who, and on which screen. A row that names nobody
/// says `Someone`, never a blank.
String tracearrLiveViewerLine(TracearrStream stream) => joinDisplayParts([
  tracearrPersonOf(stream.person),
  tracearrLiveDeviceOf(stream),
]);

/// How much is left, or null when Tracearr did not state the length. A zero
/// is a real end, not an unknown.
Duration? tracearrLiveRemaining(TracearrStream stream) {
  final total = stream.media.durationMs;
  if (total == null || total <= 0) return null;
  return Duration(milliseconds: (total - stream.progressMs).clamp(0, total));
}

/// `9 min left`, `Paused · 9 min left`, or `Paused` when the length is
/// unknown. Null when there is neither a pause nor a time to state, never an
/// empty string a caller would draw as a gap.
String? tracearrLiveTimeLeft(TracearrStream stream) {
  final remaining = tracearrLiveRemaining(stream);
  final line = joinDisplayParts([
    if (stream.isPaused) StateWord.paused.label,
    if (remaining != null) '${formatTimeSpan(remaining)} left',
  ]);
  return line.isEmpty ? null : line;
}

/// How the stream reaches the viewer: Tracearr's three words, or `Playing`
/// when the row states no decision at all.
String tracearrLiveMethodOf(TracearrStream stream) =>
    tracearrMethodWord(stream.quality) ?? 'Playing';

/// The output picture and the bitrate, when Tracearr stated them:
/// `1080p H.264 · 8 Mbps`.
///
/// The resolution is the stream's own output height, or the label Tracearr
/// states for the stream when the output block carries no height; the codec is
/// the output codec. They are one fact (`1080p H.264`), so they stay together
/// and the bitrate follows as its own. A side Tracearr did not describe is
/// absent, never a dash and never an empty part that would leave a separator
/// behind.
String? tracearrLiveQualityOf(TracearrQuality quality) {
  final output = quality.output;
  final height = output.height;
  final resolution = height != null && height > 0
      ? '${height}p'
      : quality.resolution?.trim();
  final codec = output.videoCodecDisplay ?? output.videoCodec;
  final picture = joinDisplayParts([resolution, codec], separator: ' ');
  final bitrate = quality.bitrate;
  final line = joinDisplayParts([
    if (picture.isNotEmpty) picture,
    if (bitrate != null) tracearrBitrateLabel(bitrate),
  ]);
  return line.isEmpty ? null : line;
}
