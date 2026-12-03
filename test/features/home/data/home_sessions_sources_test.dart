import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/home/data/home_live.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/presentation/stream_activity_provider.dart';
import 'package:cupola/features/stream/presentation/stream_backend.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_live_provider.dart';
import 'package:cupola/features/tracearr/presentation/tracearr_sessions_provider.dart';

/// What the Home and Activity read again for Now playing includes the cache of
/// every media server: a server left out keeps its stale rows, because the
/// per-connection family collapses onto that cache.
void main() {
  test('every media server\'s sessions cache is among the sources', () {
    for (final service in mediaServers) {
      expect(
        homeSessionsSources,
        contains(streamBackendOf(service).sessions),
        reason: service.name,
      );
    }
  });

  test('so is Tracearr\'s list: its live feed runs only on its own pages, '
      'and the Home would otherwise draw what it saw last', () {
    expect(homeSessionsSources, contains(tracearrLiveProvider));
    expect(homeSessionsSources, contains(tracearrStreamsForProvider));
  });

  test('Tracearr Live reads its own list, and no media server for a Now '
      'playing module that is not on', () {
    expect(homeTracearrLiveSources, [tracearrLiveProvider]);
  });

  test('so are the family over its connections and the merge', () {
    expect(homeSessionsSources, contains(streamSessionsForProvider));
    expect(homeSessionsSources, contains(streamActivityProvider));
  });
}
