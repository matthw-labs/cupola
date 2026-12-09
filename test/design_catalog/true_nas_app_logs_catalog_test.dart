@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_app_logs_screen.dart';
import 'package:cupola/features/truenas/presentation/apps/truenas_apps_providers.dart';

import 'catalog.dart';
import 'truenas_apps_world.dart';
import 'truenas_world.dart';

/// Today, so the lines are today's and the scene carries no day heading.
final _today = DateTime.now();

/// The clock of the earlier-days scene: a Tuesday, so `Thu 3 Dec` and
/// `Fri 4 Dec` are days gone and the labels do not depend on the real date.
final _pinnedNow = DateTime(2026, 12, 8, 10);

/// A stopped container's log: two earlier days, nothing from today.
final _earlierDays = [
  TrueNasLogLine(
    timestamp: DateTime(2026, 12, 3, 22, 14, 9),
    text: 'Playback stopped: Dune, Part Two',
  ),
  TrueNasLogLine(
    timestamp: DateTime(2026, 12, 3, 22, 14, 11),
    text: '[WRN] Session closed by the client',
  ),
  TrueNasLogLine(
    timestamp: DateTime(2026, 12, 4, 6, 33, 0),
    text: 'Container stopped by the user',
  ),
];

/// A container's log as it reads with a few warnings and errors among the
/// ordinary lines, the way a Jellyfin container writes one.
final _lines = [
  for (final (minute, second, text) in [
    (41, 2, 'Starting Jellyfin 10.10.6'),
    (41, 3, 'Loading libraries from /config'),
    (41, 5, '[WRN] Slow metadata lookup took 4s'),
    (41, 9, 'Library scan finished: 1,204 items'),
    (42, 1, '[ERR] Could not reach the TMDB image mirror'),
    (42, 4, 'Retrying in 30 seconds'),
    (42, 11, 'WARNING: transcoding hardware not found'),
    (43, 0, 'Web UI listening on port 8096'),
    (43, 6, 'Client connected from 192.168.1.20'),
    (44, 3, 'FATAL database locked, restarting the scanner'),
    (44, 4, 'Scanner restarted'),
    (45, 12, 'Playback started: Dune, Part Two'),
  ])
    TrueNasLogLine(
      timestamp: DateTime(
        _today.year,
        _today.month,
        _today.day,
        9,
        minute,
        second,
      ),
      text: text,
    ),
];

void main() {
  catalogCard(
    'TrueNasAppLogs',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Following · the newest line in view under Follow new lines; a '
        'warning, an error and a fatal line in amber, the rest in ink',
        (_) => trueNasShell(
          const TrueNasAppLogsScreen(appName: 'jellyfin', containerId: 'c1f0'),
        ),
        width: 390,
        height: 1250,
        overrides: [
          ...trueNasAppWorldOverrides(jellyfinApp),
          truenasContainerLogProvider.overrideWith(
            (ref, key) =>
                Stream.value(TrueNasContainerLog(lines: _lines, ended: false)),
          ),
        ],
      ),
      CatalogScene(
        'Ended · the container stopped and the follow closed: The log ended '
        'here. under the last line',
        (_) => trueNasShell(
          const TrueNasAppLogsScreen(appName: 'jellyfin', containerId: 'c1f0'),
        ),
        width: 390,
        height: 1250,
        overrides: [
          ...trueNasAppWorldOverrides(jellyfinApp),
          truenasContainerLogProvider.overrideWith(
            (ref, key) => Stream.value(
              TrueNasContainerLog(lines: _lines.take(5).toList(), ended: true),
            ),
          ),
        ],
      ),
      CatalogScene(
        'Ended, earlier days · a stopped container whose log holds lines from '
        'two earlier days and none from today: a day heading for each, Thu 3 '
        'Dec and Fri 4 Dec, then The log ended here. and no switch',
        (_) => trueNasShell(
          TrueNasAppLogsScreen(
            appName: 'jellyfin',
            containerId: 'c1f0',
            now: _pinnedNow,
          ),
        ),
        width: 390,
        height: 1250,
        overrides: [
          ...trueNasAppWorldOverrides(jellyfinApp),
          truenasContainerLogProvider.overrideWith(
            (ref, key) => Stream.value(
              TrueNasContainerLog(lines: _earlierDays, ended: true),
            ),
          ),
        ],
      ),
      CatalogScene(
        'Text at 200% · the switch row and the log lines at twice the reading '
        'size; a long line wraps under its time',
        (_) => trueNasShell(
          const TrueNasAppLogsScreen(appName: 'jellyfin', containerId: 'c1f0'),
        ),
        width: 390,
        height: 1250,
        textScale: catalogTextScale,
        overrides: [
          ...trueNasAppWorldOverrides(jellyfinApp),
          truenasContainerLogProvider.overrideWith(
            (ref, key) => Stream.value(
              TrueNasContainerLog(lines: _lines.take(6).toList(), ended: false),
            ),
          ),
        ],
      ),
    ],
  );
}
