@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/widgets/service_kpi_peek.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/service_not_configured.dart';

import 'catalog.dart';

/// Radarr's four figures, as `service_kpi_provider.dart` builds them.
const _radarr = [
  ServiceKpi(label: 'Movies', value: '1,284', icon: Symbols.movie_rounded),
  ServiceKpi(
    label: 'Monitored',
    value: '1,192',
    icon: Symbols.visibility_rounded,
  ),
  ServiceKpi(
    label: 'Missing',
    value: '37',
    icon: Symbols.report_gmailerrorred_rounded,
    tone: StatusTone.neutral,
  ),
  ServiceKpi(label: 'Queue', value: '3', icon: Symbols.download_rounded),
];

/// Sonarr's rail after the Queue figure joined it: the four \*arrs all end
/// with what is downloading now, and Monitored left Sonarr's.
const _sonarr = [
  ServiceKpi(label: 'Series', value: '38', icon: Symbols.tv_rounded),
  ServiceKpi(
    label: 'Episodes',
    value: '1,204/3,750',
    icon: Symbols.playlist_play_rounded,
  ),
  ServiceKpi(
    label: 'Missing episodes',
    value: '2,546',
    icon: Symbols.report_gmailerrorred_rounded,
    tone: StatusTone.neutral,
  ),
  ServiceKpi(label: 'Queue', value: '3', icon: Symbols.download_rounded),
];

/// Readarr whose queue walk stopped on a full page with no total: the Queue
/// figure is a floor.
const _readarrFloor = [
  ServiceKpi(label: 'Authors', value: '86', icon: Symbols.person_rounded),
  ServiceKpi(label: 'Books', value: '1,240', icon: Symbols.menu_book_rounded),
  ServiceKpi(
    label: 'Missing',
    value: '12',
    icon: Symbols.report_gmailerrorred_rounded,
    tone: StatusTone.neutral,
  ),
  ServiceKpi(label: 'Queue', value: '200+', icon: Symbols.download_rounded),
];

/// The same rail when Radarr did not answer: the same four cards, dashes.
const _radarrSilent = [
  ServiceKpi.unavailable(
    label: 'Movies',
    icon: Symbols.movie_rounded,
    note: 'Radarr · Did not answer',
  ),
  ServiceKpi.unavailable(label: 'Monitored', icon: Symbols.visibility_rounded),
  ServiceKpi.unavailable(
    label: 'Missing',
    icon: Symbols.report_gmailerrorred_rounded,
  ),
  ServiceKpi.unavailable(label: 'Queue', icon: Symbols.download_rounded),
];

/// Jellyfin on a household member's token: its own playback counts and says
/// so, and the library list it is refused reads a dash.
const _jellyfinMember = [
  ServiceKpi(
    label: 'Streams',
    value: '1',
    icon: Symbols.play_circle_rounded,
    tone: StatusTone.info,
    note: 'yours only',
  ),
  ServiceKpi(label: 'Transcodes', value: '0', icon: Symbols.memory_rounded),
  ServiceKpi.unavailable(
    label: 'Libraries',
    icon: Symbols.video_library_rounded,
    note: 'admin only',
  ),
];

/// Plex on a shared account's token: who is watching is the owner's to see.
const _plexShared = [
  ServiceKpi.unavailable(
    label: 'Streams',
    icon: Symbols.play_circle_rounded,
    note: 'owner only',
  ),
  ServiceKpi.unavailable(label: 'Transcodes', icon: Symbols.memory_rounded),
  ServiceKpi(
    label: 'Libraries',
    value: '4',
    icon: Symbols.video_library_rounded,
  ),
];

/// qBittorrent: bytes moving is activity (info), not a fault.
const _qbittorrent = [
  ServiceKpi(label: 'Active', value: '4', icon: Symbols.bolt_rounded),
  ServiceKpi(
    label: 'Download',
    value: '12.4 MB/s',
    icon: Symbols.south_rounded,
    tone: StatusTone.info,
  ),
  ServiceKpi(label: 'Upload', value: '860 KB/s', icon: Symbols.north_rounded),
  ServiceKpi(label: 'Seeding', value: '41', icon: Symbols.upload_rounded),
  ServiceKpi(label: 'Downloading', value: '2', icon: Symbols.download_rounded),
];

