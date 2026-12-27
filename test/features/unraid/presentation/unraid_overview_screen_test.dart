import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/models/service_kpi.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/features/unraid/data/unraid_client.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/presentation/unraid_overview_provider.dart';
import 'package:cupola/features/unraid/presentation/unraid_overview_screen.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

import '../../../test_helpers/settings_scope.dart';
import '../../../test_helpers/unraid_containers.dart';

void main() {
  testWidgets('draws the three regions the read layer can fill', (
    tester,
  ) async {
    await _pump(tester);

    // Identity and the readouts come before any section, and only this tab
    // carries them: the Array and Docker halves stopped drawing them when the
    // old single page was split, which is why they are here.
    expect(find.byType(ServiceKpiPeek), findsOneWidget);

    expect(
      tester
          .widgetList<SectionHeader>(find.byType(SectionHeader))
          .map((header) => header.title),
      ['Array', 'Docker', 'System'],
    );

    // VMs, Notifications and Shares are on the bar and absent here: the page
    // reads `info`, `array`, `docker`, `metrics` and the unread notifications
    // (what Needs you is judged from), and nothing else.
    expect(find.text('VMs'), findsNothing);
    expect(find.text('Notifications'), findsNothing);
    expect(find.text('Shares'), findsNothing);
    // No parity line on an array whose last check found nothing: one line is
    // for a check that is running, or for the errors the last one found.
    expect(find.text('Parity check'), findsNothing);
  });

  testWidgets('each section link is named after the tab it opens', (
    tester,
  ) async {
    await _pump(tester);

    expect(
      tester
          .widgetList<SectionHeader>(find.byType(SectionHeader))
          .map((header) => header.semanticHint),
      [
        // Array is the Storage tab's first view.
        'opens the Unraid Storage tab',
        'opens the Unraid Docker tab',
        'opens the Unraid System tab',
      ],
    );
  });

  testWidgets('the identity block says Answering, never Online', (
    tester,
  ) async {
    await _pump(tester);

    expect(
      find.semantics.byLabel('Unraid, tower.lan, v7.0.1, Answering'),
      findsOneWidget,
    );
    expect(find.text('Online'), findsNothing);
  });

  testWidgets('a spun-down disk says so rather than reading 0 °C', (
    tester,
  ) async {
    await _pump(tester);

    // The rule the Array tab already states, and this page must not contradict
    // it: a slot Unraid reads no temperature from is asleep, not at zero.
    expect(find.text('spun down'), findsOneWidget);
    expect(find.textContaining('0\u00A0°C'), findsNothing);
    // One node for the whole row, with the unit said rather than glyphed, not
    // three fragments a screen reader walks separately.
    expect(
      find.semantics.byLabel('Parity, Healthy, spun down'),
      findsOneWidget,
    );
  });

  testWidgets('a warm disk is a fault, and a stopped container is not', (
    tester,
  ) async {
    await _pump(
      tester,
      array: const UnraidArray(
        state: 'STARTED',
        usedFraction: 0.78,
        disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 47)],
      ),
      containers: [_container('plex', 'Exited (0) 2 days ago')],
    );

    // The header names the fault without being asked to colour it…
    final array = tester.widget<SectionHeader>(
      find.widgetWithText(SectionHeader, 'Array'),
    );
    expect(array.subtitle, 'started\u00A0· 1 disk\u00A0· 1 above 45\u00A0°C');

    // …and the deliberate stop is counted as backlog, in the plain census. It
    // is never called a failure: painting a stop the user chose the same amber
    // as a crash is how the tone rule breaks in a Docker list.
    final docker = tester.widget<SectionHeader>(
      find.widgetWithText(SectionHeader, 'Docker'),
    );
    expect(docker.subtitle, '1 container\u00A0· 1 stopped');
    expect(find.textContaining('failed'), findsNothing);
    expect(
      find.semantics.byLabel(
        'plex, stopped on purpose\u00A0· exit 0\u00A0· 2 days ago',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the Docker header counts every container, not the rows drawn', (
    tester,
  ) async {
    await _pump(
      tester,
      containers: [for (var i = 0; i < 14; i++) _container('c$i', 'Up 1 day')],
    );

    // Fourteen containers, five rows. `docker { containers }` is not paged,
    // so the total may honestly be stated; the length of the preview never
    // may.
    final docker = tester.widget<SectionHeader>(
      find.widgetWithText(SectionHeader, 'Docker'),
    );
    expect(docker.subtitle, '14 containers\u00A0· 14 running');
    expect(
      find.byType(ServiceOverviewRow),
      // Five containers, two disks, four system facts (CPU, Memory, Uptime,
      // Release).
      findsNWidgets(unraidContainerPreviewLimit + 6),
    );
  });

  testWidgets('a figure whose source did not answer reads `—` and never 0', (
    tester,
  ) async {
    await _pump(tester, failArray: true);

    // "0 disks" over an unanswered question is a claim nobody made, and the
    // claim it makes, "there is no array", is the one a user would act on.
    final header = tester.widget<SectionHeader>(
      find.widgetWithText(SectionHeader, 'Array'),
    );
    expect(header.subtitle, '—');
    expect(find.text('0 disks'), findsNothing);
  });

  testWidgets('an array that reported no slots does not claim it has none', (
    tester,
  ) async {
    await _pump(
      tester,
      // `disks` is nullable in the committed SDL, and this app has never run
      // against a real instance, so the array answering without a slot list is
      // a real shape, not a hypothetical.
      array: const UnraidArray(
        state: 'STARTED',
        usedFraction: null,
        disks: null,
      ),
    );

    final header = tester.widget<SectionHeader>(
      find.widgetWithText(SectionHeader, 'Array'),
    );
    // The state it *did* answer with, and nothing about drives it never
    // mentioned. "0 disks" beside "No disks reported" would be two positive
    // claims built out of one silence.
    expect(header.subtitle, 'started');
    expect(find.text('0 disks'), findsNothing);
  });

  testWidgets('an Unraid that answered without an uptime reads —', (
    tester,
  ) async {
    await _pump(
      tester,
      info: const UnraidInfo(distro: 'Unraid', version: '7.0.1', uptime: null),
    );

    // The row stays and says it has no figure, rather than vanishing: `info`
    // replied, and the shape of the page does not depend on the payload.
    expect(find.semantics.byLabel('Uptime, unavailable'), findsOneWidget);
    expect(find.semantics.byLabel('Release, Unraid 7.0.1'), findsOneWidget);
  });

  group('the CPU and Memory rows', () {
    testWidgets('head the System section, ahead of Uptime and Release', (
      tester,
    ) async {
      await _pump(tester);

      expect(find.semantics.byLabel('CPU, 12 percent'), findsOneWidget);
      expect(
        find.semantics.byLabel('Memory, 41 percent, 26.4 of 64.0\u00A0GB'),
        findsOneWidget,
      );
      expect(find.text('12%'), findsOneWidget);
      expect(find.text('41%\u00A0· 26.4 of 64.0\u00A0GB'), findsOneWidget);

      final cpu = tester.getTopLeft(find.text('12%')).dy;
      final memory = tester.getTopLeft(find.textContaining('41%')).dy;
      final uptime = tester.getTopLeft(find.text('Uptime')).dy;
      expect(cpu, lessThan(memory));
      expect(memory, lessThan(uptime));
    });

    testWidgets('a read that is still out draws two rows of —', (tester) async {
      await _pump(tester, metrics: () => Completer<UnraidMetrics>().future);

      expect(find.semantics.byLabel('CPU, unavailable'), findsOneWidget);
      expect(find.semantics.byLabel('Memory, unavailable'), findsOneWidget);
      // The two rows System always had stay.
      expect(find.semantics.byLabel(RegExp(r'^Uptime, \d')), findsOneWidget);
    });

    testWidgets('a read that failed draws two rows of —, and never 0', (
      tester,
    ) async {
      await _pump(tester, metrics: () async => throw Exception('no answer'));

      expect(find.semantics.byLabel('CPU, unavailable'), findsOneWidget);
      expect(find.semantics.byLabel('Memory, unavailable'), findsOneWidget);
      expect(find.text('0%'), findsNothing);
      // One failed document does not put the section into its error state.
      expect(find.byType(InlineErrorRetry), findsNothing);
      expect(find.semantics.byLabel('Release, Unraid 7.0.1'), findsOneWidget);
    });

    testWidgets('an API with no `metrics` draws no rows, and no dash', (
      tester,
    ) async {
      await _pump(
        tester,
        metrics: () async => throw const UnraidException(
          'Cannot query field "metrics" on type "Query".',
          reason: ServiceFailureReason.unknown,
          code: 'GRAPHQL_VALIDATION_FAILED',
        ),
      );

      expect(find.textContaining('CPU'), findsNothing);
      expect(find.textContaining('Memory'), findsNothing);
      expect(find.semantics.byLabel(RegExp(r'^Uptime, \d')), findsOneWidget);
      expect(find.semantics.byLabel('Release, Unraid 7.0.1'), findsOneWidget);
    });
  });

  testWidgets('a section whose source failed does not take the page with it', (
    tester,
  ) async {
    await _pump(tester, failDocker: true);

    // The failed region says so in its own slot…
    expect(find.byType(InlineErrorRetry), findsOneWidget);
    expect(
      find.textContaining(", so its containers are not shown."),
      findsOneWidget,
    );
    // …and the other two still drew their headings.
    expect(find.byType(SectionHeader), findsNWidgets(3));
  });

  group('Needs you', () {
    testWidgets('leads the page with what the array flagged and what Unraid '
        'raised', (tester) async {
      await _pump(
        tester,
        array: const UnraidArray(
          state: 'STARTED',
          usedFraction: 0.5,
          disks: [
            UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38),
            UnraidDisk(name: 'disk2', status: 'DISK_DSBL', temp: 41),
          ],
        ),
        notifications: const UnraidNotifications(
          unread: UnraidNotificationCounts(
            info: 0,
            warning: 1,
            alert: 0,
            total: 1,
          ),
          archived: UnraidNotificationCounts(
            info: 0,
            warning: 0,
            alert: 0,
            total: 0,
          ),
          items: [
            UnraidNotification(
              id: 'notification:9',
              title: 'Cache drive warm',
              subject: 'Cache drive is at 52 C',
              description: 'It is above the warning threshold.',
              importance: 'WARNING',
              type: 'UNREAD',
            ),
          ],
        ),
      );

      // First, above every other section, as TrueNAS's Needs you is.
      final titles = tester
          .widgetList<SectionHeader>(find.byType(SectionHeader))
          .map((header) => header.title);
      expect(titles.first, 'Needs you');
      expect(find.text('2 faults'), findsOneWidget);
      expect(find.text('Disk 2 is disabled'), findsOneWidget);
      expect(find.text('Cache drive is at 52 C'), findsOneWidget);
      // A notification is archived in place; a flagged disk opens the array.
      expect(find.text('Archive'), findsOneWidget);
    });

    testWidgets('draws nothing when nothing needs anybody', (tester) async {
      await _pump(tester);
      expect(find.widgetWithText(SectionHeader, 'Needs you'), findsNothing);
      expect(find.textContaining('fault'), findsNothing);
    });

    testWidgets('a flagged disk is a door to the Storage tab', (tester) async {
      await _pump(
        tester,
        array: const UnraidArray(
          state: 'STARTED',
          usedFraction: 0.5,
          disks: [UnraidDisk(name: 'disk2', status: 'DISK_DSBL', temp: 41)],
        ),
      );

      expect(find.semantics.byLabel('Disk 2 is disabled'), findsOneWidget);
      // One sentence and where it leads: the row is a door to the tab that
      // lists the slot. The section header is a door to the same tab, so the
      // row is asked for by its own label.
      final row = find.semantics
          .byLabel('Disk 2 is disabled')
          .evaluate()
          .single
          .getSemanticsData();
      expect(row.hint, 'opens the Unraid Storage tab');
      expect(row.flagsCollection.isButton, isTrue);
    });
  });

  testWidgets('a running parity check is one line under the array', (
    tester,
  ) async {
    await _pump(
      tester,
      array: const UnraidArray(
        state: 'STARTED',
        usedFraction: 0.5,
        disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
        parityCheck: UnraidParityCheck(
          status: 'RUNNING',
          progress: 42,
          running: true,
        ),
      ),
    );

    expect(find.text('Parity check'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
  });

  testWidgets('a running check arms the parity poll on the Overview', (
    tester,
  ) async {
    var parityPollWatched = 0;
    await _pump(
      tester,
      onParityPollWatched: () => parityPollWatched++,
      array: const UnraidArray(
        state: 'STARTED',
        usedFraction: 0.5,
        disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
        parityCheck: UnraidParityCheck(
          status: 'RUNNING',
          progress: 42,
          running: true,
        ),
      ),
    );
    expect(parityPollWatched, greaterThan(0));

    // A finished check costs no poll: the line is read once, not refreshed.
    await tester.pumpWidget(const SizedBox.shrink());
    parityPollWatched = 0;
    await _pump(
      tester,
      onParityPollWatched: () => parityPollWatched++,
      array: const UnraidArray(
        state: 'STARTED',
        usedFraction: 0.5,
        disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
        parityCheck: UnraidParityCheck(status: 'COMPLETED', errors: 0),
      ),
    );
    expect(parityPollWatched, 0);
  });

  testWidgets('a metrics document the server rejects stops its poll', (
    tester,
  ) async {
    var metricsPollDisposed = 0;
    await _pump(
      tester,
      onMetricsPollDisposed: () => metricsPollDisposed++,
      metrics: () async => throw const UnraidException(
        'Cannot query field metrics',
        code: 'GRAPHQL_VALIDATION_FAILED',
      ),
    );

    // The rows are gone, as before, and the poll that would re-send the
    // refused document every five seconds is dropped with them.
    expect(find.text('CPU'), findsNothing);
    expect(metricsPollDisposed, greaterThan(0));
  });

  testWidgets('a finished check that found errors says how many', (
    tester,
  ) async {
    await _pump(
      tester,
      array: const UnraidArray(
        state: 'STARTED',
        usedFraction: 0.5,
        disks: [UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38)],
        parityCheck: UnraidParityCheck(
          status: 'COMPLETED',
          errors: 3,
          progress: 100,
        ),
      ),
    );

    expect(find.text('3 errors found'), findsOneWidget);
  });

  testWidgets('a slot row reads its size and device, and the errors it '
      'reported in the fault tone', (tester) async {
    await _pump(
      tester,
      array: const UnraidArray(
        state: 'STARTED',
        usedFraction: 0.5,
        disks: [
          UnraidDisk(
            name: 'disk1',
            status: 'DISK_OK',
            temp: 38,
            sizeKilobytes: 17179869184,
            device: 'sdb',
            numErrors: 3,
          ),
        ],
      ),
    );

    expect(find.textContaining('sdb'), findsOneWidget);
    expect(find.textContaining('reported 3 errors'), findsOneWidget);
    // The whole row is spoken as one sentence, clauses included: a listener
    // who is not told about the errors has been told a healthier fact.
    expect(
      find.semantics.byLabel(
        'Disk 1, Healthy, 16.0\u00A0TB\u00A0· sdb, reported 3 errors, 38 degrees',
      ),
      findsOneWidget,
    );
  });

  testWidgets('nothing overflows at an accessibility reading size', (
    tester,
  ) async {
    await _pump(
      tester,
      textScaleFactor: 3.0,
      containers: [
        _container(
          'a-container-with-an-unreasonably-long-name-from-a-template',
          'Exited (137) 3 hours ago',
        ),
      ],
    );

    // A `RenderFlex overflowed` is thrown, not merely painted, under test.
    expect(tester.takeException(), isNull);
  });

  testWidgets('an Unraid that was never set up gets its own door', (
    tester,
  ) async {
    await _pump(tester, configured: false);

    final placeholder = tester.widget<NotConfiguredPlaceholder>(
      find.byType(NotConfiguredPlaceholder),
    );
    expect(placeholder.service, ServiceKey.unraid);
    // Nothing behind the door was built, which is the point: every provider on
    // this page reaches `unraidClientProvider`, which throws "not configured",
    // and a provider that throws is a *failed* provider retrying on a backoff
    // for a condition no waiting changes. A pending timer here would be the
    // tell.
    expect(find.byType(SectionHeader), findsNothing);
  });
}

