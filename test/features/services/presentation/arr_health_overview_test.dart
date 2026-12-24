/// The Overview of an \*arr and Home read the same health checks: one failing
/// used to be "Radarr needs you" on Home and "Nothing needs you" on Radarr's
/// own Overview.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/utils/arr_overview.dart';
import 'package:cupola/features/movies/presentation/radarr_overview_provider.dart';
import 'package:cupola/features/music/presentation/lidarr_overview_provider.dart';
import 'package:cupola/features/readarr/presentation/readarr_overview_provider.dart';
import 'package:cupola/features/series/presentation/sonarr_overview_provider.dart';
import 'package:cupola/features/services/domain/attention_door.dart';

import '../../../test_helpers/profiles/profiles.dart';

final _overviews =
    <
      (
        String name,
        String id,
        String path,
        ProviderListenable<Future<List<ArrAttentionItem<ArrAttentionKind>>>>,
      )
    >[
      (
        'Radarr',
        WorldIds.radarr,
        '/api/v3/health',
        radarrNeedsAttentionProvider.future,
      ),
      (
        'Sonarr',
        WorldIds.sonarr,
        '/api/v3/health',
        sonarrNeedsAttentionProvider.future,
      ),
      (
        'Lidarr',
        WorldIds.lidarr,
        '/api/v1/health',
        lidarrNeedsAttentionProvider.future,
      ),
      (
        'Readarr',
        'readarr',
        '/api/v1/health',
        readarrNeedsAttentionProvider.future,
      ),
    ];

Future<ProviderContainer> _container(
  String id,
  String path,
  NetworkReply reply,
) async {
  final harness = await ProfileHarness.start(
    ConfigProfile(
      id: 'T-arrs',
      title: 'The four arrs',
      summary: 'Each answering.',
      cases: const {},
      connections: [
        WorldConnections.radarr,
        WorldConnections.sonarr,
        WorldConnections.lidarr,
        WorldConnections.readarr,
      ],
    ),
  );
  harness.network.on(id, 'GET', path, (_) => reply);
  return harness.container();
}

void main() {
  for (final (name, id, path, needsYou) in _overviews) {
    test('$name: a check at the error level is the first fault of its '
        'Overview, and a warning is not one', () async {
      final container = await _container(
        id,
        path,
        NetworkReply.json([
          {
            'source': 'IndexerRssCheck',
            'type': 'error',
            'message': 'No indexers available with RSS sync enabled',
          },
          {
            'source': 'SomethingNew',
            'type': 'error',
            'message': 'A check the app has no words for',
          },
          {
            'source': 'UpdateCheck',
            'type': 'warning',
            'message': 'New update is available',
          },
        ]),
      );
      final sub = container.listen(needsYou, (_, _) {});
      addTearDown(sub.close);

      final items = await container.read(needsYou);
      final [known, unknown] = items.take(2).toList();
      expect(known.headline, 'No indexer is watching for new releases');
      expect(known.detail, 'No indexers available with RSS sync enabled');
      expect(known.tone, StatusTone.warning);
      expect(
        known.door,
        AttentionDoor.browser(
          instanceId: id,
          path: '/system/status',
          hint: 'opens $name in the browser',
        ),
      );
      // Its own words are the headline, and are not said twice.
      expect(unknown.headline, 'A check the app has no words for');
      expect(unknown.detail, isEmpty);
      expect(
        items.map((item) => item.headline),
        isNot(contains(contains('New update'))),
      );
    });

    test('$name: health checks that could not be read are not "nothing"', () {
      return expectLater(() async {
        final container = await _container(
          id,
          path,
          NetworkReply.json({'message': 'boom'}, status: 500),
        );
        final sub = container.listen(needsYou, (_, _) {}, onError: (_, _) {});
        addTearDown(sub.close);
        await container.read(needsYou);
      }(), throwsA(anything));
    });
  }
}
