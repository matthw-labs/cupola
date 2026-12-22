@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/api/api_client.dart';
import 'package:cupola/core/status/media_names.dart';
import 'package:cupola/core/utils/side_pane_route.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/features/activity/domain/arr_tab_words.dart';
import 'package:cupola/features/activity/domain/service_history.dart';
import 'package:cupola/features/activity/domain/service_type.dart';
import 'package:cupola/features/activity/domain/service_wanted.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_download_row.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_item_tiles.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_history_row.dart';
import 'package:cupola/features/activity/presentation/widgets/activity_section.dart';
import 'package:cupola/features/activity/presentation/widgets/everyone_request_row.dart';
import 'package:cupola/features/activity/presentation/widgets/service_history_row.dart';
import 'package:cupola/features/activity/presentation/widgets/service_wanted_row.dart';
import 'package:cupola/features/activity/presentation/widgets/sonarr_wanted_hierarchy.dart';
import 'package:cupola/features/series/data/sonarr_service.dart';
import 'package:cupola/features/discover/domain/models/seerr_request.dart';
import 'package:cupola/features/media/presentation/media_split.dart'
    show MediaPaneDownload;
import 'package:cupola/features/requests/domain/my_requests.dart';
import 'package:cupola/features/services/domain/arr_import.dart';
import 'package:cupola/features/services/domain/in_flight.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import 'catalog.dart';

const _mb = 1024 * 1024;

/// Friday 9 October 2026, 20:53: the evening the rows are drawn in.
final _now = DateTime(2026, 10, 9, 20, 53);

/// A download of the household's evening.
ServiceQueueItem _download(
  String title,
  String release, {
  required String id,
  double? progress,
  int? eta,
  int? rate,
  ServiceKey service = ServiceKey.radarr,
  ServiceKey? client = ServiceKey.qbittorrent,
  String clientLabel = 'qBittorrent',
  String? connectionName,
  InFlightFault? fault,
  DateTime? stalledSince,
  bool queued = false,
  bool held = false,
  int? startsIn,
  int? tmdbId,
}) => ServiceQueueItem(
  service: service,
  id: id,
  title: title,
  progress: progress,
  clientLabel: clientLabel,
  clientService: client,
  connectionName: connectionName,
  etaSeconds: eta,
  rateBytesPerSecond: rate,
  fault: fault,
  stalledSince: stalledSince,
  queued: queued,
  held: held,
  startsInSeconds: startsIn,
  tmdbId: tmdbId,
  posterUrl: CatalogArt.poster,
  names: MediaNames(
    title: title,
    machineName: release,
    machineKind: MachineNameKind.release,
  ),
);

final _sprite = _download(
  'Sprite Fright',
  'Sprite.Fright.2021.1080p.WEB',
  id: '1',
  progress: 0.62,
  eta: 660,
  rate: (4.2 * _mb).round(),
  tmdbId: 811631,
);

final _elephants = _download(
  'Elephants Dream',
  'Elephants.Dream.2006.2160p.UHD.BluRay',
  id: '2',
  progress: 0.31,
  eta: 360,
  rate: 18 * _mb,
  client: ServiceKey.sabnzbd,
  clientLabel: 'SABnzbd',
  connectionName: '4K',
);

/// Stopped on purpose, from its page.
final _stopped = _download(
  'Cosmos Laundromat · S2 E5',
  'Cosmos.Laundromat.S02E05.1080p.WEB',
  id: '9',
  progress: 0.62,
  service: ServiceKey.sonarr,
  held: true,
);

final _stuck = _download(
  'Big Buck Bunny',
  'Big.Buck.Bunny.2008.1080p.BluRay',
  id: '3',
  progress: 0.47,
  fault: InFlightFault.stalled,
  stalledSince: _now.subtract(const Duration(hours: 3)),
);

/// A release the arr's delay profile holds: no client has it yet, and the arr
/// says when the delay ends.
final _delayed = _download(
  'Tulsa King · S4 E5',
  'Tulsa.King.S04E05.Dinosaurs.720p.AMZN.WEB-DL',
  id: '6',
  progress: 0,
  queued: true,
  startsIn: const Duration(hours: 3).inSeconds,
  service: ServiceKey.sonarr,
  client: null,
  clientLabel: 'Sonarr',
);

final _queued = _download(
  'Sintel',
  'Sintel.2010.2160p.UHD.BluRay',
  id: '4',
  progress: 0,
  queued: true,
  startsIn: 360,
  client: ServiceKey.sabnzbd,
  clientLabel: 'SABnzbd',
  connectionName: '4K',
);

