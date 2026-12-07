import 'package:flutter/foundation.dart';

/// A `.torrent` file the user picked, read into memory.
///
/// The file picker's own type stays at the picker: the add sheet keeps this
/// value, so a plugin's type never reaches the app's state.
@immutable
class PickedTorrentFile {
  const PickedTorrentFile({required this.name, required this.bytes});

  /// The file name, including the extension.
  final String name;

  /// The file's content.
  final Uint8List bytes;
}
