import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/data/unraid_client.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_view.dart';
import 'package:cupola/features/unraid/presentation/unraid_capability.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';
import 'package:cupola/features/unraid/presentation/unraid_screen.dart';

import '../../../test_helpers/capability_overrides.dart';
import '../../../test_helpers/capturing_http_adapter.dart';
import '../../../test_helpers/fixtures.dart';
import '../../../test_helpers/settings_scope.dart';
import '../../../test_helpers/tooltip_finders.dart';
import '../../../test_helpers/unraid_containers.dart';

const _array = UnraidArray(
  state: 'STARTED',
  usedFraction: 0.42,
  disks: [
    UnraidDisk(
      name: 'disk1',
      status: 'DISK_OK',
      temp: 38,
      sizeKilobytes: 17179869184,
      device: 'sdb',
      numErrors: 0,
    ),
    UnraidDisk(name: 'parity', status: 'DISK_OK', temp: null),
    UnraidDisk(
      name: 'disk2',
      status: 'DISK_DSBL',
      temp: 41,
      sizeKilobytes: 17179869184,
      device: 'sdc',
      numErrors: 3,
    ),
  ],
  parityCheck: UnraidParityCheck(
    status: 'RUNNING',
    progress: 42,
    errors: 0,
    speed: '146.5',
    running: true,
    correcting: false,
  ),
);

const _containers = [
  UnraidDockerContainer(
    id: 'a1',
    name: 'immich',
    state: 'RUNNING',
    status: 'Up 3 days',
    autoStart: true,
    condition: UnraidContainerCondition.running,
    exitCode: null,
    age: 'Up 3 days',
  ),
];

const _vms = [UnraidVm(id: 'vm:1', name: 'Home Assistant', state: 'RUNNING')];

const _archived = UnraidNotifications(
  unread: UnraidNotificationCounts(info: 0, warning: 1, alert: 0, total: 1),
  archived: UnraidNotificationCounts(info: 1, warning: 0, alert: 0, total: 1),
  items: [
    UnraidNotification(
      id: 'notification:2',
      title: 'Parity check finished',
      subject: 'Parity check finished',
      description: 'No errors found',
      importance: 'INFO',
      type: 'ARCHIVE',
    ),
  ],
);

const _notifications = UnraidNotifications(
  unread: UnraidNotificationCounts(info: 0, warning: 1, alert: 0, total: 1),
  archived: UnraidNotificationCounts(info: 0, warning: 0, alert: 0, total: 0),
  items: [
    UnraidNotification(
      id: 'notification:1',
      title: 'Disk warm',
      subject: 'disk1',
      description: 'disk1 reached 47 C',
      importance: 'WARNING',
      type: 'UNREAD',
    ),
  ],
);

const _shares = [
  UnraidShare(
    id: 'share:1',
    name: 'media',
    usedKilobytes: 400,
    sizeKilobytes: 1000,
  ),
];

/// Every write the page can make lands on this adapter, so a gated tap is
/// proved to have reached nothing.
CapturingHttpAdapter _adapter() => CapturingHttpAdapter(
  response: {
    'data': {
      'vm': {'start': true, 'stop': true, 'resume': true},
      'archiveNotification': {'id': 'notification:1'},
    },
  },
);

/// Holds every mutation open until [gate] completes, so a second tap lands
/// while the first write is still in flight, as on a slow NAS or VPN.
class _DelayedMutationAdapter extends CapturingHttpAdapter {
  _DelayedMutationAdapter()
    : super(response: jsonFixtureMap('unraid/docker_start.json'));

