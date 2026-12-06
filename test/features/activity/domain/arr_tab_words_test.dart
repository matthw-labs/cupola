import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/activity/domain/arr_tab_words.dart';
import 'package:cupola/features/activity/domain/service_type.dart';

void main() {
  group('the empty state of a service tab', () {
    test('the queue names the service that is downloading', () {
      final words = arrTabEmptyWords(
        ArrTabView.queue,
        ServiceType.movies,
        service: 'Radarr',
      );

      expect(words.title, 'Nothing in the queue');
      expect(words.message, 'What Radarr is downloading shows up here.');
    });

    test('the history names what the service keeps', () {
      final words = arrTabEmptyWords(
        ArrTabView.history,
        ServiceType.series,
        service: 'Sonarr',
      );

      expect(words.title, 'No history yet');
      expect(
        words.message,
        'What Sonarr grabs, imports and removes is kept here.',
      );
    });

    test('missing for movies, episodes and albums', () {
      final movies = arrTabEmptyWords(
        ArrTabView.missing,
        ServiceType.movies,
        service: 'Radarr',
      );
      final series = arrTabEmptyWords(
        ArrTabView.missing,
        ServiceType.series,
        service: 'Sonarr',
      );
      final music = arrTabEmptyWords(
        ArrTabView.missing,
        ServiceType.music,
        service: 'Lidarr',
      );

      expect(movies.title, 'Nothing missing');
      expect(
        movies.message,
        'Every monitored movie that is out is in the library.',
      );
      expect(
        series.message,
        'Every monitored episode that has aired is in the library.',
      );
      expect(
        music.message,
        'Every monitored album that is out is in the library.',
      );
    });

    test('cutoff unmet for movies, episodes and albums', () {
      final movies = arrTabEmptyWords(
        ArrTabView.cutoff,
        ServiceType.movies,
        service: 'Radarr',
      );
      final series = arrTabEmptyWords(
        ArrTabView.cutoff,
        ServiceType.series,
        service: 'Sonarr',
      );
      final music = arrTabEmptyWords(
        ArrTabView.cutoff,
        ServiceType.music,
        service: 'Lidarr',
      );

      expect(movies.title, 'Everything meets its cutoff');
      expect(movies.message, 'No movie is waiting for a better copy.');
      expect(series.message, 'No episode is waiting for a better copy.');
      expect(music.message, 'No album is waiting for a better copy.');
    });
  });
}
