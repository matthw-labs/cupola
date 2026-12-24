import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/api/base_arr_service.dart';
import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/movies/data/radarr_service.dart';
import 'package:cupola/features/music/data/lidarr_service.dart';
import 'package:cupola/features/readarr/presentation/readarr_provider.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The health checks failing on the active connection of [service], the ones
/// Home's Needs you counts ([ArrHealthCheck.needsYou]): read by the Overview's
/// own Needs you, which said "Nothing needs you" while Home and the Stack said
/// the same \*arr did.
///
/// A failure travels: an Overview that could not ask has not learnt that
/// nothing is wrong. `retry: noProviderRetry`, like every read of the section.
final arrHealthFaultsProvider = FutureProvider.autoDispose
    .family<List<ArrHealthCheck>, ServiceKey>((ref, service) async {
      final ArrActivityMixin client = switch (service) {
        ServiceKey.radarr => ref.watch(radarrServiceProvider),
        ServiceKey.sonarr => ref.watch(sonarrServiceProvider),
        ServiceKey.lidarr => ref.watch(lidarrServiceProvider),
        ServiceKey.readarr => ref.watch(readarrServiceProvider),
        _ => throw ArgumentError.value(service, 'service', 'no health checks'),
      };
      return [
        for (final check in await client.getHealth())
          if (check.needsYou) check,
      ];
    }, retry: noProviderRetry);