/// TrueNAS: a pool past 80% and an active alert are faults (warning).
const _truenas = [
  ServiceKpi(label: 'Pools', value: '2', icon: Symbols.dns_rounded),
  ServiceKpi(
    label: 'Used',
    value: '86%',
    icon: Symbols.pie_chart_rounded,
    tone: StatusTone.warning,
  ),
  ServiceKpi(
    label: 'Alerts',
    value: '1',
    icon: Symbols.warning_amber_rounded,
    tone: StatusTone.warning,
  ),
];

CatalogScene _scene(
  String caption,
  AsyncValue<List<ServiceKpi>> kpis,
  ServiceKey service, {
  double width = 390,
  CatalogPlatform platform = CatalogPlatform.phone,
}) => CatalogScene(
  caption,
  (_) => ServiceKpiPeek(kpis: kpis, service: service),
  width: width,
  platform: platform,
);

void main() {
  catalogCard(
    'ServiceKpiPeek',
    width: 720,
    scenes: [
      _scene(
        'Radarr, answered · glyphs in the primary ink; Missing is backlog, '
        'neutral, never amber',
        const AsyncValue.data(_radarr),
        ServiceKey.radarr,
      ),
      _scene(
        'Sonarr, answered · Series · Episodes · Missing episodes · Queue: the '
        'rail ends with what is downloading, as Radarr\'s and Readarr\'s do, '
        'and Monitored is gone',
        const AsyncValue.data(_sonarr),
        ServiceKey.sonarr,
      ),
      _scene(
        'qBittorrent · the speed pair reads ↓ 12.4 MB/s ↑ 860 KB/s, Download in '
        'the info tone while bytes move; the rail '
        'scrolls past the edge',
        const AsyncValue.data(_qbittorrent),
        ServiceKey.qbittorrent,
      ),
      _scene(
        'TrueNAS · a pool past 80% and an active alert take the fault tone',
        const AsyncValue.data(_truenas),
        ServiceKey.truenas,
      ),
      _scene(
        'Readarr, a queue walk cut short · the Queue figure is a floor, 200+, '
        'spoken "at least 200"',
        const AsyncValue.data(_readarrFloor),
        ServiceKey.readarr,
      ),
      _scene(
        'ServiceKpi.unavailable · Radarr did not answer · the same four cards, '
        'an em dash in the secondary ink, the note in place of the label',
        const AsyncValue.data(_radarrSilent),
        ServiceKey.radarr,
      ),
      _scene(
        'A narrower token, Jellyfin · a household member\'s own playback says '
        'yours only in place of its label; the library list it is refused '
        'reads a dash, admin only',
        const AsyncValue.data(_jellyfinMember),
        ServiceKey.jellyfin,
      ),
      _scene(
        'A narrower token, Plex · a shared account is refused who is '
        'watching: owner only on the first card it empties, the libraries '
        'still count',
        const AsyncValue.data(_plexShared),
        ServiceKey.plex,
      ),
      _scene(
        'Source failed · one card replaces the rail; a failure nobody can '
        'attribute reads Did not complete, never Did not answer',
        AsyncValue.error(Exception('timeout'), StackTrace.empty),
        ServiceKey.sonarr,
      ),
      _scene(
        'Loading · four skeleton cards, 100 wide, no shadow',
        const AsyncValue.loading(),
        ServiceKey.lidarr,
      ),
      CatalogScene(
        'Not configured, or no figures · the rail collapses to nothing '
        '(the scene is the empty box)',
        (_) => ServiceKpiPeek(
          kpis: AsyncValue.error(
            const ServiceNotConfigured(ServiceKey.radarr),
            StackTrace.empty,
          ),
          service: ServiceKey.radarr,
        ),
        width: 390,
      ),
      CatalogScene(
        'At 2× reading size · the rail grows with the text, clamped at 1.6×',
        (_) => ServiceKpiPeek(
          kpis: const AsyncValue.data(_radarr),
          service: ServiceKey.radarr,
        ),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'At 2× reading size · the cards that read a dash and a note '
        '(Radarr silent, Jellyfin on a member\'s token)',
        (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ServiceKpiPeek(
              kpis: const AsyncValue.data(_radarrSilent),
              service: ServiceKey.radarr,
            ),
            ServiceKpiPeek(
              kpis: const AsyncValue.data(_jellyfinMember),
              service: ServiceKey.jellyfin,
            ),
          ],
        ),
        width: 390,
        textScale: catalogTextScale,
      ),
      _scene(
        'On a desktop window · the same rail, wide enough for every card',
        const AsyncValue.data(_radarr),
        ServiceKey.radarr,
        width: 672,
        platform: CatalogPlatform.desktop,
      ),
    ],
  );
}
