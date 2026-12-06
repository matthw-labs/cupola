@Tags(['catalog'])
library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/activity/presentation/widgets/activity_section.dart';
import 'package:cupola/features/activity/presentation/widgets/import_done_card.dart';
import 'package:cupola/features/import/domain/blocked_import.dart';
import 'package:cupola/features/import/domain/manual_import_models.dart';
import 'package:cupola/features/import/presentation/blocked_import_parts.dart';
import 'package:cupola/features/import/presentation/blocked_import_review_page.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/blocked_import_world.dart';
import 'catalog.dart';

final _clear = [
  for (final (season, episode) in cosmosClearEpisodes)
    ManualImportItem.fromJson(cosmosClearFile(season, episode)),
];

final _replacing = {for (final file in _clear) file.path: 'HDTV-720p'};

const _refusedReason = 'Worst track match: 58.7 % vs 60 % [track title]';
const _refusedAlbum = 'Harbor Lights/Low Tide (Anniversary Edition)';

/// Six tracks the arr refused for the same reason: four on the first disc,
/// two on the second.
final _refused = [
  for (final name in [
    '01. Slack Water.flac',
    '02. Undertow.flac',
    '03. Low Tide.flac',
    '04. Driftwood.flac',
  ])
    ManualImportItem.fromJson({
      'path': '$_refusedAlbum/CD1/$name',
      'rejections': [
        {'reason': _refusedReason, 'type': 'permanent'},
      ],
    }),
  for (final name in ['01. Last Ferry.flac', '02. Pier Lights.flac'])
    ManualImportItem.fromJson({
      'path': '$_refusedAlbum/CD2 Live at the Pier/$name',
      'rejections': [
        {'reason': _refusedReason, 'type': 'permanent'},
      ],
    }),
];

BlockedImportRefusedGroup _refusedGroup({Set<String> selected = const {}}) =>
    BlockedImportRefusedGroup(
      service: ServiceKey.lidarr,
      reasons: const [_refusedReason],
      files: _refused,
      selected: selected,
      onToggle: (_, _) {},
      onAll: (_, _) {},
    );

ManualImportItem _tape(int n) => ManualImportItem.fromJson(cosmosTapeFile(n));

/// The third tape, placed on S1 E3 by the user.
final _placed = ManualImportItem.fromJson({
  ...cosmosTapeFile(3),
  'seasonNumber': 1,
  'episodes': [
    {'id': 2103, 'seasonNumber': 1, 'episodeNumber': 3, 'title': 'Episode 3'},
  ],
  'rejections': const [],
});

ManualImportCommandStatus _command(String status) =>
    ManualImportCommandStatus.fromJson({
      'id': 41,
      'name': 'ManualImport',
      'status': status,
      if (status == 'failed')
        'exception':
            'Destination already exists. '
            '/mnt/tank/media/series/Cosmos Laundromat/Season 01',
    });

ImportReport _report(String status) => (
  service: ServiceKey.sonarr,
  instanceId: blockedImportConnection,
  command: _command(status),
  endedAt: null,
  files: _clear,
  replacing: _replacing,
);

Widget _needYou({bool openFirst = true}) => ActivitySlab(
  children: [
    BlockedImportNeedYouRow(
      service: ServiceKey.sonarr,
      item: _tape(1),
      kind: NeedYouKind.episode,
      selected: false,
      open: openFirst,
      onOpen: () {},
      onPlaced: () {},
    ),
    BlockedImportNeedYouRow(
      service: ServiceKey.sonarr,
      item: _tape(2),
      kind: NeedYouKind.episode,
      selected: false,
      open: false,
      onOpen: () {},
      onPlaced: () {},
      divided: true,
    ),
    BlockedImportNeedYouRow(
      service: ServiceKey.sonarr,
      item: _placed,
      kind: NeedYouKind.episode,
      selected: true,
      open: false,
      onOpen: () {},
      onPlaced: () {},
      divided: true,
    ),
  ],
);

/// The Review of the first [count] blocked downloads, reading: the reads of
/// the downloads in [held] never answer, so the page stays on its wait.
FakeBlockedImportService _reading(int count, {required int held}) {
  final fake = FakeBlockedImportService();
  for (final (season, episode)
      in cosmosClearEpisodes.take(count).skip(count - held)) {
    fake.holds[cosmosDownloadId(season, episode)] = Completer<void>();
  }
  return fake;
}

