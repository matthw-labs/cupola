@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/core/widgets/ambient_background.dart';
import 'package:cupola/core/widgets/ambient_scaffold.dart';
import 'package:cupola/core/widgets/download_queue_tile.dart';
import 'package:cupola/core/widgets/glass_app_bar.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/service_record_row.dart';
import 'package:cupola/core/widgets/service_tab_bar.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/presentation/service_home_screen.dart';
import 'package:cupola/features/services/presentation/service_tab_scaffold.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/settings_scope.dart';
import 'catalog.dart';

/// Room the service band and the tab bar take above a tab's content: the
/// router's `_serviceTabTopPadding`.
const _tabTop = kToolbarHeight + ServiceTabBar.height;

/// A phone's top safe area, so the bands sit where they do on a device.
Widget _phone(Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(padding: const EdgeInsets.only(top: 47)),
    child: child,
  ),
);

/// A Radarr tab body, scrolled part-way so artwork runs under the glass.
Widget _radarrBody({double offset = 72}) => SafeArea(
  child: ListView(
    controller: ScrollController(initialScrollOffset: offset),
    padding: const EdgeInsets.only(top: _tabTop, bottom: AppSpacing.x2l),
    children: [
      const SectionHeader(title: 'Recently added'),
      SizedBox(
        height: 165,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          itemCount: 5,
          separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.l),
          itemBuilder: (_, _) => ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image(
              image: CatalogArt.posterImage,
              width: 110,
              height: 165,
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.gutter),
      const SectionHeader(title: 'Queue'),
      for (final (name, progress) in const [
        ('Nosferatu.1922.1080p.BluRay.x264-GROUP', 0.63),
        ('Metropolis.1927.2160p.Restored.BluRay.x265-GROUP', 0.18),
        ('Sherlock.Jr.1924.720p.BluRay.x264-GROUP', 0.91),
      ])
        DownloadQueueTile(
          title: name,
          subtitle: 'Downloading · 12\u00A0min left',
          progress: progress,
          percentage: (progress * 100).round(),
          accent: ServiceKey.radarr.accent,
          statusLabel: 'Downloading',
          statusTone: StatusTone.info,
        ),
    ],
  ),
);

/// Radarr's service home as the router builds it: the band over the shell,
/// the tab bar over the branch, the lit room under the branch's body.
Widget _radarrHome({double offset = 72}) => ServiceHomeScreen(
  service: ServiceKey.radarr,
  child: ServiceTabScaffold(
    service: ServiceKey.radarr,
    tab: tabsFor(ServiceKey.radarr)!.first,
    child: AmbientScaffold(
      accent: ServiceKey.radarr.accent,
      body: _radarrBody(offset: offset),
    ),
  ),
);

Widget _truenasSection() => AmbientScaffold(
  accent: ServiceKey.truenas.accent,
  appBar: const GlassAppBar(title: Text('TrueNAS')),
  body: ListView(
    padding: const EdgeInsets.all(AppSpacing.gutter),
    children: const [
      ServiceRecordRow(
        icon: Symbols.storage_rounded,
        tone: StatusTone.success,
        title: 'tank',
        detail: 'RAIDZ2 · 6 disks · 41% used',
        trailing: 'Online',
        semanticLabel: 'tank, Online, RAIDZ2, 6 disks, 41% used',
      ),
      SizedBox(height: AppSpacing.m),
      ServiceRecordRow(
        icon: Symbols.warning_amber_rounded,
        tone: StatusTone.warning,
        title: 'archive',
        detail: 'Mirror · 2 disks · one disk reporting errors',
        trailing: 'Degraded',
        semanticLabel:
            'archive, Degraded, Mirror, 2 disks, one disk reporting '
            'errors',
      ),
    ],
  ),
);

/// A page under a bar, its list scrolled part-way: what passes the bar's
/// edge melts into the room there.
Widget _scrolledUnderBar() => AmbientScaffold(
  appBar: const GlassAppBar(title: Text('Settings')),
  body: ListView(
    controller: ScrollController(initialScrollOffset: 44),
    padding: const EdgeInsets.all(AppSpacing.gutter),
    children: [
      for (final (title, detail) in const [
        ('Region', 'Italy (IT)'),
        ('Appearance', 'System'),
        ('Home', '12 modules'),
        ('Notifications', 'Off'),
        ('Background search', 'How long to wait, and how many at once'),
        ('Hints', 'Nudges that introduce a gesture'),
        ('Trusted certificates', 'Pinned by address, not by service'),
      ]) ...[
        ServiceRecordRow(
          icon: Symbols.tune_rounded,
          tone: StatusTone.neutral,
          title: title,
          detail: detail,
          trailing: '',
          semanticLabel: '$title, $detail',
        ),
        const SizedBox(height: AppSpacing.m),
      ],
    ],
  ),
);

