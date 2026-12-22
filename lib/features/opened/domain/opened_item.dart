import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:cupola/features/settings/domain/service_key.dart';

/// What a download the system opened Cupola with is for, and who takes it.
enum DownloadKind {
  torrent([ServiceKey.qbittorrent, ServiceKey.transmission, ServiceKey.deluge]),
  nzb([ServiceKey.sabnzbd, ServiceKey.nzbget]);

  const DownloadKind(this.clients);

  /// The download clients that can add it, in the registry's order. A new
  /// client goes here, and in `openAddForm`, which opens its form.
  final List<ServiceKey> clients;
}

/// Something the system opened Cupola with: a magnet link tapped in a
/// browser, or a `.torrent` or `.nzb` file opened from the files.
///
/// Everything here comes from outside the app, so nothing is added from it:
/// it only fills in an add form the user then confirms.
@immutable
sealed class OpenedItem {
  const OpenedItem();
}

/// One a download client can add.
sealed class OpenedDownload extends OpenedItem {
  const OpenedDownload();

  DownloadKind get kind;

  /// What it calls itself, or null when it does not say.
  String? get name;
}

/// A `magnet:` link for a torrent.
final class OpenedMagnet extends OpenedDownload {
  const OpenedMagnet({required this.link, this.name});

  /// The whole link, trackers included, as the client takes it.
  final String link;

  @override
  final String? name;

  @override
  DownloadKind get kind => DownloadKind.torrent;
}

/// A `.torrent` or an `.nzb`, read into memory.
final class OpenedFile extends OpenedDownload {
  const OpenedFile({
    required this.kind,
    required this.name,
    required this.bytes,
  });

  @override
  final DownloadKind kind;

  /// The file's name, always with the extension of its [kind]: SABnzbd reads
  /// what a file is from it.
  @override
  final String name;

  final Uint8List bytes;
}

/// One Cupola cannot add, and why.
final class OpenedRefusal extends OpenedItem {
  const OpenedRefusal(this.reason);

  final OpenedRefusalReason reason;
}

enum OpenedRefusalReason {
  /// A magnet link that carries no BitTorrent hash.
  notATorrentLink('This magnet link is not for a torrent.'),

  /// A file that is neither: often the sign-in page an indexer served in the
  /// download's place.
  notADownload('This is not a .torrent or .nzb file.'),

  tooLarge('This file is too large to add from here.'),

  unreadable('Could not read the file.');

  const OpenedRefusalReason(this.sentence);

  final String sentence;
}

/// The largest file read into memory. A `.torrent` is a few megabytes at
/// most, and an `.nzb` past this describes terabytes.
const openedFileLimit = 64 * 1024 * 1024;

const _magnet = 'magnet';

/// Whether [uri] is a link or a file for this feature and not a place in the
/// app: a magnet link, or a file as the system names it (`file:` on Apple's
/// systems, `content:` on Android).
bool isOpenedUri(Uri uri) =>
    uri.isScheme(_magnet) || uri.isScheme('file') || uri.isScheme('content');

/// Whether [uri] is a magnet link, which holds all there is to read.
bool isMagnetUri(Uri uri) => uri.isScheme(_magnet);

/// Reads a magnet link.
OpenedItem openedMagnet(Uri uri) {
  String? name;
  var forTorrent = false;
  // By hand rather than through `queryParameters`, which throws on the whole
  // link for one name that is not valid UTF-8.
  for (final part in uri.query.split('&')) {
    final equals = part.indexOf('=');
    if (equals < 0) continue;
    final key = part.substring(0, equals).toLowerCase();
    final value = _decoded(part.substring(equals + 1));
    if (value == null) continue;
    if (_exactTopic.hasMatch(key)) {
      forTorrent |= _torrentHash.hasMatch(value);
    } else if (key == 'dn') {
      name ??= _legible(value);
    }
  }
  return forTorrent
      ? OpenedMagnet(link: uri.toString(), name: name)
      : const OpenedRefusal(OpenedRefusalReason.notATorrentLink);
}

/// `xt`, or `xt.1` in a link that names several.
final _exactTopic = RegExp(r'^xt(\.\d+)?$');

/// A BitTorrent hash, version 1 or 2.
final _torrentHash = RegExp(r'^urn:(btih|btmh):.', caseSensitive: false);

String? _decoded(String raw) {
  try {
    return Uri.decodeQueryComponent(raw);
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// Reads a file's [bytes]. What it is comes from the bytes and never from
/// [name]: Android often hands over a file with neither its extension nor its
/// type.
OpenedItem openedFile({required String name, required Uint8List bytes}) {
  final DownloadKind kind;
  if (_isTorrent(bytes)) {
    kind = DownloadKind.torrent;
  } else if (_isNzb(bytes)) {
    kind = DownloadKind.nzb;
  } else {
    return const OpenedRefusal(OpenedRefusalReason.notADownload);
  }
  final extension = '.${kind.name}';
  final legible = _legible(name.split(RegExp(r'[/\\]')).last) ?? 'download';
  return OpenedFile(
    kind: kind,
    name: legible.toLowerCase().endsWith(extension)
        ? legible
        : '$legible$extension',
    bytes: bytes,
  );
}

/// A bencoded dictionary with an `info` key, which every `.torrent` is.
bool _isTorrent(Uint8List bytes) =>
    bytes.length > 2 &&
    bytes[0] == 0x64 && // d
    bytes[1] >= 0x30 && // the length of its first key
    bytes[1] <= 0x39 &&
    _holds(bytes, ascii.encode('4:info'));

/// XML whose root is `<nzb>`, which opens within its first lines.
bool _isNzb(Uint8List bytes) {
  final head = latin1.decode(
    Uint8List.sublistView(bytes, 0, bytes.length < 4096 ? bytes.length : 4096),
  );
  return RegExp(r'<nzb[\s>]', caseSensitive: false).hasMatch(head);
}

bool _holds(Uint8List bytes, List<int> wanted) {
  final last = bytes.length - wanted.length;
  for (var start = 0; start <= last; start++) {
    var at = 0;
    while (at < wanted.length && bytes[start + at] == wanted[at]) {
      at++;
    }
    if (at == wanted.length) return true;
  }
  return false;
}

/// [raw] as one line that shows what it says: a name comes from whoever made
/// the link, so line breaks and the marks that reverse the reading order
/// (`gpj.exe` read as `exe.jpg`) are taken out. Null when nothing is left.
String? _legible(String raw) {
  final line = raw
      .replaceAll(_unprintable, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return line.isEmpty ? null : line;
}

final _unprintable = RegExp(
  '[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2060-\u2069\ufeff]',
);
