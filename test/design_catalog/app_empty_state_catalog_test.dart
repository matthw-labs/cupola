@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/app_empty_state.dart';
import 'package:cupola/features/activity/presentation/activity_blocklist_page.dart';
import 'package:cupola/features/activity/presentation/activity_provider.dart';

import 'catalog.dart';

// What a service page hands these widgets: its accent, which is the lamp.
const _sonarr = AppColors.lamp;

void main() {
  catalogCard(
    'AppEmptyState',
    scenes: [
      CatalogScene(
        'AppEmptyState() · full, neutral well, with an action',
        (_) => AppEmptyState(
          icon: Symbols.search_off_rounded,
          title: 'No results',
          message: 'Try a different title or spelling.',
          action: FilledButton(
            onPressed: () {},
            child: const Text('Clear search'),
          ),
        ),
        width: 320,
      ),
      CatalogScene(
        'AppEmptyState.compact(accentColor:) · smaller, a lamp-tinted well '
        '(a service\'s accent is the lamp)',
        (_) => const AppEmptyState.compact(
          icon: Symbols.tv_rounded,
          title: 'No seasons yet',
          message: 'Sonarr lists nothing under Specials yet.',
          accentColor: _sonarr,
        ),
        width: 280,
      ),
      CatalogScene(
        'AppEmptyState.inline · one left-aligned line beside a small glyph, no '
        'action: for an expected absence, not a failure',
        (_) => const AppEmptyState.inline(
          icon: Symbols.info_rounded,
          title: 'Nothing trusted yet',
          message: 'No certificates have been pinned for this connection.',
        ),
        width: 340,
      ),
      CatalogScene(
        'Text at 200% · full, compact and inline, at twice the reading size',
        (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppEmptyState(
              icon: Symbols.search_off_rounded,
              title: 'No results',
              message: 'Try a different title or spelling.',
              action: FilledButton(
                onPressed: () {},
                child: const Text('Clear search'),
              ),
            ),
            const AppEmptyState.compact(
              icon: Symbols.tv_rounded,
              title: 'No seasons yet',
              message: 'Sonarr lists nothing under Specials yet.',
              accentColor: _sonarr,
            ),
            const AppEmptyState.inline(
              icon: Symbols.info_rounded,
              title: 'Nothing trusted yet',
              message: 'No certificates have been pinned for this connection.',
            ),
          ],
        ),
        width: 340,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'A long title and message · the full state on a 280pt phone',
        (_) => const AppEmptyState(
          icon: Symbols.movie_filter_rounded,
          title: 'Nothing matches the filters you have chosen',
          message:
              'Clear one of the quality, language or release group filters, or '
              'widen the date range, and the movies that were hidden come back.',
        ),
        width: 280,
      ),
      CatalogScene(
        'The Blocklist, nothing blocked · the empty state says what puts a '
        'release there, in the words of the page',
        (_) => const ActivityBlocklistPage(),
        width: 390,
        height: 640,
        overrides: [
          globalBlocklistItemsProvider.overrideWith(
            (ref) async => const ActivityFeed.empty(),
          ),
        ],
      ),
    ],
  );
}