/// A tab root as its screen draws it, the list scrolled so its text runs
/// under the clock: the glass `StatusBarScrim` the tab roots lay over the
/// room (Home, Activity, Discover, Stack, Requests).
Widget _tabRootUnderClock() => _phone(
  AmbientScaffold(
    body: Stack(
      children: [
        Positioned.fill(child: _radarrBody(offset: 110)),
        const Positioned(top: 0, left: 0, right: 0, child: StatusBarScrim()),
      ],
    ),
  ),
);

Widget _room(Color? accent, String label) => SizedBox(
  width: 170,
  height: 300,
  child: AmbientBackground(
    accent: accent,
    child: Builder(
      builder: (context) => Center(
        child: Text(label, style: Theme.of(context).textTheme.labelMedium),
      ),
    ),
  ),
);

void main() {
  catalogCard(
    'AmbientScaffold',
    width: 1328,
    overrides: () async => [
      ...await settingsScopeOverrides(
        configured: const [ServiceKey.radarr, ServiceKey.truenas],
      ),
      initialActiveInstancesProvider.overrideWithValue(const {}),
    ],
    scenes: [
      CatalogScene(
        'Radarr service home on touch · two GlassSurface bands (the 56pt '
        'service band, the 44pt tab bar) over the lit room, content mid-scroll',
        (_) => _phone(_radarrHome()),
        width: 390,
        height: 640,
      ),
      CatalogScene(
        'Tab root on touch · the list scrolled so its text runs under the '
        'clock: the room is whole behind the clock and the glass is gone a '
        'little below it, so no line of text reads through',
        (_) => _tabRootUnderClock(),
        width: 390,
        height: 420,
      ),
      CatalogScene(
        'AmbientScaffold(appBar: GlassAppBar) · a TrueNAS section page at rest over '
        'the bare room',
        (_) => _phone(_truenasSection()),
        width: 390,
        height: 420,
      ),
      CatalogScene(
        'AmbientScaffold(appBar: GlassAppBar) · a list scrolled under the '
        'bar: what passes its edge is covered by the room itself, whole at '
        'the edge and gone 24pt below, so it melts into the light with no '
        'line and no step',
        (_) => _phone(_scrolledUnderBar()),
        width: 390,
        height: 420,
      ),
      CatalogScene(
        'AmbientBackground alone · no accent, Radarr, Sonarr, Jellyfin · the '
        'same neutral lamp in every room: two radials, top left and bottom '
        'right, same strength: the fallback is the lamp, never the ink',
        (_) => Wrap(
          spacing: 12,
          children: [
            _room(null, 'no accent'),
            _room(ServiceKey.radarr.accent, 'Radarr'),
            _room(ServiceKey.sonarr.accent, 'Sonarr'),
            _room(ServiceKey.jellyfin.accent, 'Jellyfin'),
          ],
        ),
      ),
      CatalogScene(
        'Radarr service home on the desktop · no glass band: '
        'ServiceTabBar.header paints its own lit band; the body sits in the '
        'content well, the room runs the full width',
        (_) => _radarrHome(offset: 0),
        width: 1280,
        height: 560,
        platform: CatalogPlatform.desktop,
      ),
      CatalogScene(
        'AmbientScaffold(appBar: GlassAppBar) on a wide desktop window · the '
        'glass runs the full width, the title lines up with the content well '
        'under it',
        (_) => _truenasSection(),
        width: 1328,
        height: 300,
        platform: CatalogPlatform.desktop,
      ),
      CatalogScene(
        'Text at 200% · Radarr service home on touch: the 56pt service band '
        'and the 44pt tab bar over the lit room, the content at twice the '
        'reading size',
        (_) => _phone(_radarrHome()),
        width: 390,
        height: 760,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'Text at 200% · AmbientScaffold(appBar: GlassAppBar): a TrueNAS section page',
        (_) => _phone(_truenasSection()),
        width: 390,
        height: 560,
        textScale: catalogTextScale,
      ),
    ],
  );
}
