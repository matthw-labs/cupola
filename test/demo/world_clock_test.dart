import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/arr_model_helpers.dart';
import 'package:cupola/demo/demo_session.dart';
import 'package:cupola/demo/world/profiles.dart';

/// What the world calls today stays today whatever the hour the demo opens
/// at: Sprite Fright, the Home's "Out on digital today", is out on digital on
/// the visitor's own day, just after midnight on the last day of a month too.
///
/// Every day is read the way the app reads it, as written: `YYYY-MM-DD` at the
/// front, never converted to another zone. A `.toLocal()` here would check a
/// reading nobody makes.
void main() {
  Future<Object?> get(String url, {String? key, String? bearer}) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      if (key != null) request.headers.set('x-api-key', key);
      if (bearer != null) {
        request.headers.set('Authorization', 'Bearer $bearer');
      }
      final response = await request.close();
      return jsonDecode(await response.transform(utf8.decoder).join());
    } finally {
      client.close();
    }
  }

  final spriteFright = WorldTitles.spriteFright;
  final cosmos = WorldTitles.cosmosLaundromat;
  final sintel = WorldTitles.sintel;

  for (final now in [
    DateTime(2026, 10, 31),
    DateTime(2026, 10, 31, 0, 25),
    DateTime(2026, 10, 31, 5, 59),
    DateTime(2026, 10, 31, 23, 40),
    DateTime(2026, 10, 30, 15),
  ]) {
    group('opened at $now', () {
      final today = DateTime(now.year, now.month, now.day);

      setUp(() {
        final network = ProfileNetwork(demoProfile, now: now)..live();
        addTearDown(network.install());
      });

      test(
        "Radarr's calendar has Sprite Fright out on digital today",
        () async {
          final calendar =
              (await get('${WorldHosts.radarr}/api/v3/calendar'))! as List;
          final movie = calendar.cast<Map<String, Object?>>().firstWhere(
            (m) => m['tmdbId'] == spriteFright.tmdbId,
          );
          expect(arrCalendarDate(movie['digitalRelease']), today);
        },
      );

      test(
        "Radarr's calendar has Sprite Fright out on disc in 13 days",
        () async {
          final calendar =
              (await get('${WorldHosts.radarr}/api/v3/calendar'))! as List;
          final movie = calendar.cast<Map<String, Object?>>().firstWhere(
            (m) => m['tmdbId'] == spriteFright.tmdbId,
          );
          expect(
            arrCalendarDate(movie['physicalRelease']),
            DateTime(today.year, today.month, today.day + 13),
          );
        },
      );

      test("Seerr dates Sprite Fright's digital release today", () async {
        final movie =
            (await get(
                  '${WorldHosts.seerr}/api/v1/movie/${spriteFright.tmdbId}',
                  key: worldKey(WorldIds.seerr),
                ))!
                as Map;
        final dates =
            (((movie['releases']! as Map)['results']! as List).first
                    as Map)['release_dates']!
                as List;
        final digital = dates.cast<Map<String, Object?>>().firstWhere(
          (d) => d['type'] == 4,
        );
        expect(arrCalendarDate(digital['release_date']), today);
      });

      test("Seerr has Cosmos Laundromat's next episode in 3 days", () async {
        final show =
            (await get(
                  '${WorldHosts.seerr}/api/v1/tv/${cosmos.tmdbId}',
                  key: worldKey(WorldIds.seerr),
                ))!
                as Map;
        final next = show['nextEpisodeToAir']! as Map;
        expect(
          arrCalendarDate(next['airDate']),
          DateTime(today.year, today.month, today.day + 3),
        );
      });

      test(
        "Tracearr has Sintel watched today and Cosmos Laundromat yesterday",
        () async {
          final top =
              (await get(
                    '${WorldHosts.tracearr}/api/v2/public/top-media',
                    bearer: worldKey(WorldIds.tracearr),
                  ))!
                  as Map;
          final rows = (top['data']! as List).cast<Map<String, Object?>>();
          DateTime watchedOn(String title) => DateTime.parse(
            rows.firstWhere((row) => row['title'] == title)['last_watched_day']!
                as String,
          );
          expect(watchedOn(sintel.title), today);
          expect(
            watchedOn(cosmos.title),
            DateTime(today.year, today.month, today.day - 1),
          );
        },
      );
    });
  }
}