// ─── Harness ────────────────────────────────────────────────────────────────

const _array = UnraidArray(
  state: 'STARTED',
  usedFraction: 0.5,
  disks: [
    UnraidDisk(name: 'disk1', status: 'DISK_OK', temp: 38),
    // No temperature: the slot is spun down, which the page has to say rather
    // than render as a reading.
    UnraidDisk(name: 'parity', status: 'DISK_OK', temp: null),
  ],
  usedBytes: 5 * 1024 * 1024 * 1024 * 1024,
  totalBytes: 10 * 1024 * 1024 * 1024 * 1024,
);

const _info = UnraidInfo(
  distro: 'Unraid',
  version: '7.0.1',
  uptime: '2026-08-30T12:00:00Z',
);

const _noNotifications = UnraidNotifications(
  unread: UnraidNotificationCounts(info: 0, warning: 0, alert: 0, total: 0),
  archived: UnraidNotificationCounts(info: 0, warning: 0, alert: 0, total: 0),
  items: [],
);

Future<UnraidMetrics> _answeringMetrics() async => const UnraidMetrics(
  cpuPercent: 12,
  memoryPercent: 41,
  memoryUsed: 28350000000,
  memoryTotal: 68719476736,
);

UnraidDockerContainer _container(String name, String status) =>
    UnraidDockerContainer.fromJson({
      'id': name,
      'names': ['/$name'],
      'state': status.toLowerCase().startsWith('up') ? 'RUNNING' : 'EXITED',
      'status': status,
      'autoStart': true,
    });

