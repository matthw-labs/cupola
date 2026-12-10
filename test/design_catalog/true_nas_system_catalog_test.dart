@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/truenas/presentation/system/truenas_install_flow.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_hub_screen.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_update_page.dart';

import 'catalog.dart';
import 'truenas_system_world.dart';
import 'truenas_world.dart';

/// The install flow preset to [flow]: the state a refused or late restart
/// leaves behind, drawn without driving a sheet tap through the sheet tree.
class _PresetInstallFlow extends TrueNasInstallFlowNotifier {
  _PresetInstallFlow(this._flow);
  final TrueNasInstallFlow _flow;
  @override
  TrueNasInstallFlow build() => _flow;
}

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
        'Update page, available · on 25.10.6 the 25.10.7 release is offered: '
        'the card reads 25.10.7 is available, then 25.10.6 to 25.10.7, with '
        'Release notes and Download and install',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateAvailableWorld()),
        ],
      ),
      CatalogScene(
        'Update page, install failed · the 25.10.7 install stops on a checksum: '
        'Could not install 25.10.7, the job\'s own sentence, and Retry in the '
        'amber fill',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemInstallFailedWorld()),
        ],
        act: (tester, scene) async {
          await tester.tap(
            find.descendant(
              of: scene,
              matching: find.text('Download and install'),
            ),
          );
          await tester.pump(const Duration(seconds: 3));
        },
      ),
      CatalogScene(
        'Update page, installing · the 25.10.7 install is at 62 percent, a '
        'job the page found on open: Installing 25.10.7 · 62%, a determinate '
        'bar, and Apps and shares keep running.',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateInstallingWorld()),
        ],
      ),
      CatalogScene(
        'Update page, restart to finish · the install is applied: Restart to '
        'finish the update, 25.10.7 is installed, TrueNAS runs 25.10.6 until '
        'it restarts, with Restart now and Later',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateRestartWorld()),
        ],
      ),
      CatalogScene(
        'Update page, restart to finish at 200 percent text · the same card '
        'with its two buttons at twice the text size',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        textScale: 2,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateRestartWorld()),
        ],
      ),
      CatalogScene(
        'Update page, restart refused · TrueNAS answered the reboot by '
        'refusing it: the refusal line over the restart offer, never a '
        'Restarting card waiting for ever',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateRestartRefusedWorld()),
          truenasInstallFlowProvider.overrideWith(
            () => _PresetInstallFlow(
              const TrueNasFlowInstalled(
                version: '25.10.7',
                refusal: '[EACCES] You do not have permission to reboot',
              ),
            ),
          ),
        ],
      ),
      CatalogScene(
        'Update page, restart late · past fifteen minutes without TrueNAS '
        'back: the amber line, and Check again out of the wait',
        (_) => trueNasPhone(trueNasShell(const TrueNasUpdateScreen())),
        width: 390,
        height: 844,
        overrides: [
          trueNasSystemWorldOverride(trueNasSystemUpdateRestartWorld()),
          truenasInstallFlowProvider.overrideWith(
            () => _PresetInstallFlow(
              const TrueNasFlowRestarting(version: '25.10.7', late: true),
            ),
          ),
        ],
      ),
      CatalogScene(
        'Restart sheet · drawn whole, as the question before a restart: the '
        'title Restart TrueNAS now?, the body naming 25.10.7 and what stops, '
        'then Later and Restart now, neutral and never red',
        (_) => trueNasPhone(
          const Align(
            alignment: Alignment.bottomCenter,
            child: TrueNasRestartSheet(version: '25.10.7'),
          ),
        ),
        width: 390,
        height: 520,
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