/// A torrent nobody's arr asked for: it is its client's alone.
final _handAdded = ServiceQueueItem(
  service: ServiceKey.qbittorrent,
  id: '5',
  title: 'ubuntu-24.04.1-desktop-amd64.iso',
  progress: 0.4,
  clientLabel: 'qBittorrent',
  clientService: ServiceKey.qbittorrent,
  etaSeconds: 1500,
  rateBytesPerSecond: 6 * _mb,
);

/// Anna's request for the movie [_sprite] is the download of.
const _annaAsked = SeerrRequest(
  id: 7,
  status: RequestStatus.approved,
  type: 'movie',
  createdAt: '2026-10-09T18:40:00.000Z',
  media: RequestMedia(id: 7, tmdbId: 811631, mediaType: 'movie'),
  requestedBy: RequestedBy(id: 2, displayName: 'Anna'),
);

ArrHistoryEntry _entry(
  String title, {
  required int id,
  required ArrImportOutcome outcome,
  required DateTime at,
  String? fileName,
  String? reason,
  String? connectionName,
  ServiceKey service = ServiceKey.radarr,
}) => ArrHistoryEntry(
  service: service,
  id: id,
  mediaId: id,
  title: title,
  unitId: null,
  detail: null,
  posterUrl: CatalogArt.poster,
  outcome: outcome,
  at: at,
  reason: reason,
  connectionName: connectionName,
  fileName: fileName,
);

/// Rows on the slab they sit on in Activity.
/// One of the household's requests at [stage], asked by [who].
MyRequest _asked(
  String title,
  MyRequestStage stage, {
  required int id,
  String who = 'Anna',
  double? progress,
  Duration? readyIn,
  Duration? arrived,
  Duration? answered,
}) => MyRequest(
  request: SeerrRequest(
    id: id,
    status: RequestStatus.approved,
    type: 'movie',
    createdAt: '2026-10-01T18:40:00.000Z',
    media: RequestMedia(
      id: id,
      tmdbId: 1000 + id,
      mediaType: 'movie',
      title: title,
      posterPath: CatalogArt.tmdbPoster,
    ),
    requestedBy: RequestedBy(id: 2, displayName: who),
  ),
  stage: stage,
  progress: progress,
  readyAround: readyIn == null ? null : _now.add(readyIn),
  arrivedAt: arrived == null ? null : _now.subtract(arrived),
  answeredAt: answered == null ? null : _now.subtract(answered),
);

Widget _slab(List<Widget> rows) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 16),
  child: ActivitySlab(children: rows),
);

String _ago(Duration ago) => _now.subtract(ago).toUtc().toIso8601String();

/// Twelve tracks of one album, imported in one pass.
final _albumTracks = [
  for (var track = 0; track < 12; track++)
    {
      'albumId': 5,
      'eventType': 'trackFileImported',
      'downloadId': 'dl-album',
      'date': _ago(Duration(hours: 2, minutes: track)),
      'sourceTitle': 'Miles.Davis-Kind.of.Blue-1959-FLAC',
      'album': {'id': 5, 'title': 'Kind of Blue'},
      'artist': {'artistName': 'Miles Davis'},
      'quality': {
        'quality': {'name': 'FLAC'},
      },
      'data': {'size': 42 * _mb},
    },
];

/// The grab that sent the album: the release its folded import is named by.
final _albumGrab = {
  'albumId': 5,
  'eventType': 'grabbed',
  'downloadId': 'dl-album',
  'date': _ago(const Duration(hours: 3)),
  'sourceTitle': 'Miles.Davis-Kind.of.Blue-1959-FLAC',
  'album': {'id': 5, 'title': 'Kind of Blue'},
  'artist': {'artistName': 'Miles Davis'},
  'data': {'indexer': 'Indexer A'},
};

final _movieGrab = {
  'movieId': 3,
  'eventType': 'grabbed',
  'downloadId': 'dl-night',
  'date': _ago(const Duration(hours: 4)),
  'sourceTitle': 'Night.Movie.2026.1080p.BluRay.x264',
  'movie': {'title': 'Night Movie', 'year': 2026},
  'quality': {
    'quality': {'name': 'Bluray-1080p'},
  },
  'data': {'indexer': 'Indexer B'},
};