  final gate = Completer<void>();
  var mutations = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    // Dio hands the adapter the encoded body as a stream, so the document is
    // read out of it (and handed on, buffered) rather than off `options.data`.
    final bytes = requestStream == null
        ? const <int>[]
        : await requestStream.expand((chunk) => chunk).toList();
    if (utf8.decode(bytes, allowMalformed: true).contains('mutation')) {
      mutations++;
      await gate.future;
    }
    return super.fetch(
      options,
      Stream.value(Uint8List.fromList(bytes)),
      cancelFuture,
    );
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  UnraidSection? failingSection,
  bool failingShares = false,
  CapabilityGrant grant = const CapabilityGrant.unknown(),
  CapturingHttpAdapter? adapter,
  UnraidArray array = _array,
  List<UnraidDockerContainer> containers = _containers,
  List<UnraidVm> vms = _vms,
  UnraidNotifications notifications = _notifications,
  void Function()? onDockerRead,
}) async {
  final dio = Dio(BaseOptions(baseUrl: 'https://unraid.local'))
    ..httpClientAdapter = adapter ?? _adapter();
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...await settingsScopeOverrides(configured: const [ServiceKey.unraid]),
        // Both documents are answered whichever half is under test, so a half
        // that reached for the other one's data would show up as content rather
        // than as an error state.
        unraidArrayProvider.overrideWith((ref) async => array),
        unraidDockerProvider.overrideWith(
          () => ScriptedUnraidContainers(() async {
            onDockerRead?.call();
            return containers;
          }),
        ),
        unraidClientProvider.overrideWithValue(
          UnraidClient(url: 'https://unraid.local', apiKey: 'K', dio: dio),
        ),
        // The first Unraid connection takes the service's route param as id.
        capabilityOverride({'unraid': grant}),
        unraidVmsProvider.overrideWith((ref) async {
          if (failingSection == UnraidSection.vms) throw Exception('offline');
          return vms;
        }),
        unraidNotificationsProvider.overrideWith((ref) async {
          if (failingSection == UnraidSection.notifications) {
            throw Exception('offline');
          }
          return notifications;
        }),
        unraidArchivedNotificationsProvider.overrideWith(
          (ref) async => _archived,
        ),
        unraidSharesProvider.overrideWith((ref) async {
          if (failingShares) throw Exception('offline');
          return _shares;
        }),
        // A running check would arm the five-second poll; the catalog and the
        // tests draw one read.
        unraidParityPollProvider.overrideWith((ref) {}),
        serviceKpiProvider(ServiceKey.unraid).overrideWith(
          (ref) async => const [
            ServiceKpi(
              label: 'Used',
              value: '42%',
              icon: Symbols.storage_rounded,
            ),
          ],
        ),
        serviceSummaryProvider(ServiceKey.unraid).overrideWith(
          (ref) async => const ServiceSummary(
            service: ServiceKey.unraid,
            status: ServiceSummaryStatus.online,
            host: 'tower.lan',
            version: '7.2.0',
          ),
        ),
      ],
      child: MaterialApp(home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

/// The two halves of what was one Unraid page, asserted on the screens.
///
/// `router_test.dart` proves each tab mounts the constructor it names; this
/// proves the constructors draw different things. A split whose two halves both
/// render everything is a split in name only, and no route assertion would say
/// so.
void main() {
  testWidgets('the Array half draws the disks and not the containers', (
    tester,
  ) async {
    await _pump(tester, const UnraidScreen.storage());

    expect(find.text('Disk 1'), findsOneWidget);
    expect(find.text('immich'), findsNothing);
    // No tab root prints its own heading: the tab bar names the place.
    expect(find.text('Array disks'), findsNothing);
  });

  testWidgets('the Docker half draws the containers and not the disks', (
    tester,
  ) async {
    await _pump(tester, const UnraidScreen.docker());

    expect(find.text('immich'), findsOneWidget);
    expect(find.text('Disk 1'), findsNothing);
    expect(find.text('Containers'), findsNothing);
  });

  testWidgets('neither half repeats the readouts', (tester) async {
    // `ServiceKpiPeek` sat on the single page because the single page was the
    // service. Under the tab model the Overview carries them, and a section tab
    // drawing them too would be the same figures twice in one scroll.
    for (final screen in const [
      UnraidScreen.storage(),
      UnraidScreen.docker(),
    ]) {
      await _pump(tester, screen);
      expect(find.byType(ServiceKpiPeek), findsNothing, reason: '$screen');
    }
  });

  testWidgets('VMs, Notifications and Shares render separate documents', (
    tester,
  ) async {
    await _pump(tester, const UnraidScreen.vms());
    expect(find.text('Home Assistant'), findsOneWidget);
    expect(find.text('Disk warm'), findsNothing);

    await _pump(tester, const UnraidScreen.notifications());
    expect(find.text('Disk warm'), findsOneWidget);
    expect(find.text('media'), findsNothing);

    await _pump(tester, const UnraidScreen.storage(view: UnraidView.shares));
    expect(find.text('media'), findsOneWidget);
    expect(find.text('40% used'), findsOneWidget);
  });

  testWidgets('each new document owns an explicit remote-error state', (
    tester,
  ) async {
    await _pump(
      tester,
      const UnraidScreen.vms(),
      failingSection: UnraidSection.vms,
    );
    // An error nobody can attribute is a fault that answered, not silence:
    // the words say so rather than blaming reachability.
    expect(
      find.text(
        'The request to Unraid did not complete, so its virtual machines '
        'are not shown.',
      ),
      findsOneWidget,
    );

    await _pump(
      tester,
      const UnraidScreen.notifications(),
      failingSection: UnraidSection.notifications,
    );
    expect(
      find.text(
        'The request to Unraid did not complete, so its notifications are '
        'not shown.',
      ),
      findsOneWidget,
    );

    await _pump(
      tester,
      const UnraidScreen.storage(view: UnraidView.shares),
      failingShares: true,
    );
    expect(
      find.text(
        'The request to Unraid did not complete, so its shares are not shown.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a spun-down slot says so instead of reading 0 °C', (
    tester,
  ) async {
    // The parity slot above reports no temperature. A missing figure rendered
    // as a number is the one failure this screen cannot recover from: 0 °C is a
    // reading, and nobody would doubt it.
    await _pump(tester, const UnraidScreen.storage());

    expect(find.textContaining('spun down'), findsOneWidget);
    expect(find.textContaining('0°C'), findsNothing);
  });

  group('the parity check', () {
    testWidgets('a running one shows its progress, its speed and its errors, '
        'with Pause and Cancel', (tester) async {
      await _pump(tester, const UnraidScreen.storage());

      expect(find.text('Checking parity 42%'), findsOneWidget);
      // The rate is written with a no-break space and a word joiner after the
      // slash (`withUnit`), so the figure is what is matched.
      expect(find.textContaining('146.5'), findsOneWidget);
      expect(find.textContaining('no errors so far'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Pause'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Cancel check'),
        findsOneWidget,
      );
      // A check that is running is not started again.
      expect(find.widgetWithText(OutlinedButton, 'Start check'), findsNothing);
    });

    testWidgets('paused offers Resume and says where it stopped', (
      tester,
    ) async {
      await _pump(
        tester,
        const UnraidScreen.storage(),
        array: const UnraidArray(
          state: 'STARTED',
          usedFraction: 0.5,
          disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
          parityCheck: UnraidParityCheck(
            status: 'PAUSED',
            progress: 42,
            paused: true,
          ),
        ),
      );

      expect(find.text('Parity check stopped at 42%'), findsOneWidget);
      expect(find.text('Resume picks it up where it stopped.'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Resume'), findsOneWidget);
    });

    testWidgets('a finished check reads its day, its length and its errors', (
      tester,
    ) async {
      await _pump(
        tester,
        const UnraidScreen.storage(),
        array: const UnraidArray(
          state: 'STARTED',
          usedFraction: 0.5,
          disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
          parityCheck: UnraidParityCheck(
            status: 'COMPLETED',
            progress: 100,
            errors: 2,
            durationSeconds: 4 * 3600,
            date: null,
          ),
        ),
      );

      expect(find.text('Parity check'), findsOneWidget);
      expect(find.textContaining('4\u00A0h'), findsOneWidget);
      // Errors are a clause of their own, and the sentence is the same.
      expect(find.textContaining('2 errors found'), findsOneWidget);
      expect(
        find.widgetWithText(OutlinedButton, 'Start check'),
        findsOneWidget,
      );
    });

    testWidgets('Start asks first, with corrections off, and sends the '
        'switch as it was left', (tester) async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('unraid/parity_check.json'),
      );
      await _pump(
        tester,
        const UnraidScreen.storage(),
        adapter: adapter,
        array: const UnraidArray(
          state: 'STARTED',
          usedFraction: 0.5,
          disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
          parityCheck: UnraidParityCheck(status: 'NEVER_RUN'),
        ),
      );

      expect(find.text('No check has run yet'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Start check'));
      await tester.pumpAndSettle();

      expect(find.text('Start a parity check?'), findsOneWidget);
      expect(find.text('Write corrections to parity'), findsOneWidget);
      // Off by default: a check that only reads is the reversible choice.
      final option = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'Write corrections to parity'),
      );
      expect(option.value, isFalse);

      await tester.tap(find.widgetWithText(FilledButton, 'Start check'));
      await tester.pumpAndSettle();

      final body = adapter.lastBody as Map<String, dynamic>;
      expect(body['query'], contains('start(correct:'));
      expect(body['variables'], {'correct': false});
    });

    testWidgets('a read-only key dims Start and names the scope', (
      tester,
    ) async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('unraid/parity_check.json'),
      );
      await _pump(
        tester,
        const UnraidScreen.storage(),
        adapter: adapter,
        grant: const CapabilityGrant.readOnly(),
        array: const UnraidArray(
          state: 'STARTED',
          usedFraction: 0.5,
          disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
          parityCheck: UnraidParityCheck(status: 'NEVER_RUN'),
        ),
      );

      expect(find.text(unraidArrayCopy.answered), findsOneWidget);
      final start = find.widgetWithText(OutlinedButton, 'Start check');
      expect(
        tester.getSemantics(start),
        isSemantics(
          hint: unraidArrayCopy.hint,
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(
        find.text('This Unraid key can\'t run a parity check.'),
        findsOneWidget,
      );
      expect(find.text('Start a parity check?'), findsNothing);
      expect(adapter.callCount, 0);
    });
  });

  group('a container row', () {
    testWidgets('a running one can be stopped, after the question', (
      tester,
    ) async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('unraid/docker_start.json'),
      );
      await _pump(tester, const UnraidScreen.docker(), adapter: adapter);

      await tester.tap(find.byUiTooltip('stop immich'));
      await tester.pumpAndSettle();

      expect(find.text('Stop immich?'), findsOneWidget);
      expect(
        find.text('It stops serving until you start it again.'),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(FilledButton, 'Stop container'));
      await tester.pumpAndSettle();

      final body = adapter.lastBody as Map<String, dynamic>;
      expect(body['query'], contains(r'stop(id: $id)'));
      expect(body['variables'], {'id': 'a1'});
    });

    testWidgets('a stopped one starts at one tap, and the row is redrawn from '
        'the reply', (tester) async {
      final stopped = UnraidDockerContainer.fromJson(const {
        'id': 'def456',
        'names': ['/sonarr'],
        'state': 'EXITED',
        'status': 'Exited (0) 2 days ago',
        'autoStart': false,
      });
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('unraid/docker_start.json'),
      );
      await _pump(
        tester,
        const UnraidScreen.docker(),
        adapter: adapter,
        containers: [stopped],
      );

      expect(find.textContaining('stopped on purpose'), findsOneWidget);
      await tester.tap(find.byUiTooltip('start sonarr'));
      await tester.pumpAndSettle();

      // No confirmation: a start interrupts nothing.
      expect(find.byType(AlertDialog), findsNothing);
      // The row now says what the mutation answered, not what the old list
      // said: running again, and two seconds old.
      expect(find.textContaining('2 seconds'), findsOneWidget);
      expect(find.text('stopped on purpose'), findsNothing);
    });

    testWidgets('a second tap while the write is in flight sends '
        'nothing', (tester) async {
      final stopped = UnraidDockerContainer.fromJson(const {
        'id': 'def456',
        'names': ['/sonarr'],
        'state': 'EXITED',
        'status': 'Exited (0) 2 days ago',
        'autoStart': false,
      });
      final adapter = _DelayedMutationAdapter();
      await _pump(
        tester,
        const UnraidScreen.docker(),
        adapter: adapter,
        containers: [stopped],
      );

      await tester.tap(find.byUiTooltip('start sonarr'));
      // Let the write reach the held adapter.
      await tester.pumpAndSettle();
      // The first tap appears to do nothing for seconds on a slow server;
      // the second tap must not send the mutation again.
      await tester.tap(find.byUiTooltip('start sonarr'));
      await tester.pumpAndSettle();

      expect(adapter.mutations, 1);

      adapter.gate.complete();
      await tester.pumpAndSettle();

      expect(adapter.mutations, 1);
      // Settled and redrawn from the reply: the row now offers Stop.
      expect(find.byUiTooltip('stop sonarr'), findsOneWidget);
    });

    testWidgets('an outcome nobody saw is read back before the control is '
        'offered again', (tester) async {
      // A 500 is a write that may have landed: the app reads the list before it
      // lets the user press the same button again.
      final adapter = CapturingHttpAdapter(
        statusCode: 500,
        response: {
          'errors': [
            {'message': 'Docker socket unavailable'},
          ],
        },
      );
      var reads = 0;
      await _pump(
        tester,
        const UnraidScreen.docker(),
        adapter: adapter,
        onDockerRead: () => reads++,
      );
      expect(reads, 1);

      await tester.tap(find.byUiTooltip('stop immich'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Stop container'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not stop immich'), findsOneWidget);
      // One write that may have landed, and then the read-back it owes: the
      // list is read again before the control is offered a second time.
      expect(reads, 2);
    });

    testWidgets('a container with an update waiting wears the badge, and '
        'nothing to press', (tester) async {
      final waiting = UnraidDockerContainer.fromJson(const {
        'id': 'def456',
        'names': ['/sonarr'],
        'state': 'RUNNING',
        'status': 'Up 3 days',
        'autoStart': true,
        'isUpdateAvailable': true,
      });
      await _pump(tester, const UnraidScreen.docker(), containers: [waiting]);

      expect(find.byType(UpdateBadge), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
    });

    testWidgets('an unhealthy one offers Stop, and a paused one offers '
        'nothing', (tester) async {
      UnraidDockerContainer container(String name, String status) =>
          UnraidDockerContainer.fromJson({
            'id': name,
            'names': ['/$name'],
            'state': 'RUNNING',
            'status': status,
            'autoStart': true,
          });
      await _pump(
        tester,
        const UnraidScreen.docker(),
        containers: [
          container('bazarr', 'Up 2 days (unhealthy)'),
          container('lidarr', 'Up 2 days (Paused)'),
        ],
      );

      // Up but sick: this container is running, so Stop is the verb and no
      // Start is offered for a container that never went down.
      expect(find.byUiTooltip('stop bazarr'), findsOneWidget);
      expect(find.byUiTooltip('start bazarr'), findsNothing);
      // Paused: the floor API has no unpause, so neither verb is offered.
      expect(find.byUiTooltip('start lidarr'), findsNothing);
      expect(find.byUiTooltip('stop lidarr'), findsNothing);
    });

    testWidgets('an empty list is a card, not a sentence', (tester) async {
      await _pump(tester, const UnraidScreen.docker(), containers: const []);

      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.text('No containers'), findsOneWidget);
    });
  });

  group('a VM row', () {
    testWidgets('a running one offers Stop, Restart and Force stop', (
      tester,
    ) async {
      await _pump(tester, const UnraidScreen.vms());

      await tester.tap(find.byUiTooltip('Actions for Home Assistant'));
      await tester.pumpAndSettle();

      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Restart'), findsOneWidget);
      expect(find.text('Force stop'), findsOneWidget);
      expect(find.text('Start'), findsNothing);
    });

    testWidgets('Force stop always asks, and says it is like the plug', (
      tester,
    ) async {
      final adapter = _adapter();
      await _pump(tester, const UnraidScreen.vms(), adapter: adapter);

      await tester.tap(find.byUiTooltip('Actions for Home Assistant'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Force stop'));
      await tester.pumpAndSettle();

      expect(find.text('Force stop Home Assistant?'), findsOneWidget);
      expect(
        find.text(
          'It is like pulling the plug: anything running inside it is lost.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a suspended one offers Resume and Force stop, not Start', (
      tester,
    ) async {
      await _pump(
        tester,
        const UnraidScreen.vms(),
        vms: const [
          UnraidVm(id: 'vm:2', name: 'Suspended VM', state: 'PMSUSPENDED'),
        ],
      );

      // Suspended to RAM: Start is refused by libvirt, Resume is the verb.
      expect(find.byUiTooltip('start Suspended VM'), findsNothing);
      await tester.tap(find.byUiTooltip('Actions for Suspended VM'));
      await tester.pumpAndSettle();

      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Force stop'), findsOneWidget);
      expect(find.text('Start'), findsNothing);
    });

    testWidgets('an idle one offers the running verbs, not Start', (
      tester,
    ) async {
      await _pump(
        tester,
        const UnraidScreen.vms(),
        vms: const [UnraidVm(id: 'vm:3', name: 'Idle VM', state: 'IDLE')],
      );

      expect(find.byUiTooltip('start Idle VM'), findsNothing);
      await tester.tap(find.byUiTooltip('Actions for Idle VM'));
      await tester.pumpAndSettle();

      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Restart'), findsOneWidget);
      expect(find.text('Force stop'), findsOneWidget);
    });

    testWidgets('a stopped one starts with one glyph and no menu', (
      tester,
    ) async {
      await _pump(
        tester,
        const UnraidScreen.vms(),
        vms: const [UnraidVm(id: 'vm:2', name: 'Kodi', state: 'SHUTOFF')],
      );

      expect(find.byUiTooltip('start Kodi'), findsOneWidget);
      expect(find.byUiTooltip('Actions for Kodi'), findsNothing);
      expect(find.text('stopped'), findsOneWidget);
    });
  });

  group('the Notifications tab', () {
    testWidgets('offers Unread and Archived, and an Archive all at the row\'s '
        'end', (tester) async {
      await _pump(tester, const UnraidScreen.notifications());

      // The pills carry their counts beside the label, so the words are read
      // with `textContaining`: `Unread 2`, `Archived 1`.
      expect(find.textContaining('Unread'), findsOneWidget);
      expect(find.textContaining('Archived'), findsOneWidget);
      expect(find.text('Archive all'), findsOneWidget);
      expect(find.text('Disk warm'), findsOneWidget);
    });

    testWidgets('Archived reads the other document and offers nothing to act '
        'on', (tester) async {
      await _pump(tester, const UnraidScreen.notifications());

      await tester.tap(find.textContaining('Archived'));
      await tester.pumpAndSettle();

      expect(find.text('Parity check finished'), findsOneWidget);
      expect(find.text('Disk warm'), findsNothing);
      expect(find.byUiTooltip('Archive notification'), findsNothing);
      // Over the archive the button would promise a change that cannot
      // happen.
      expect(find.text('Archive all'), findsNothing);
    });

    testWidgets('Archive all asks first, and sends the mutation', (
      tester,
    ) async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('unraid/archive_all.json'),
      );
      await _pump(tester, const UnraidScreen.notifications(), adapter: adapter);

      await tester.tap(find.text('Archive all'));
      await tester.pumpAndSettle();
      expect(find.text('Archive all notifications?'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Archive all'));
      await tester.pumpAndSettle();

      final body = adapter.lastBody as Map<String, dynamic>;
      expect(body['query'], contains('archiveAll {'));
    });

    testWidgets('a capped list says how many notifications the server '
        'holds', (tester) async {
      await _pump(
        tester,
        const UnraidScreen.notifications(),
        notifications: UnraidNotifications(
          unread: const UnraidNotificationCounts(
            info: 0,
            warning: 0,
            alert: 0,
            total: 250,
          ),
          archived: const UnraidNotificationCounts(
            info: 0,
            warning: 0,
            alert: 0,
            total: 0,
          ),
          items: [
            for (var i = 0; i < unraidNotificationsLimit; i++)
              UnraidNotification(
                id: 'notification:$i',
                title: 'Notice $i',
                subject: 'subject $i',
                description: 'description $i',
                importance: 'INFO',
                type: 'UNREAD',
              ),
          ],
        ),
      );

      expect(
        find.text('Showing 100 of 250 unread notifications'),
        findsOneWidget,
      );
    });

    testWidgets('an empty list is a card, not a sentence', (tester) async {
      await _pump(
        tester,
        const UnraidScreen.notifications(),
        notifications: const UnraidNotifications(
          unread: UnraidNotificationCounts(
            info: 0,
            warning: 0,
            alert: 0,
            total: 0,
          ),
          archived: UnraidNotificationCounts(
            info: 0,
            warning: 0,
            alert: 0,
            total: 0,
          ),
          items: [],
        ),
      );

      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.text('No unread notifications'), findsOneWidget);
    });
  });

  testWidgets('an unconfigured Unraid draws the placeholder on both halves', (
    tester,
  ) async {
    // Configuration is checked before any provider is read, so nothing is
    // overridden here: a half that reached `unraidClientProvider` would throw,
    // and a provider that throws schedules a retry for a condition no waiting
    // changes, which this test would report as a pending timer.
    for (final screen in const [
      UnraidScreen.storage(),
      UnraidScreen.docker(),
      UnraidScreen.vms(),
      UnraidScreen.notifications(),
      UnraidScreen.storage(view: UnraidView.shares),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: await settingsScopeOverrides(),
          child: MaterialApp(home: screen),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byType(NotConfiguredPlaceholder),
        findsOneWidget,
        reason: '$screen',
      );
    }
  });

  group('a read-only key', () {
    testWidgets('Docker: one banner, first, and a dimmed live control', (
      tester,
    ) async {
      final adapter = _adapter();
      await _pump(
        tester,
        const UnraidScreen.docker(),
        grant: const CapabilityGrant.readOnly(),
        adapter: adapter,
      );

      expect(find.byType(CapabilityBanner), findsOneWidget);
      expect(find.text(unraidDockerCopy.answered), findsOneWidget);
      // First: above the rows it governs.
      expect(
        tester.getTopLeft(find.byType(CapabilityBanner)).dy,
        lessThan(tester.getTopLeft(find.text('immich')).dy),
      );

      final control = find.byUiTooltip('stop immich');
      expect(
        tester.getSemantics(control),
        isSemantics(
          hint: unraidDockerCopy.hint,
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      expect(
        find.descendant(
          of: find.byType(IconButton),
          matching: find.byType(Opacity),
        ),
        findsOneWidget,
      );

      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(
        find.text('This Unraid key can\'t start or stop containers.'),
        findsOneWidget,
      );
      // No confirmation drawn, and nothing reached the server.
      expect(find.byType(AlertDialog), findsNothing);
      expect(adapter.callCount, 0);
    });

    testWidgets('VMs: the menu stays reachable, its items dimmed, and a tap '
        'refuses', (tester) async {
      final adapter = _adapter();
      await _pump(
        tester,
        const UnraidScreen.vms(),
        grant: const CapabilityGrant.readOnly(),
        adapter: adapter,
      );

      await tester.tap(find.byUiTooltip('Actions for Home Assistant'));
      await tester.pumpAndSettle();

      final stop = find.widgetWithText(PopupMenuItem<UnraidVmAction>, 'Stop');
      expect(stop, findsOneWidget);
      // Dimmed, and the explanation is on the item's own node: a disabled item
      // would drop off the screen reader's path with it.
      expect(
        find.descendant(of: stop, matching: find.byType(Opacity)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: stop,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.hint == unraidVmsCopy.hint,
          ),
        ),
        findsOneWidget,
      );

      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(
        find.text('This Unraid key can\'t start or stop VMs.'),
        findsOneWidget,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(adapter.callCount, 0);
    });

    testWidgets('Notifications: both archives are dimmed and refuse', (
      tester,
    ) async {
      final adapter = _adapter();
      await _pump(
        tester,
        const UnraidScreen.notifications(),
        grant: const CapabilityGrant.readOnly(),
        adapter: adapter,
      );

      expect(find.text(unraidNotificationsCopy.answered), findsOneWidget);
      final archive = find.byUiTooltip('Archive notification');
      final all = find.widgetWithText(TextButton, 'Archive all');
      for (final control in [archive, all]) {
        expect(
          tester.getSemantics(control),
          isSemantics(
            hint: unraidNotificationsCopy.hint,
            isButton: true,
            isEnabled: true,
            hasTapAction: true,
          ),
        );
      }

      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(
        find.text('This Unraid key can\'t archive notifications.'),
        findsOneWidget,
      );
      expect(find.byType(AlertDialog), findsNothing);
      expect(adapter.callCount, 0);
    });
  });

  testWidgets('a read-write key: no banner, and the write goes out', (
    tester,
  ) async {
    final adapter = _adapter();
    await _pump(
      tester,
      const UnraidScreen.notifications(),
      grant: const CapabilityGrant.readWrite(),
      adapter: adapter,
    );
    expect(find.byType(CapabilityBanner), findsNothing);
    await tester.tap(find.byUiTooltip('Archive notification'));
    await tester.pumpAndSettle();
    expect(adapter.callCount, 1);
  });

  testWidgets('an unprobed key: no banner, controls live', (tester) async {
    await _pump(tester, const UnraidScreen.vms());
    expect(find.byType(CapabilityBanner), findsNothing);
    await tester.tap(find.byUiTooltip('Actions for Home Assistant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    // Live: the stop question, the same one TrueNAS asks.
    expect(find.text('Stop Home Assistant?'), findsOneWidget);
    expect(
      find.text('It stops running until you start it again.'),
      findsOneWidget,
    );
  });

  testWidgets('a key that may write VMs only gets a banner on Notifications', (
    tester,
  ) async {
    await _pump(
      tester,
      const UnraidScreen.vms(),
      grant: const CapabilityGrant.partial({'vms'}),
    );
    expect(find.byType(CapabilityBanner), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(
      tester,
      const UnraidScreen.notifications(),
      grant: const CapabilityGrant.partial({'vms'}),
    );
    expect(find.byType(CapabilityBanner), findsOneWidget);
  });

  testWidgets('a FORBIDDEN on a write marks the key and says so', (
    tester,
  ) async {
    final adapter = CapturingHttpAdapter(
      response: {
        'errors': [
          {
            'message': 'Forbidden resource',
            'extensions': {'code': 'FORBIDDEN'},
          },
        ],
        'data': null,
      },
    );
    await _pump(tester, const UnraidScreen.notifications(), adapter: adapter);
    await tester.tap(find.byUiTooltip('Archive notification'));
    await tester.pumpAndSettle();

    expect(find.text(unraidNotificationsCopy.refusal), findsOneWidget);
    expect(find.textContaining('Could not archive'), findsNothing);
    // And the page now says why.
    expect(find.text(unraidNotificationsCopy.refused), findsOneWidget);
  });
}