/// The page's clock, read as it is drawn: the sheet's scenes share one clock,
/// so one scene's act moves them all. Three seconds more puts the reading at
/// twelve, past the explanation's ten.
Future<void> _twelveSeconds(WidgetTester tester, Finder scene) async {
  for (var second = 0; second < 3; second++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  catalogCard(
    'ImportReview',
    scenes: [
      CatalogScene(
        'BlockedImportReviewPage() · reading the files of 5 downloads, none '
        'read yet: the sentence, `0 of 5 read · 0:12` on one line, the '
        'explanation, Cancel',
        (_) => const BlockedImportReviewPage(
          service: ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        ),
        width: 390,
        height: 844,
        overrides: blockedImportOverrides(
          _reading(5, held: 5),
          queue: cosmosBlockedQueue().take(5).toList(),
        ),
        act: _twelveSeconds,
      ),
      CatalogScene(
        'BlockedImportReviewPage() · reading the files of 5 downloads, 3 of 5 '
        'read: the count and the clock on one line',
        (_) => const BlockedImportReviewPage(
          service: ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        ),
        width: 390,
        height: 844,
        overrides: blockedImportOverrides(
          _reading(5, held: 2),
          queue: cosmosBlockedQueue().take(5).toList(),
        ),
      ),
      CatalogScene(
        'BlockedImportReviewPage() · reading the files of 1 download: the '
        'sentence in the singular, no count',
        (_) => const BlockedImportReviewPage(
          service: ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        ),
        width: 390,
        height: 844,
        overrides: blockedImportOverrides(
          _reading(1, held: 1),
          queue: cosmosBlockedQueue().take(1).toList(),
        ),
      ),
      CatalogScene(
        'BlockedImportReviewPage() · Review 18 imports: the sentence, Why?, '
        'the jump between the two parts, twelve clear matches selected, and '
        'the bar',
        (_) => const BlockedImportReviewPage(
          service: ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        ),
        width: 390,
        height: 844,
        overrides: blockedImportOverrides(FakeBlockedImportService()),
      ),
      CatalogScene(
        'BlockedImportReviewPage() · nothing left to import: Sonarr took what '
        'the pack had and keeps it queued for the rest; Remove download',
        (_) => const BlockedImportReviewPage(
          service: ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        ),
        width: 390,
        height: 844,
        overrides: blockedImportOverrides(
          spentPackService(),
          queue: spentPackQueue(),
        ),
      ),
      CatalogScene(
        'BlockedImportReviewPage() · nothing left to import: a download that '
        'held only a sample, so nothing went in; Remove download',
        (_) => const BlockedImportReviewPage(
          service: ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        ),
        width: 390,
        height: 844,
        overrides: blockedImportOverrides(
          sampleOnlyService(),
          queue: sampleOnlyQueue(),
        ),
      ),
      CatalogScene(
        'BlockedImportReviewPage() · Sonarr grabbed S1 E1 and the file is '
        'S1 E3: the sentence for what Sonarr 4 says',
        (_) => const BlockedImportReviewPage(
          service: ServiceKey.sonarr,
          instanceId: blockedImportConnection,
        ),
        width: 390,
        height: 844,
        overrides: blockedImportOverrides(
          wrongEpisodeService(),
          queue: wrongEpisodeQueue(),
        ),
      ),
      CatalogScene(
        "BlockedImportWhy() · open: what Sonarr says, word for word, and the "
        'same in plain words',
        (_) => BlockedImportWhy(
          service: ServiceKey.sonarr,
          messages: const [cosmosMessage],
          plain: blockedImportPlainWords(
            ServiceKey.sonarr,
            BlockedImportCause.namesDontMatch,
            title: 'Cosmos Laundromat',
            total: 18,
            unnamed: 6,
          ),
        ),
        width: 390,
      ),
      CatalogScene(
        'BlockedImportClearGroup() · the clear files of one title: what they '
        'bring and replace, Clear all, a row per episode in ink',
        (_) => BlockedImportClearGroup(
          service: ServiceKey.sonarr,
          title: 'Cosmos Laundromat',
          files: _clear.take(4).toList(),
          selected: {for (final file in _clear.take(3)) file.path},
          replacing: _replacing,
          onToggle: (_, _) {},
          onAll: (_, _) {},
        ),
        width: 390,
      ),
      CatalogScene(
        'BlockedImportNeedYouRow() · open on its series, season and episode; '
        'one waiting; one the user placed',
        (_) => _needYou(),
        width: 390,
      ),
      CatalogScene(
        'BlockedImportBar() · six left for later, then one picked by the user',
        (_) => const Column(
          children: [
            BlockedImportBar(
              line: '6 left for later',
              label: 'Import 12 clear matches',
              onImport: _noop,
            ),
            SizedBox(height: 12),
            BlockedImportBar(
              line: '12 clear · 1 picked by you',
              label: 'Import 13 selected',
              onImport: _noop,
            ),
          ],
        ),
        width: 390,
      ),
      CatalogScene(
        'ImportDoneCard() · running: blue, read again every two seconds',
        (_) => ActivitySlab(
          children: [ImportDoneCard(report: _report('started'))],
        ),
        width: 390,
      ),
      CatalogScene(
        'ImportDoneCard(whole: true) · done: what went in, the episodes on a '
        'grid, the step in quality, Open in library',
        (_) => ActivitySlab(
          children: [ImportDoneCard(report: _report('completed'), whole: true)],
        ),
        width: 390,
      ),
      CatalogScene(
        "ImportDoneCard() · failed: a fault, Sonarr's words behind Why?, Retry",
        (_) =>
            ActivitySlab(children: [ImportDoneCard(report: _report('failed'))]),
        width: 390,
      ),
      CatalogScene(
        'Text at 200% · a row open on its choice',
        (_) => _needYou(),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'BlockedImportRefusedGroup() · six refused tracks in two folders, '
        'nothing added: one reason in mono, Add all, the folder names in '
        'tertiary mono',
        (_) => _refusedGroup(),
        width: 390,
      ),
      CatalogScene(
        'BlockedImportRefusedGroup() · every track added: Leave all out, the '
        'marks filled in the primary ink',
        (_) =>
            _refusedGroup(selected: {for (final file in _refused) file.path}),
        width: 390,
      ),
      CatalogScene(
        'Text at 200% · the refused group: Add all stands under its title',
        (_) => _refusedGroup(),
        width: 390,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'On the desktop · the clear files and the bar in the page well',
        (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BlockedImportClearGroup(
              service: ServiceKey.sonarr,
              title: 'Cosmos Laundromat',
              files: _clear.take(3).toList(),
              selected: {for (final file in _clear.take(3)) file.path},
              replacing: _replacing,
              onToggle: (_, _) {},
              onAll: (_, _) {},
            ),
            const SizedBox(height: 12),
            const BlockedImportBar(
              line: '6 left for later',
              label: 'Import 12 clear matches',
              onImport: _noop,
            ),
          ],
        ),
        width: 560,
        platform: CatalogPlatform.desktop,
      ),
    ],
  );
}

void _noop() {}