final _episodeImport = {
  'seriesId': 7,
  'eventType': 'downloadFolderImported',
  'downloadId': 'dl-tulsa',
  'date': _ago(const Duration(hours: 8)),
  'sourceTitle': 'Tulsa.King.S04E23.1080p.WEB',
  'series': {'title': 'Tulsa King'},
  'episode': {'seasonNumber': 4, 'episodeNumber': 23, 'title': 'Dinosaurs'},
  'data': {'size': 1200 * _mb},
};

final _failedImport = {
  'movieId': 9,
  'eventType': 'downloadFailed',
  'downloadId': 'dl-tears',
  'date': _ago(const Duration(hours: 7)),
  'sourceTitle': 'Tears.of.Steel.2012.2160p',
  'movie': {'title': 'Tears of Steel', 'year': 2012},
  'data': {'message': 'Unable to parse file'},
};

/// Radarr's Wanted, released and not yet: two out, two not.
final _wantedMovies = [
  {
    'id': 11,
    'title': 'Dune',
    'year': 2021,
    'isAvailable': true,
    'monitored': true,
    'inCinemas': '2026-09-18T00:00:00Z',
    'digitalRelease': '2026-10-06T00:00:00Z',
  },
  {
    'id': 12,
    'title': 'Heat',
    'year': 1995,
    'isAvailable': true,
    'monitored': true,
    'inCinemas': '2026-09-18T00:00:00Z',
  },
  {'id': 13, 'title': 'Blade Runner 3', 'year': 2027, 'monitored': true},
  {
    'id': 14,
    'title': 'Metropolis 2',
    'year': 2027,
    'monitored': false,
    'digitalRelease': '2027-02-02T00:00:00Z',
  },
];

/// Radarr's cutoff unmet: two files below their profile.
final _cutoffMovies = [
  {
    'id': 21,
    'title': 'Sintel',
    'year': 2010,
    'monitored': true,
    'qualityProfileId': 4,
    'movieFile': {
      'size': 4200 * _mb,
      'quality': {
        'quality': {'name': 'HD-720p'},
      },
    },
  },
  {
    'id': 22,
    'title': 'Big Buck Bunny',
    'year': 2008,
    'monitored': true,
    'qualityProfileId': 4,
    'movieFile': {
      'size': 1900 * _mb,
      'quality': {
        'quality': {'name': 'WEBDL-720p'},
      },
    },
  },
];

/// Sonarr's Wanted: episodes of three series, one of them over two seasons.
final _wantedEpisodes = [
  for (final (series, id, seasons, perSeason) in [
    ('Tulsa King', 7, [3, 4], 6),
    ('Cosmos Laundromat', 8, [1], 1),
    ('Sintel Series', 9, [1], 3),
  ])
    for (final season in seasons)
      for (var number = 1; number <= perSeason; number++)
        {
          'seriesId': id,
          'series': {'title': series, 'id': id},
          'seasonNumber': season,
          'episodeNumber': number,
          'title': 'Episode $number',
          'id': id * 100 + season * 10 + number,
          'airDateUtc': '2026-09-01T20:00:00Z',
          'monitored': true,
        },
];

ServiceKey _serviceOf(ServiceType type) => switch (type) {
  ServiceType.music => ServiceKey.lidarr,
  ServiceType.series => ServiceKey.sonarr,
  ServiceType.books => ServiceKey.readarr,
  _ => ServiceKey.radarr,
};

/// One Activity segment of a lazy list, as ArrTabScreen lays them out.
Widget _segment(int index, int count, Widget child) => ActivitySlabSegment(
  first: index == 0,
  last: index == count - 1,
  child: child,
);

Widget _lazyColumn(List<Widget> children) =>
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);

Widget _historyScene(List<ServiceHistoryItem> items) => _lazyColumn([
  ActivitySectionHeading(title: 'Today', meta: '${items.length}'),
  for (final (index, item) in items.indexed)
    _segment(
      index,
      items.length,
      ServiceHistoryRow(
        item: item,
        posterUrl: '',
        service: _serviceOf(item.type),
        instanceId: '',
        divided: index > 0,
      ),
    ),
]);

Widget _wantedScene(
  List<ServiceWantedSection> sections,
  ServiceKey service, {
  bool interactive = true,
}) => _lazyColumn([
  for (final section in sections) ...[
    if (section.title case final title?)
      ActivitySectionHeading(title: title, meta: '${section.items.length}'),
    for (final (index, item) in section.items.indexed)
      _segment(
        index,
        section.items.length,
        ServiceWantedRow(
          item: item,
          posterUrl: '',
          service: service,
          instanceId: '',
          divided: index > 0,
          onAutoSearch: () {},
          onInteractiveSearch: interactive ? () {} : null,
        ),
      ),
  ],
]);

