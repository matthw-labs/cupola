@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/presentation/system/truenas_system_hub_screen.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';

import 'catalog.dart';
import 'truenas_system_world.dart';
import 'truenas_world.dart';

void main() {
  catalogCard(
    'TrueNasSystem',
    width: 1328,
    overrides: trueNasSystemOverrides,
    scenes: [
      CatalogScene(
        'Settled · the System tab on a phone: every line answered, up to '
        'date, SMB, NFS and SSH on, two valid certificates',
        (_) => trueNasSystemPhone(const TrueNasSystemHubScreen()),
        width: 390,
        height: 1250,
        overrides: [trueNasSystemWorldOverride(trueNasSystemSettledWorld())],
      ),
      CatalogScene(
        'Something to see · an update to 25.10.1 on 25.10, one certificate '
        'expiring in 21 days (amber), and email not set up',
        (_) => trueNasSystemPhone(const TrueNasSystemHubScreen()),
        width: 390,
        height: 1250,
        overrides: [trueNasSystemWorldOverride(trueNasSystemAttentionWorld())],
      ),
      CatalogScene(
        'Update page, check failed · on 25.10 the check answers ENOPKG (no '
        'release on the profile): Status reads Could not check for updates, '
        'and Reason the server sentence with its [ENOPKG] prefix removed',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateFailedWorld()),
        ],
      ),
      CatalogScene(
        'Update page, downloading · on 25.10 the 25.10.1 release is at 40 '
        'percent: Status reads Downloading 25.10.1 · 40%, and nothing sits '
        'under it',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateDownloadingWorld()),
        ],
      ),
      CatalogScene(
        'Reads failed · every value read fails, so each row shows its '
        'description, never an error',
        (_) => trueNasSystemPhone(const TrueNasSystemHubScreen()),
        width: 390,
        height: 1250,
        overrides: [
          trueNasSystemWorldOverride(
            trueNasSystemSettledWorld(),
            unreachable: true,
          ),
        ],
      ),
      CatalogScene(
        'Text at 200% · the settled page at twice the reading size; each row '
        'grows to fit its line',
        (_) => trueNasSystemPhone(const TrueNasSystemHubScreen()),
        width: 390,
        height: 1250,
        textScale: catalogTextScale,
        overrides: [trueNasSystemWorldOverride(trueNasSystemSettledWorld())],
      ),
      CatalogScene(
        'Settled on a desktop window: the rows read in the 720 well',
        (_) => trueNasSystemWindowTab(const TrueNasSystemHubScreen()),
        width: 1328,
        height: 900,
        platform: CatalogPlatform.desktop,
        id: 'system-desktop-1328',
        overrides: [trueNasSystemWorldOverride(trueNasSystemSettledWorld())],
      ),
    ],
  );
}
