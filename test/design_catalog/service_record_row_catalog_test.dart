@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/service_overview.dart';
import 'package:cupola/core/widgets/service_record_row.dart';
import 'package:cupola/core/widgets/tag_chip.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/jellyfin/domain/models/jellyfin_models.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_activity_history.dart';
import 'package:cupola/features/jellyfin/presentation/jellyfin_provider.dart';
import 'package:cupola/features/plex/domain/models/plex_models.dart';
import 'package:cupola/features/plex/presentation/plex_activity_history.dart';
import 'package:cupola/features/plex/presentation/plex_provider.dart';
import 'package:cupola/features/plex/presentation/plex_tab_screens.dart';
import 'package:cupola/features/stream/presentation/widgets/stream_playlist_row.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

import 'catalog.dart';

/// One Plex connection, so the tab screens under test are configured and draw
/// their list instead of the setup door.
const _onePlex = SettingsModel(
  instances: [
    ServiceInstance(
      id: 'plex',
      service: ServiceKey.plex,
      label: '',
      url: 'https://plex.test',
      credential: 'token',
    ),
  ],
);

Widget _list(List<Widget> rows) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (var i = 0; i < rows.length; i++) ...[
      if (i > 0) const SizedBox(height: 8),
      rows[i],
    ],
  ],
);

/// The Activity tab's History on Jellyfin and Emby: dated from [catalogNow] so
/// the day headings are stable within the day.
final _log = [
  JellyfinActivityEntry(
    id: '1',
    name: 'Anna started Sintel on Living room TV',
    type: 'VideoPlayback',
    at: catalogNow.subtract(const Duration(minutes: 38)),
    severity: 'Information',
  ),
  JellyfinActivityEntry(
    id: '2',
    name: 'Scan media library failed: the media folder is not readable',
    type: 'LibraryScan',
    at: catalogNow.subtract(const Duration(hours: 2, minutes: 13)),
    severity: 'Warning',
  ),
  JellyfinActivityEntry(
    id: '3',
    name: 'Coffee Run added to Movies',
    type: 'ItemAdded',
    at: catalogNow.subtract(const Duration(days: 1, hours: 1)),
    severity: 'Information',
  ),
];

const _tasks = [
  ServiceRecordRow(
    icon: Symbols.sync_rounded,
    tone: StatusTone.info,
    title: 'Scan media library',
    detail: 'Started 2 min ago',
    trailing: 'Running · 42%',
    semanticLabel: 'Scan media library, Running 42%, Started 2 min ago',
  ),
  ServiceRecordRow(
    icon: Symbols.warning_amber_rounded,
    tone: StatusTone.warning,
    title: 'Extract chapter images',
    detail: 'Started 3 h ago · 4 min · The file could not be read',
    trailing: 'Failed',
    semanticLabel:
        'Extract chapter images, Failed, Started 3 h ago, 4 min, The file '
        'could not be read',
  ),
  ServiceRecordRow(
    icon: Symbols.task_alt_rounded,
    tone: StatusTone.success,
    title: 'Refresh people',
    detail: 'Started yesterday · 12 min',
    trailing: 'Completed',
    semanticLabel: 'Refresh people, Completed, Started yesterday, 12 min',
  ),
  ServiceRecordRow(
    icon: Symbols.schedule_rounded,
    tone: StatusTone.neutral,
    title: 'Clean transcode directory',
    detail: 'Started 2 days ago · 1 s',
    trailing: 'Idle',
    semanticLabel: 'Clean transcode directory, Idle, Started 2 days ago, 1 s',
  ),
];