void main() {
  catalogCard(
    'ActivityRows',
    scenes: [
      CatalogScene(
        'ActivityDownloadRow() · moving: the art, the title and the release '
        'in the machine\'s face, which way the bytes go, how far and how '
        'long, how fast, and whose request brought it',
        (_) => _slab([
          ActivityDownloadRow(item: _sprite, now: _now, request: _annaAsked),
        ]),
        width: 390,
      ),
      CatalogScene(
        'ActivityDownloadRow() · two moving rows on one slab: a second '
        'connection of the arr is named, a hairline between them',
        (_) => _slab([
          ActivityDownloadRow(item: _sprite, now: _now, request: _annaAsked),
          ActivityDownloadRow(item: _elephants, now: _now, divided: true),
        ]),
        width: 390,
      ),
      CatalogScene(
        'ActivityDownloadRow() · selected: its page is open beside the list '
        "on a tablet, and the row sits on the room's strong fill",
        (_) => SidePaneScope(
          selected: MediaPaneDownload.selectedFor('1'),
          location: '/activity/downloads',
          child: _slab([
            ActivityDownloadRow(item: _sprite, now: _now, request: _annaAsked),
            ActivityDownloadRow(item: _elephants, now: _now, divided: true),
          ]),
        ),
        width: 440,
      ),
      CatalogScene(
        'ActivityDownloadRow() · stuck: Stuck at 47% in amber, and the '
        'proof, nothing for 3 h, where the speed would be',
        (_) => _slab([ActivityDownloadRow(item: _stuck, now: _now)]),
        width: 390,
      ),
      CatalogScene(
        'ActivityDownloadRow() · stopped on purpose, on Downloads after the '
        'rest: Stopped at 62% in the neutral, no speed',
        (_) => _slab([ActivityDownloadRow(item: _stopped, now: _now)]),
        width: 390,
      ),
      CatalogScene(
        'ActivityDownloadRow.queued() · in Up next: Queued · starts in '
        'about 6 min in blue, which way it will travel',
        (_) => _slab([
          ActivityDownloadRow.queued(
            item: _queued,
            now: _now,
            request: _annaAsked,
          ),
        ]),
        width: 390,
      ),
      CatalogScene(
        'ActivityDownloadRow.queued() · a release the arr holds in a delay '
        'profile: Queued · starts in about 3 h in blue, the arr alone as the '
        'route',
        (_) => _slab([ActivityDownloadRow.queued(item: _delayed, now: _now)]),
        width: 390,
      ),
      CatalogScene(
        'ActivityDownloadRow() · a transfer no arr asked for: its client '
        'alone is the route, no request under it',
        (_) => _slab([ActivityDownloadRow(item: _handAdded, now: _now)]),
        width: 390,
      ),
      CatalogScene(
        'ActivityHistoryRow() · imported, in green, with the file it became '
        'in the machine\'s face; the arr and its connection at the end',
        (_) => _slab([
          ActivityHistoryRow(
            entry: _entry(
              'Spring',
              id: 1,
              outcome: ArrImportOutcome.imported,
              at: _now.subtract(const Duration(hours: 2)),
              fileName: 'Spring (2019).mkv',
              connectionName: '4K',
            ),
          ),
          ActivityHistoryRow(
            entry: _entry(
              'Coffee Run',
              id: 2,
              outcome: ArrImportOutcome.imported,
              at: _now.subtract(const Duration(hours: 4)),
              fileName: 'Coffee Run (2020).mkv',
            ),
            divided: true,
          ),
        ]),
        width: 390,
      ),
      CatalogScene(
        'ActivityHistoryRow() · a download that failed, in amber, with why',
        (_) => _slab([
          ActivityHistoryRow(
            entry: _entry(
              'Tears of Steel',
              id: 3,
              outcome: ArrImportOutcome.failed,
              at: _now.subtract(const Duration(hours: 7)),
              reason: 'Unable to parse file',
            ),
          ),
        ]),
        width: 390,
      ),
      CatalogScene(
        'Text at 200% · a moving row and a stuck row: the route and the '
        'figure each take a line, the title keeps its lines',
        (_) => _slab([
          ActivityDownloadRow(item: _sprite, now: _now, request: _annaAsked),
          ActivityDownloadRow(item: _stuck, now: _now, divided: true),
        ]),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'Text at 200% · Up next and the client\'s own row',
        (_) => _slab([
          ActivityDownloadRow.queued(item: _queued, now: _now),
          ActivityDownloadRow(item: _handAdded, now: _now, divided: true),
        ]),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'Text at 200% · an import with its file and a failure with its '
        'reason',
        (_) => _slab([
          ActivityHistoryRow(
            entry: _entry(
              'Spring',
              id: 1,
              outcome: ArrImportOutcome.imported,
              at: _now.subtract(const Duration(hours: 2)),
              fileName: 'Spring (2019).mkv',
              connectionName: '4K',
            ),
          ),
          ActivityHistoryRow(
            entry: _entry(
              'Tears of Steel',
              id: 3,
              outcome: ArrImportOutcome.failed,
              at: _now.subtract(const Duration(hours: 7)),
              reason: 'Unable to parse file',
            ),
            divided: true,
          ),
        ]),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'EveryoneRequestRow() · the household\'s requests on the Requests '
        'view: where each stands and when in its tone, who asked at the end; '
        'blue on its way, green on the server, neutral a no, amber one that '
        'did not go through',
        (_) => _slab([
          EveryoneRequestRow(
            mine: _asked(
              'Sprite Fright',
              MyRequestStage.downloading,
              id: 1,
              progress: 0.62,
              readyIn: const Duration(minutes: 17),
            ),
            now: _now,
            divided: false,
          ),
          EveryoneRequestRow(
            mine: _asked(
              'Coffee Run',
              MyRequestStage.readyToWatch,
              id: 2,
              arrived: const Duration(hours: 2, minutes: 13),
            ),
            now: _now,
            divided: true,
          ),
          EveryoneRequestRow(
            mine: _asked(
              'Metropolis',
              MyRequestStage.declined,
              id: 3,
              who: 'Luca',
              answered: const Duration(days: 1),
            ),
            now: _now,
            divided: true,
          ),
          EveryoneRequestRow(
            mine: _asked(
              'Cosmos Laundromat',
              MyRequestStage.didNotGoThrough,
              id: 4,
              answered: const Duration(days: 3),
            ),
            now: _now,
            divided: true,
          ),
        ]),
        width: 390,
      ),
      CatalogScene(
        'EveryoneRequestRow(connection:) · a list that holds two Seerrs names '
        'each row\'s under its state; at 200% the lines wrap, none cut',
        (_) => _slab([
          EveryoneRequestRow(
            mine: _asked(
              'Tears of Steel',
              MyRequestStage.onTheServer,
              id: 5,
              arrived: const Duration(days: 27),
            ),
            now: _now,
            divided: false,
            connection: 'Seerr Cabin',
          ),
          EveryoneRequestRow(
            mine: _asked('Sintel', MyRequestStage.onItsWay, id: 6, who: 'Luca'),
            now: _now,
            divided: true,
            connection: 'Seerr Home',
          ),
        ]),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'On the desktop · downloads and what finished on one slab in the '
        'page well',
        (_) => _slab([
          ActivityDownloadRow(item: _sprite, now: _now, request: _annaAsked),
          ActivityDownloadRow(item: _stuck, now: _now, divided: true),
          ActivityHistoryRow(
            entry: _entry(
              'Spring',
              id: 1,
              outcome: ArrImportOutcome.imported,
              at: _now.subtract(const Duration(hours: 2)),
              fileName: 'Spring (2019).mkv',
            ),
            divided: true,
          ),
        ]),
        width: 560,
        platform: CatalogPlatform.desktop,
      ),
      CatalogScene(
        'ServiceHistoryRow() · History, one day: a Lidarr import of twelve '
        'tracks folded into one row under its release, a Radarr grab with its '
        'indexer, a Sonarr episode, and a failure with its reason in amber',
        (_) => _historyScene([
          // One fold per service type, records newest first as the server
          // sends them: the grab sits among the tracks it names.
          ...foldServiceHistory([
            ..._albumTracks,
            _albumGrab,
          ], ServiceType.music),
          ...foldServiceHistory([
            _movieGrab,
            _failedImport,
          ], ServiceType.movies),
          ...foldServiceHistory([_episodeImport], ServiceType.series),
        ]),
        width: 390,
      ),
      CatalogScene(
        'ServiceWantedRow() · Wanted of Radarr, out now and not out yet: the '
        'two headed sections, each row with its date in the words of its '
        'release, a movie with no date, and one unmonitored, the search at '
        'the row\'s end',
        (_) => _wantedScene(
          serviceWantedSections(
            _wantedMovies,
            ServiceType.movies,
            cutoff: false,
            now: _now,
          ),
          ServiceKey.radarr,
        ),
        width: 390,
      ),
      CatalogScene(
        'ServiceWantedRow() · a movie in cinemas on an older payload with '
        'no isAvailable: out now, on its cinemas date, though its digital '
        'date is still ahead',
        (_) => _wantedScene(
          serviceWantedSections(
            const [
              {
                'id': 15,
                'title': 'The Arrival',
                'year': 2026,
                'status': 'incinemas',
                'monitored': true,
                'inCinemas': '2026-09-25T00:00:00Z',
                'digitalRelease': '2026-12-18T00:00:00Z',
              },
            ],
            ServiceType.movies,
            cutoff: false,
            now: _now,
          ),
          ServiceKey.radarr,
        ),
        width: 390,
      ),
      CatalogScene(
        'ServiceWantedRow() · Wanted of Radarr, cutoff unmet: one unheaded '
        'slab, each row with its file quality, size and the profile it is '
        'below',
        (_) => _wantedScene(
          serviceWantedSections(
            _cutoffMovies,
            ServiceType.movies,
            cutoff: true,
            now: _now,
            qualityProfiles: const {4: 'HD-1080p'},
          ),
          ServiceKey.radarr,
        ),
        width: 390,
      ),
      CatalogScene(
        'ServiceWantedRow() · Readarr\'s Wanted: books, each with its author '
        'under it, and the automatic search alone: Readarr has no interactive '
        'release search, so the magnifier runs it rather than opening a menu '
        'of one',
        (_) => _wantedScene(
          serviceWantedSections(
            const [
              {
                'id': 1,
                'title': 'Orbital',
                'author': {'id': 3, 'authorName': 'Samantha Harvey'},
                'releaseDate': '2020-01-01',
              },
              {
                'id': 2,
                'title': 'The Western Wind',
                'author': {'id': 3, 'authorName': 'Samantha Harvey'},
                'quality': {
                  'quality': {'name': 'epub'},
                },
              },
            ],
            ServiceType.books,
            cutoff: true,
            now: _now,
          ),
          ServiceKey.readarr,
          interactive: false,
        ),
        width: 390,
      ),
      CatalogScene(
        'QueueItemTile() + ServiceHistoryRow() · Readarr: a book downloading, '
        'its author under it and its progress bar, and one download that '
        'imported two books folded into one row under the day, counted in '
        'books',
        (_) => _lazyColumn([
          QueueItemTile(
            serviceType: ServiceType.books,
            item: {
              'id': 7,
              'title': 'Orbital.2023.RETAIL.EPUB-XYZ',
              'status': 'downloading',
              'size': 314572800,
              'sizeleft': 125829120,
              'downloadClient': 'qBittorrent',
              'protocol': 'torrent',
              'quality': {
                'quality': {'name': 'EPUB'},
              },
              'book': {'id': 11, 'title': 'Orbital'},
              'author': {'id': 3, 'authorName': 'Samantha Harvey'},
            },
          ),
          _historyScene(
            foldServiceHistory([
              for (final (index, id) in const [(0, 11), (1, 12)])
                {
                  'bookId': id,
                  'authorId': 3,
                  'downloadId': 'dl-books',
                  'eventType': 'bookFileImported',
                  'date': _ago(Duration(minutes: index)),
                  'sourceTitle': 'Book.$id',
                  'book': {
                    'id': id,
                    'title': id == 11 ? 'Orbital' : 'The Fold',
                  },
                  'author': {'id': 3, 'authorName': 'Samantha Harvey'},
                },
            ], ServiceType.books),
          ),
        ]),
        width: 390,
      ),
      CatalogScene(
        'SonarrWantedHierarchy() · Wanted of Sonarr, three series collapsed '
        'in one slab, each with its poster icon and its count of episodes '
        'and seasons',
        (_) => SonarrWantedHierarchy(
          items: _wantedEpisodes,
          service: SonarrService(
            ApiClient(baseUrl: 'http://localhost', apiKey: 'catalog'),
          ),
        ),
        width: 390,
      ),
      CatalogScene(
        'AppEmptyState() · History with nothing in it yet: the words of '
        'Radarr\'s History',
        (_) {
          final words = arrTabEmptyWords(
            ArrTabView.history,
            ServiceType.movies,
            service: ServiceKey.radarr.title,
          );
          return AppEmptyState(
            icon: Symbols.history_rounded,
            title: words.title,
            message: words.message,
          );
        },
        width: 390,
      ),
    ],
  );
}
