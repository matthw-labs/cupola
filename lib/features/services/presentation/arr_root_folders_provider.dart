import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/utils/arr_overview.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Where the active connection of [service] files what it takes, and the room
/// left there: the one read behind every Overview's Root folders section.
///
/// `fetchRootFolders()` is the one \*arr helper that lets a failure travel, by
/// design, so an unreachable server takes the section into its error state
/// rather than claiming the library has nowhere to go. `retry: noProviderRetry`
/// so that failure is the section's own line at once, not a ten-round backoff.
///
/// The four services answer the same record, so there is one provider and one
/// widget rather than four copies. Only the four \*arrs have a root folder:
/// anything else that asks is a programming error.
final arrRootFoldersProvider = FutureProvider.autoDispose
    .family<List<OverviewRootFolder>, ServiceKey>((ref, service) async {
      final ArrActivityMixin client = switch (service) {
        ServiceKey.radarr => ref.watch(radarrServiceProvider),
        ServiceKey.sonarr => ref.watch(sonarrServiceProvider),
        ServiceKey.lidarr => ref.watch(lidarrServiceProvider),
        ServiceKey.readarr => ref.watch(readarrServiceProvider),
        _ => throw ArgumentError.value(service, 'service', 'no root folder'),
      };
      return overviewRootFolders(await client.fetchRootFolders());
    }, retry: noProviderRetry);
