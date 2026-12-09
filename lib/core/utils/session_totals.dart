/// The two readings both torrent clients put in their Session region: what the
/// current run of the daemon has moved, and the ratio between the two.
///
/// Here rather than beside either Overview because the words and the figures
/// have to be the same on both: qBittorrent and Transmission answer the same
/// question in different fields (`dl_info_data` / `current-stats.
/// downloadedBytes`), and two copies of this rule had already started to
/// differ in wording on the two pages.
library;

import 'package:cupola/core/utils/byte_format.dart';

/// A session byte counter, where `0` is an answer.
///
/// **Not qBittorrent's `formatSize`.** That helper is the *torrent-size*
/// sentinel wrapper: `bytes <= 0 ? '—'`, and it is right there, because a
/// magnet with no metadata reports size `0` and "zero bytes" is not a size any
/// torrent has. These are counters: a daemon restarted ten minutes ago that
/// has not moved anything reports `0` and means it. Rendering that as `—` would
/// say the read had not answered while five rows beside it prove it did.
///
/// Negatives are folded to zero defensively; no version of either client is
/// known to send one on these fields, and a counter that went backwards is
/// still not an em dash.
String sessionBytesLabel(int bytes) => formatBytes(bytes < 0 ? 0 : bytes);

/// `1.83`, or `—` when the ratio is not a number yet.
///
/// Undefined rather than zero when nothing has been downloaded this session:
/// dividing by zero gives `Infinity`, and rounding it to `0.00` would claim a
/// session that has uploaded 8 TB gave nothing back. `—` is the honest answer
/// to "what is x over nothing".
String sessionRatioLabel({required int downloaded, required int uploaded}) {
  if (downloaded <= 0) return '—';
  return (uploaded / downloaded).toStringAsFixed(2);
}
