import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/readarr/data/readarr_service.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';

import '../../test_helpers/fake_api_client.dart';

/// A download an \*arr ties to no title of its library waits for a person, and
/// its queue leaves it out unless it is asked for, each by its own word.
void main() {
  for (final (name, service, word)
      in <(String, ArrActivityMixin Function(ApiClient), String)>[
        ('Radarr', RadarrService.new, 'includeUnknownMovieItems'),
        ('Sonarr', SonarrService.new, 'includeUnknownSeriesItems'),
        ('Lidarr', LidarrService.new, 'includeUnknownArtistItems'),
        ('Readarr', ReadarrService.new, 'includeUnknownAuthorItems'),
      ]) {
    test('$name is asked for the downloads it ties to nothing', () async {
      final client = FakeApiClient()..getResponseData = {'records': <Object>[]};
      await service(client).getQueuePage();
      expect(client.lastGetQueryParameters, containsPair(word, true));
    });
  }
}
