@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/presentation/datasets/truenas_dataset_detail_screen.dart';

import 'catalog.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasDataset',
    width: 1328,
    overrides: trueNasCatalogOverrides,
    scenes: [
      CatalogScene(
        'Dataset · tank/media used by an SMB share and two apps: the owner, '
        'the access in words for mode 770, not encrypted',
        (_) => trueNasPhone(
          trueNasShell(
            const TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
          ),
        ),
        width: 390,
        height: 844,
      ),
      CatalogScene(
        'Text at 200% · Dataset: the used-by sentences, the owner and the '
        'access words at twice the reading size; the rows keep their '
        'sentence whole and the page scrolls',
        (_) => trueNasPhone(
          trueNasShell(
            const TrueNasDatasetDetailScreen(datasetId: 'tank/media'),
          ),
        ),
        width: 390,
        height: 844,
        textScale: catalogTextScale,
      ),
    ],
  );
}