/// Tracearr's Live, History and Users rows: a poster leads the first two, and
/// a footer of chips sits under a person.
final _titles = [
  ServiceRecordRow.poster(
    art: ServiceOverviewArt(posterUrl: CatalogArt.poster, title: 'Nosferatu'),
    tone: StatusTone.info,
    title: 'Nosferatu',
    detail:
        'Anna\u00A0· Living room TV\u00A0· nas\u00A0· 42%\u00A0· Video codec not '
        'supported',
    trailing: 'Transcode',
    semanticLabel:
        'Nosferatu, Anna, Living room TV, nas, 42 percent, Video codec not '
        'supported, Transcode',
  ),
  ServiceRecordRow.poster(
    art: ServiceOverviewArt(posterUrl: CatalogArt.poster, title: 'Metropolis'),
    tone: StatusTone.neutral,
    title: 'Metropolis',
    detail:
        'Luca\u00A0· Luca\'s iPad\u00A0· basement-nas\u00A0· Paused\u00A0· 8%',
    trailing: 'Direct play',
    semanticLabel:
        'Metropolis, Luca, Luca\'s iPad, basement-nas, Paused, 8 percent, '
        'Direct play',
  ),
  const ServiceRecordRow.poster(
    art: ServiceOverviewArt(
      posterUrl: null,
      title: 'The Cabinet of Dr. Caligari',
    ),
    tone: StatusTone.neutral,
    title: 'The Cabinet of Dr. Caligari',
    detail: 'Anna\u00A0· Living room TV\u00A0· nas\u00A0· 21:04',
    trailing: 'Watched',
    semanticLabel:
        'The Cabinet of Dr. Caligari, Anna, Living room TV, nas, 21:04, '
        'Watched',
  ),
];

final _people = [
  ServiceRecordRow(
    icon: Symbols.person_rounded,
    tone: StatusTone.neutral,
    title: 'Anna',
    detail: '',
    trailing: '3 accounts',
    footer: const Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        GenreChip(genre: 'Plex'),
        GenreChip(genre: 'Jellyfin'),
        GenreChip(genre: 'Emby'),
      ],
    ),
    semanticLabel: 'Anna, Plex, Jellyfin, Emby, 3 accounts',
  ),
  ServiceRecordRow(
    icon: Symbols.person_rounded,
    tone: StatusTone.neutral,
    title: 'Sara',
    detail: 'Removed from every server',
    trailing: 'No account',
    footer: const Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [GenreChip(genre: 'Plex')],
    ),
    semanticLabel: 'Sara, Plex, No account, Removed from every server',
  ),
];

/// The Users tab of Jellyfin and Emby, a row with its way to Tracearr: the
/// chip says where it leads, and a person Tracearr does not know has none.
final _usersWithDoor = [
  ServiceRecordRow(
    icon: Symbols.person_rounded,
    tone: StatusTone.neutral,
    title: 'Anna',
    detail: 'Last active 5 min ago',
    trailing: 'User',
    footer: const GenreChip(genre: 'In Tracearr'),
    semanticLabel: 'Anna, User, Last active 5 min ago, in Tracearr',
  ),
  const ServiceRecordRow(
    icon: Symbols.person_rounded,
    tone: StatusTone.neutral,
    title: 'Operator',
    detail: 'Last active yesterday',
    trailing: 'Administrator',
    semanticLabel: 'Operator, Administrator, Last active yesterday',
  ),
];

