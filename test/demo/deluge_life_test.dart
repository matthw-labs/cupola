import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/presentation/deluge_provider.dart';

import '../test_helpers/profiles/profiles.dart';

/// The demo's Deluge takes a torrent, as its other clients do: a magnet link
/// opened with the demo used to end in `Deluge refused the torrent`.
void main() {
  test('the demo\'s Deluge takes a link and a file', () async {
    final harness = await ProfileHarness.start(
      Profiles.p1.withConnection(WorldConnections.deluge),
    );
    harness.network.live();
    final client = harness.container().read(delugeClientProvider);

    final link = await client.addTorrent(
      'magnet:?xt=urn:btih:c12fe1c06bba254a',
    );
    final file = await client.addTorrentFile(
      Uint8List.fromList('d4:infode'.codeUnits),
      label: 'linux',
    );

    expect(link.hash, isNotEmpty);
    expect(file.hash, isNotEmpty);
    expect(file.labelFailure, isNull);
  });
}
