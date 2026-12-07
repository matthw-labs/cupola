import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/demo/world/artwork.dart';
import 'package:cupola/demo/world/fakes/media_fakes.dart';
import 'package:cupola/features/jellyfin/domain/models/jellyfin_item_mapper.dart';
import 'package:cupola/features/plex/domain/models/plex_item_mapper.dart';
import 'package:cupola/features/stream/domain/models/stream_item.dart';

import '../test_helpers/profiles/profiles.dart';

/// The media servers of the demo carry the demo's pictures: a resume item of
/// Jellyfin, Emby and Plex names a poster that its server then answers with
/// bytes. The item is read off the fake server and mapped by the app's own
/// mappers (Emby's items map through the Jellyfin mapper), so the paths are
/// the ones the app would draw. A world that never preloaded names none.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(WorldArtwork.forget);

  Future<(int, List<int>)> get(String url, String key) async {
    final client = HttpClient();
    addTearDown(client.close);
    final request = await client.getUrl(Uri.parse(url));
    request.headers
      ..set('X-Emby-Token', key)
      ..set('X-Plex-Token', key);
    final response = await request.close();
    final bytes = await response.fold<List<int>>([], (a, b) => a..addAll(b));
    return (response.statusCode, bytes);
  }

  Future<Map<String, dynamic>> json(String url, String id) async {
    final (status, bytes) = await get(url, worldKey(id));
    expect(status, 200, reason: url);
    return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  }

  /// The first resume item of a Jellyfin or an Emby server, as the app maps it.
  Future<StreamItem> jellyfinOrEmby(String url, String id) async {
    final body = await json(url, id);
    final items = (body['Items'] as List).cast<Map<String, dynamic>>();
    return jellyfinStreamItemFromJson(items.first);
  }

  /// The first Continue watching item of a Plex server, as the app maps it.
  Future<StreamItem> plex(String url, String id) async {
    final body = await json(url, id);
    final container = body['MediaContainer'] as Map<String, dynamic>;
    final hub = (container['Hub'] as List).first as Map<String, dynamic>;
    final metadata = (hub['Metadata'] as List).first as Map<String, dynamic>;
    return plexItemFromJson(metadata)!;
  }

  final cases = [
    (
      'jellyfin',
      Profiles.p1,
      () => jellyfinOrEmby(
        '${WorldHosts.jellyfin}/UserItems/Resume?limit=3',
        WorldIds.jellyfin,
      ),
      WorldHosts.jellyfin,
      WorldIds.jellyfin,
    ),
    (
      'emby',
      Profiles.p1.withConnection(WorldConnections.emby),
      () => jellyfinOrEmby(
        '${WorldHosts.emby}/emby/Users/${EmbyFake.operatorId}/Items/Resume'
        '?limit=3',
        WorldIds.emby,
      ),
      WorldHosts.emby,
      WorldIds.emby,
    ),
    (
      'plex',
      Profiles.p1.withConnection(WorldConnections.plex),
      () => plex(
        '${WorldHosts.plex}/hubs/continueWatching?count=3',
        WorldIds.plex,
      ),
      WorldHosts.plex,
      WorldIds.plex,
    ),
  ];

  for (final (name, profile, read, host, id) in cases) {
    test('a $name resume item names a poster the server answers with bytes, '
        'once the pictures are preloaded', () async {
      await WorldArtwork.preload(rootBundle);
      final harness = await ProfileHarness.start(profile);
      harness.network.live();

      final item = await read();
      expect(item.posterPath, isNotNull, reason: name);
      final (status, bytes) = await get(
        '$host${item.posterPath}',
        worldKey(id),
      );
      expect(status, 200, reason: name);
      expect(bytes.take(2), [0xFF, 0xD8], reason: 'a JPEG');
      expect(harness.network.unanswered, isEmpty, reason: name);
    });

    test('a $name resume item names no poster when the pictures were never '
        'preloaded', () async {
      final harness = await ProfileHarness.start(profile);
      harness.network.live();

      final item = await read();
      expect(item.posterPath, isNull, reason: name);
      expect(item.backdropPath, isNull, reason: name);
    });
  }
}
