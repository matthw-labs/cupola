import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/platform/browser_opener.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/data/unraid_client.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_view.dart';
import 'package:cupola/features/unraid/presentation/unraid_container_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_disk_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_share_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_system_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_overview_provider.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

import '../../../test_helpers/capability_overrides.dart';
import '../../../test_helpers/capturing_http_adapter.dart';
import '../../../test_helpers/settings_scope.dart';
import '../../../test_helpers/unraid_containers.dart';

const _slot = UnraidDisk(
  id: 'disk:disk1',
  name: 'disk1',
  status: 'DISK_DSBL',
  temp: 47,
  sizeKilobytes: 17179869184,
  device: 'sdb',
  numErrors: 3,
  fsSizeKilobytes: 17179869184,
  fsUsedKilobytes: 8589934592,
  fsFreeKilobytes: 8589934592,
);

final _array = UnraidArray(
  state: 'STARTED',
  usedFraction: 0.5,
  disks: const [_slot],
);

const _drive = UnraidPhysicalDisk(
  id: 'disk:disk1',
  device: '/dev/sdb',
  type: 'HDD',
  name: 'WDC WD40EFRX',
  vendor: 'Western Digital',
  sizeBytes: 4000787030016,
  serial: 'WD-WCC7K1234567',
  interfaceType: 'SATA',
  smartStatus: 'OK',
  temperature: 47,
  isSpinning: true,
);

const _container = UnraidDockerContainer(
  id: 'abc123',
  name: 'radarr',
  state: 'EXITED',
  status: 'Exited (0) 2 days ago',
  autoStart: false,
  condition: UnraidContainerCondition.stopped,
  exitCode: 0,
  age: '2 days ago',
  isUpdateAvailable: true,
  image: 'lscr.io/linuxserver/radarr:latest',
  sizeBytes: 2147483648,
  ports: [
    UnraidContainerPort(
      ip: '0.0.0.0',
      privatePort: 80,
      publicPort: 8080,
      protocol: 'TCP',
    ),
  ],
);

const _share = UnraidShare(
  id: 'share:media',
  name: 'media',
  usedKilobytes: 8000,
  sizeKilobytes: 12000,
  freeKilobytes: 4000,
  comment: 'Movies, series and music',
  cached: false,
  include: ['disk1', 'disk2'],
  allocator: 'highwater',
  splitLevel: 'auto',
  floor: '0',
);

const _services = [
  UnraidService(id: 'service:smb', name: 'SMB', online: true, version: '1.0'),
  UnraidService(id: 'service:docker', name: 'Docker', online: false),
];

const _vars = UnraidVars(
  hostname: 'tower',
  timeZone: 'Europe/Rome',
  useNtp: true,
  ntpServers: ['pool.ntp.org'],
  httpPort: 80,
  httpsPort: 443,
  useSsl: true,
  useSsh: true,
  sshPort: 22,
  useTelnet: false,
  startArray: true,
);