Future<void> _pump(
  WidgetTester tester, {
  UnraidArray array = _array,
  UnraidInfo info = _info,
  List<UnraidDockerContainer>? containers,
  UnraidNotifications notifications = _noNotifications,
  bool failArray = false,
  bool failDocker = false,
  Future<UnraidMetrics> Function() metrics = _answeringMetrics,
  bool configured = true,
  double textScaleFactor = 1.0,
  void Function()? onParityPollWatched,
  void Function()? onMetricsPollDisposed,
}) async {
  await tester.binding.setSurfaceSize(const Size(420, 2600));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      // Riverpod 3 re-runs a failed provider on an exponential backoff, so one
      // `pumpAndSettle` would otherwise watch a deliberately failing section
      // retry a dozen times and never settle.
      retry: (_, _) => null,
      overrides: [
        currentSettingsProvider.overrideWith(
          (ref) => configured
              ? settingsWith(
                  unraidUrl: 'http://tower.lan',
                  unraidApiKey: 'unraid-key',
                )
              : const SettingsModel(),
        ),
        // The three documents the page is folded from, each overridable on its
        // own so a failing one can be shown not to take the others down.
        unraidArrayProvider.overrideWith((ref) async {
          if (failArray) throw Exception('array failed');
          return array;
        }),
        unraidDockerProvider.overrideWith(
          () => ScriptedUnraidContainers(() async {
            if (failDocker) throw Exception('docker failed');
            return containers ?? [_container('plex', 'Up 12 days')];
          }),
        ),
        unraidInfoProvider.overrideWith((ref) async => info),
        // Needs you is judged from the two documents together, so the page
        // reads the unread notifications as well. Nothing unread is the
        // default, which draws no section at all.
        unraidNotificationsProvider.overrideWith((ref) async => notifications),
        // No network, no timer: the metrics read is the test's, and the poll
        // that would read it again every five seconds is not started.
        unraidMetricsProvider.overrideWith((ref) => metrics()),
        unraidMetricsPollProvider.overrideWith((ref) {
          if (onMetricsPollDisposed != null) {
            ref.onDispose(onMetricsPollDisposed);
          }
        }),
        // A running check arms the parity poll here as on the Array tab; the
        // tests draw one read, so the poll is counted, not started.
        unraidParityPollProvider.overrideWith((ref) {
          onParityPollWatched?.call();
        }),
        serviceSummaryProvider.overrideWith(
          (ref, service) async => ServiceSummary(
            service: service,
            status: ServiceSummaryStatus.online,
            host: 'tower.lan',
            version: '7.0.1',
          ),
        ),
        // The readout rail is not what these tests are about, and it reads the
        // same two documents through a provider of its own.
        serviceKpiProvider.overrideWith(
          (ref, service) async => const <ServiceKpi>[],
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        themeAnimationDuration: Duration.zero,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScaleFactor)),
          child: child!,
        ),
        home: const UnraidOverviewScreen(topPadding: 0),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