void main() {
  catalogCard(
    'ServiceRecordRow',
    width: 768,
    scenes: [
      CatalogScene(
        'Jellyfin scheduled tasks · running blue, failed amber, completed '
        'green, idle neutral: the glyph and the figure share the tone',
        (_) => _list(_tasks),
        width: 390,
      ),
      CatalogScene(
        'Jellyfin users and Plex playlists · an administrator, a disabled user '
        'and a plain playlist neutral, a smart playlist blue',
        (_) => _list(const [
          ServiceRecordRow(
            icon: Symbols.person_rounded,
            tone: StatusTone.neutral,
            title: 'Max',
            detail: 'Last active 5 min ago',
            trailing: 'Administrator',
            semanticLabel: 'Max, Administrator, Last active 5 min ago',
          ),
          ServiceRecordRow(
            icon: Symbols.person_off_rounded,
            tone: StatusTone.neutral,
            title: 'Guest',
            detail: 'Last active 3 months ago',
            trailing: 'Disabled',
            semanticLabel: 'Guest, Disabled, Last active 3 months ago',
          ),
          ServiceRecordRow(
            icon: Symbols.auto_awesome_rounded,
            tone: StatusTone.info,
            title: 'Silent era',
            detail: 'video · 9 h 40 min · Updated yesterday',
            trailing: '7',
            semanticLabel:
                'Silent era, Smart playlist, 7 items, video, 9 h 40 min, '
                'Updated yesterday',
          ),
          ServiceRecordRow(
            icon: Symbols.playlist_play_rounded,
            tone: StatusTone.neutral,
            title: 'Weimar cinema',
            detail: 'video · 4 h 12 min · Updated last week',
            trailing: '3',
            semanticLabel:
                'Weimar cinema, Playlist, 3 items, video, 4 h 12 min, '
                'Updated last week',
          ),
        ]),
        width: 390,
      ),
      CatalogScene(
        'An empty Plex playlist · its zero duration is left out of the '
        'detail rather than drawn as a run time',
        (_) => const StreamPlaylistRow(
          title: 'Empty shelf',
          itemCount: 0,
          durationMs: 0,
          mediaLabel: 'video',
          updatedNote: 'Updated unavailable',
        ),
        width: 390,
      ),
      CatalogScene(
        'Tracearr violations · unseen blue, whatever the severity, and an '
        'acknowledged one neutral; the severity in words at the end',
        (_) => _list(const [
          ServiceRecordRow(
            icon: Symbols.flag_rounded,
            tone: StatusTone.info,
            title: 'Impossible travel',
            detail: 'Anna · Plex Living Room · 2 h ago',
            trailing: 'High',
            semanticLabel:
                'Impossible travel, High, Anna, Plex Living Room, 2 h ago',
          ),
          ServiceRecordRow(
            icon: Symbols.flag_rounded,
            tone: StatusTone.info,
            title: 'Too many streams',
            detail: 'Luca · Emby Study · yesterday',
            trailing: 'Warning',
            semanticLabel:
                'Too many streams, Warning, Luca, Emby Study, yesterday',
          ),
          ServiceRecordRow(
            icon: Symbols.flag_rounded,
            tone: StatusTone.neutral,
            title: 'Night owl',
            detail: 'Luca · Jellyfin Attic · Tue 3 Nov · Acknowledged',
            trailing: 'Low',
            semanticLabel:
                'Night owl, Low, Luca, Jellyfin Attic, Tue 3 Nov, Acknowledged',
          ),
        ]),
        width: 390,
      ),
      CatalogScene(
        'Long text · the title holds two lines, the detail three, and the '
        'trailing value yields to the title before either overflows',
        (_) => const ServiceRecordRow(
          icon: Symbols.devices_other_rounded,
          tone: StatusTone.neutral,
          title:
              'Living room projector in the screening room at the back of '
              'the house',
          detail:
              'Plex for Android TV · Android · Last seen 4 h ago · streamed '
              'Nosferatu, Metropolis and The Cabinet of Dr. Caligari over the '
              'weekend without a single transcode',
          trailing: 'client · player · pubsub-player',
          semanticLabel:
              'Living room projector, Plex for Android TV, Android, client, '
              'player, pubsub-player, Last seen 4 h ago',
        ),
        width: 390,
      ),
      CatalogScene(
        'Poster rows · Tracearr Live and History: the poster leads where the '
        'glyph does, the tone still colours the figure, a row with no poster '
        'wears the initials plate',
        (_) => _list(_titles),
        width: 390,
      ),
      CatalogScene(
        'Rows with a footer · Tracearr Users: a chip for each kind of server '
        'under the name, and no empty line where there is no detail',
        (_) => _list(_people),
        width: 390,
      ),
      CatalogScene(
        'Users with a door to Tracearr · Jellyfin and Emby: the chip under a '
        'person Tracearr holds an account of, and the plain row for one it '
        'does not',
        (_) => _list(_usersWithDoor),
        width: 390,
      ),
      CatalogScene(
        'Text at 200% · the poster rows and the footer rows: the poster keeps '
        'its size, the words wrap beside it, the chips wrap under the name',
        (_) => _list([..._titles.take(2), ..._people]),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'Plex Users · the Home accounts from /accounts, names only because the '
        'answer carries no role',
        (_) => ProviderScope(
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _onePlex),
            plexAccountsForProvider.overrideWith(
              (ref, instanceId) async => const [
                PlexAccount(id: '1', name: 'Anna'),
                PlexAccount(id: '2', name: 'Luca'),
              ],
            ),
          ],
          child: const PlexUsersScreen(),
        ),
        width: 390,
        height: 500,
        id: 'plex-users',
      ),
      CatalogScene(
        'Plex Users against a real server · the 22 nameless system '
        'placeholders a Plex Media Server 1.43.4 capture carries are dropped, '
        'the owner is kept, an empty thumb draws the person glyph, an '
        'uncertain audio code says nothing and the subtitle preference is '
        'said in words',
        (_) => ProviderScope(
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _onePlex),
            plexAccountsForProvider.overrideWith(
              (ref, instanceId) async => const [
                PlexAccount(
                  id: '1',
                  name: 'Owner',
                  defaultAudioLanguage: 'xn',
                  defaultSubtitleLanguage: 'it',
                ),
              ],
            ),
          ],
          child: const PlexUsersScreen(),
        ),
        width: 390,
        height: 500,
        id: 'plex-users-capture',
      ),
      CatalogScene(
        'Plex Tasks · the Butler jobs from /butler, the spec\'s day interval '
        'in words and the random window said, an off task counted off',
        (_) => ProviderScope(
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _onePlex),
            plexButlerTasksForProvider.overrideWith(
              (ref, instanceId) async => const [
                PlexButlerTask(
                  name: 'BackupDatabase',
                  title: 'Backup database',
                  description: 'Backs up the main Plex database once a week.',
                  enabled: true,
                  intervalDays: 7,
                  scheduleRandomized: true,
                ),
                PlexButlerTask(
                  name: 'GenerateChapterThumbs',
                  title: 'Generate chapter thumbnails',
                  description: 'Creates the chapter previews a player shows.',
                  enabled: false,
                  intervalDays: 3,
                  scheduleRandomized: false,
                ),
              ],
            ),
          ],
          child: const PlexTasksScreen(),
        ),
        width: 390,
        height: 500,
        id: 'plex-tasks',
      ),
      CatalogScene(
        'Plex Tasks · one task whose enabled the server did not send: '
        'counted as one task, its schedule unknown rather than off',
        (_) => ProviderScope(
          overrides: [
            currentSettingsProvider.overrideWith((ref) => _onePlex),
            plexButlerTasksForProvider.overrideWith(
              (ref, instanceId) async => const [
                PlexButlerTask(
                  name: 'RefreshLibraries',
                  title: 'Refresh libraries',
                  description: 'Refreshes the library sections.',
                  enabled: null,
                  intervalDays: 1,
                  scheduleRandomized: false,
                ),
              ],
            ),
          ],
          child: const PlexTasksScreen(),
        ),
        width: 390,
        height: 500,
        id: 'plex-tasks-unknown',
      ),
      CatalogScene(
        'Plex Activity · the History view: what was watched from '
        '/status/sessions/history/all, a section a day, the show under an '
        'episode',
        (_) => ProviderScope(
          overrides: [
            plexPlaybackHistoryForProvider.overrideWith(
              (ref, instanceId) async => PlexHistoryPage(
                totalCount: 2,
                entries: [
                  PlexHistoryEntry(
                    title: 'Sintel',
                    type: 'movie',
                    grandparentTitle: null,
                    viewedAt: catalogNow.subtract(const Duration(hours: 2)),
                    accountId: 1,
                  ),
                  PlexHistoryEntry(
                    title: 'The Second Cycle',
                    type: 'episode',
                    grandparentTitle: 'Cosmos Laundromat',
                    viewedAt: catalogNow.subtract(
                      const Duration(days: 1, hours: 1),
                    ),
                    accountId: 2,
                  ),
                ],
              ),
            ),
          ],
          child: const PlexActivityHistory(instanceId: ''),
        ),
        width: 390,
        height: 844,
        id: 'plex-history',
      ),
      CatalogScene(
        'Jellyfin and Emby history · the Activity tab\'s History pill: the '
        'server\'s own sentences, a section a day, a warning in the fault tone '
        'and the clock time at the end',
        (_) => ProviderScope(
          overrides: [
            // The two reads the view makes, at the connection it names: no
            // settings are stood up for a card.
            jellyfinLacksAdministratorForProvider.overrideWith(
              (ref, instanceId) => false,
            ),
            jellyfinActivityLogForProvider.overrideWith(
              (ref, instanceId) async => JellyfinActivityLogPage(
                totalCount: _log.length,
                entries: _log,
              ),
            ),
          ],
          child: const JellyfinActivityHistory(
            service: ServiceKey.jellyfin,
            instanceId: '',
          ),
        ),
        width: 390,
        height: 844,
        id: 'jellyfin-history',
      ),
      CatalogScene(
        'Plex history capped at one page · the foot reads a floor '
        '(`2+ recorded`) instead of the drawn rows as the whole history',
        (_) => ProviderScope(
          overrides: [
            plexPlaybackHistoryForProvider.overrideWith(
              (ref, instanceId) async => PlexHistoryPage(
                totalCount: 200,
                entries: [
                  PlexHistoryEntry(
                    title: 'Sintel',
                    type: 'movie',
                    grandparentTitle: null,
                    viewedAt: catalogNow.subtract(const Duration(hours: 2)),
                    accountId: 1,
                  ),
                  PlexHistoryEntry(
                    title: 'The Second Cycle',
                    type: 'episode',
                    grandparentTitle: 'Cosmos Laundromat',
                    viewedAt: catalogNow.subtract(
                      const Duration(days: 1, hours: 1),
                    ),
                    accountId: 2,
                  ),
                ],
              ),
            ),
          ],
          child: const PlexActivityHistory(instanceId: ''),
        ),
        width: 390,
        height: 844,
        id: 'plex-history-capped',
      ),
      CatalogScene(
        'Jellyfin history with an undated record first · it takes its own '
        'Date unavailable heading rather than today\'s, its time an em dash',
        (_) => ProviderScope(
          overrides: [
            jellyfinLacksAdministratorForProvider.overrideWith(
              (ref, instanceId) => false,
            ),
            jellyfinActivityLogForProvider.overrideWith(
              (ref, instanceId) async => JellyfinActivityLogPage(
                totalCount: 3,
                entries: [
                  const JellyfinActivityEntry(
                    id: '0',
                    name: 'Anna started Sintel on Living room TV',
                    type: 'VideoPlayback',
                    at: null,
                    severity: 'Information',
                  ),
                  ..._log,
                ],
              ),
            ),
          ],
          child: const JellyfinActivityHistory(
            service: ServiceKey.jellyfin,
            instanceId: '',
          ),
        ),
        width: 390,
        height: 844,
        id: 'jellyfin-history-undated',
      ),
      CatalogScene(
        'Text at 200% · the four task rows at twice the reading size, the '
        'trailing figure wrapping before it ellipsises',
        (_) => _list(_tasks),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'On the desktop · the same row across a wider list',
        (_) => _list(_tasks.take(2).toList()),
        width: 720,
        platform: CatalogPlatform.desktop,
      ),
    ],
  );
}