class _Browser implements BrowserOpener {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri url) async {
    opened.add(url);
    return true;
  }

  @override
  Future<void> close() async {}
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  CapabilityGrant grant = const CapabilityGrant.readWrite(),
  CapturingHttpAdapter? adapter,
  bool failVars = false,
  List<UnraidDockerContainer> containers = const [_container],
}) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://unraid.local'))
    ..httpClientAdapter =
        adapter ??
        CapturingHttpAdapter(response: {'data': <String, Object?>{}});
  tester.view.physicalSize = const Size(1000, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.unraid]),
        unraidClientProvider.overrideWithValue(
          UnraidClient(url: 'https://unraid.local', apiKey: 'K', dio: dio),
        ),
        capabilityOverride({'unraid': grant}),
        unraidArrayProvider.overrideWith((ref) async => _array),
        unraidDiskProvider.overrideWith((ref, id) async => _drive),
        unraidDockerProvider.overrideWith(
          () => ScriptedUnraidContainers(() async => containers),
        ),
        unraidSharesProvider.overrideWith((ref) async => const [_share]),
        unraidServicesProvider.overrideWith((ref) async => _services),
        unraidVarsProvider.overrideWith((ref) async {
          if (failVars) throw Exception('offline');
          return _vars;
        }),
        unraidInfoProvider.overrideWith(
          (ref) async => const UnraidInfo(distro: 'Unraid', version: '7.3.5'),
        ),
        browserOpenerProvider.overrideWithValue(_Browser()),
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('the Storage tab', () {
    testWidgets('draws its views bar above the array', (tester) async {
      await _pump(tester, const UnraidScreen.storage());

      expect(find.byType(PageTabs<UnraidView>), findsOneWidget);
      expect(find.text('Array'), findsOneWidget);
      expect(find.text('Shares'), findsOneWidget);
      // Array is the view drawn: its slot, and not a share.
      expect(find.text('Disk 1'), findsOneWidget);
      expect(find.text('media'), findsNothing);
    });

    testWidgets('the Shares view draws the shares', (tester) async {
      await _pump(tester, const UnraidScreen.storage(view: UnraidView.shares));

      expect(find.text('media'), findsOneWidget);
      expect(find.text('Disk 1'), findsNothing);
    });
  });

  group('a slot\'s page', () {
    testWidgets('draws the slot, the errors in amber, and the drive', (
      tester,
    ) async {
      await _pump(tester, const UnraidDiskScreen(diskId: 'disk:disk1'));

      // The title is the slot as Unraid names it.
      expect(find.text('Disk 1'), findsWidgets);
      expect(find.text('WDC WD40EFRX'), findsOneWidget);
      expect(find.text('WD-WCC7K1234567'), findsOneWidget);
      expect(find.text('Passed'), findsOneWidget);
      expect(find.text('HDD${dotSeparator}SATA'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(
        find.text('The drive has reported 3 unrecoverable errors.'),
        findsOneWidget,
      );
      expect(
        find.text('The array has flagged this slot: disabled.'),
        findsOneWidget,
      );
    });

    testWidgets('an id the array does not hold says so', (tester) async {
      await _pump(tester, const UnraidDiskScreen(diskId: 'disk:gone'));

      expect(find.text('This disk is not in the array.'), findsOneWidget);
    });
  });

  group('a container\'s page', () {
    testWidgets('draws the image, the ports, the size and the Update badge', (
      tester,
    ) async {
      await _pump(tester, const UnraidContainerScreen(containerId: 'abc123'));

      expect(find.byType(UpdateBadge), findsOneWidget);
      expect(find.text('lscr.io/linuxserver/radarr:latest'), findsOneWidget);
      expect(find.text('8080'), findsOneWidget);
      expect(find.text('80${dotSeparator}TCP'), findsOneWidget);
      expect(find.textContaining('GB'), findsWidgets);
      // A stopped container offers Start, and no update action anywhere.
      expect(find.widgetWithText(OutlinedButton, 'Start'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Update'), findsNothing);
    });

    testWidgets('an unhealthy container offers Stop on its page', (
      tester,
    ) async {
      final sick = UnraidDockerContainer.fromJson(const {
        'id': 'abc123',
        'names': ['/radarr'],
        'state': 'RUNNING',
        'status': 'Up 2 days (unhealthy)',
        'autoStart': true,
      });
      await _pump(
        tester,
        const UnraidContainerScreen(containerId: 'abc123'),
        containers: [sick],
      );

      expect(find.widgetWithText(OutlinedButton, 'Stop'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Start'), findsNothing);
    });

    testWidgets('a paused container offers no verb on its page', (
      tester,
    ) async {
      final paused = UnraidDockerContainer.fromJson(const {
        'id': 'abc123',
        'names': ['/radarr'],
        'state': 'RUNNING',
        'status': 'Up 2 days (Paused)',
        'autoStart': true,
      });
      await _pump(
        tester,
        const UnraidContainerScreen(containerId: 'abc123'),
        containers: [paused],
      );

      expect(find.widgetWithText(OutlinedButton, 'Start'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, 'Stop'), findsNothing);
    });

    testWidgets('a read-only key dims Start and answers the tap', (
      tester,
    ) async {
      final adapter = CapturingHttpAdapter(
        response: {'data': <String, Object?>{}},
      );
      await _pump(
        tester,
        const UnraidContainerScreen(containerId: 'abc123'),
        grant: const CapabilityGrant.readOnly(),
        adapter: adapter,
      );

      await tester.tap(find.widgetWithText(OutlinedButton, 'Start'));
      await tester.pumpAndSettle();

      expect(
        find.text('This Unraid key can\'t start or stop containers.'),
        findsOneWidget,
      );
      expect(adapter.callCount, 0);
    });
  });

  group('a share\'s page', () {
    testWidgets('draws capacity, placement and the comment, and says read '
        'only', (tester) async {
      await _pump(tester, const UnraidShareScreen(shareId: 'share:media'));

      expect(find.text('highwater'), findsOneWidget);
      expect(find.text('auto'), findsOneWidget);
      expect(find.text('disk1, disk2'), findsOneWidget);
      expect(find.text('None'), findsOneWidget);
      expect(find.text('Movies, series and music'), findsOneWidget);
      expect(find.textContaining('Read only in Cupola'), findsOneWidget);
      // The one measure the row already had stays the same here.
      expect(find.textContaining('67%'), findsOneWidget);
    });
  });

  group('the System tab', () {
    testWidgets('draws the release, the services and the settings, each read '
        'only', (tester) async {
      await _pump(tester, const UnraidSystemScreen());

      expect(find.text('Release'), findsOneWidget);
      expect(find.textContaining('Unraid 7.3.5'), findsOneWidget);
      expect(find.text('SMB'), findsOneWidget);
      expect(find.text('Docker'), findsOneWidget);
      expect(find.textContaining('stopped'), findsWidgets);
      expect(find.text('Hostname'), findsOneWidget);
      expect(find.text('tower${dotSeparator}read only'), findsOneWidget);
      expect(find.text('pool.ntp.org${dotSeparator}read only'), findsOneWidget);
      expect(
        find.text('On${dotSeparator}port 22${dotSeparator}read only'),
        findsOneWidget,
      );
      expect(find.text('80${dotSeparator}read only'), findsOneWidget);
      expect(find.text('Open in Unraid'), findsOneWidget);
    });

    testWidgets('a failed vars read is its own line, not the whole page', (
      tester,
    ) async {
      await _pump(tester, const UnraidSystemScreen(), failVars: true);

      expect(
        find.text(
          'The request to Unraid did not complete, so its settings are not '
          'shown.',
        ),
        findsOneWidget,
      );
      // The services, read separately, are still there.
      expect(find.text('SMB'), findsOneWidget);
    });
  });

  group('the web UI address', () {
    test('keeps the origin, and reads ws as http', () {
      expect(
        unraidWebUiUri('https://tower.lan:8443/graphql?x=1').toString(),
        'https://tower.lan:8443/',
      );
      expect(unraidWebUiUri('ws://tower.lan').toString(), 'http://tower.lan/');
    });

    test('is null when there is no address the browser can open', () {
      expect(unraidWebUiUri(''), isNull);
      expect(unraidWebUiUri('not a url'), isNull);
      expect(unraidWebUiUri('ftp://tower.lan'), isNull);
    });
  });
}
