import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/capability/connection_capability.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/unraid_alerts.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_array_words.dart';
import 'package:cupola/features/unraid/presentation/unraid_actions.dart';
import 'package:cupola/features/unraid/presentation/unraid_overview_provider.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

/// The first tab of Unraid's service home.
///
/// Overview alone carries the identity block and the readouts; Storage (its
/// Array and Shares views) and Docker are each a view of one kind of record,
/// and then three regions: the array and its disks, the containers, and what
/// the server itself says about its uptime and release.
///
/// **It draws neither the app bar nor the tab bar.** `ServiceHomeScreen` owns
/// the first and `ServiceTabScaffold` the second, both floated above this page
/// as glass bands so the ambient gradient reads continuously behind them; this
/// screen reserves the room with [topPadding] instead.
///
/// **The readouts are here because they are nowhere else.** `UnraidScreen` used
/// to be one page carrying `ServiceKpiPeek`; splitting it into the Array and
/// Docker halves left the four readouts drawn by neither, which is correct for
/// those tabs (the Overview is the tab that carries them) and left a hole until
/// this page existed. That hole closes here.
///
/// ## Where this departs from the board, and why
///
/// VMs, Notifications and System now have dedicated tab screens backed by the
/// current GraphQL contract, and Shares is a view of Storage. They are
/// intentionally not duplicated in this Overview, which remains the server
/// summary; mutation controls on those tabs are shown only when the instance
/// advertises the matching capability.
///  * **Parity**: one line, under the array it belongs to. A check that is
///    running reads `Parity check · 42%`, and a finished one that found errors
///    reads how many; a check that found none says nothing here, because the
///    Array tab is where it is read in full. The check comes from
///    `array { parityCheckStatus }`, which is a field of the document this page
///    already reads.
///  * **The System strip**: `CPU 12% · RAM 41% · Net 84 Mb/s` is drawn as
///    CPU and Memory rows at the top of the System section, from `metrics`.
///    The network figure is absent: `metrics.network` is not in the API Unraid
///    7.2.0 ships, and asking for it would take CPU and Memory down there.
///
/// Fields the contract still does not provide remain absent rather than being
/// represented by invented zeroes. That distinction keeps the dashboard's
/// figures honest while the tab bar still offers complete navigation.
///
/// **A slot's device, size and filesystem use are read** (`ArrayDisk { device
/// size fsSize fsFree fsUsed }`), and so are the unrecoverable errors its
/// driver reported (`numErrors`): the row says `Healthy · 18.0 TB · sdc`, and
/// `reported 3 errors` in amber when there are any. **SMART verdicts** are not
/// on `ArrayDisk`: the SDL carries one on `Disk` (the physical drive), which
/// the slot's own page reads through `Query.disk(id)` (`UnraidDiskScreen`).
/// This page does not ask for it, because it draws rows and not drives.
///
/// Nothing on this page is inferred from a field the committed queries do not
/// name: each is held to the upstream schema captures by the contract test.
/// Unraid has never been run against a real instance here: the captures are
/// upstream's schema, not an instance's answers, so no real Unraid has
/// answered these documents yet and the schema is the only proof of their
/// shape.
///
/// Sections load and fail independently. An Unraid answering `array` but not
/// `docker { containers }` still draws two regions, and the third says so in
/// its own slot instead of taking the page down.
class UnraidOverviewScreen extends StatelessWidget {
  const UnraidOverviewScreen({
    super.key,
    this.topPadding = ServiceOverviewPage.hostedTopPadding,
  });

  /// Height of the chrome the host draws above this page.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return ServiceOverviewPage(
      service: ServiceKey.unraid,
      topPadding: topPadding,
      refresh: _refresh,
      sections: (ref) => [
        // What needs a decision comes first, as TrueNAS's Needs you does.
        const _NeedsYouSection(),
        // Then the order the mobile board keeps once the regions with no read
        // layer fall away: the array, then the containers. System comes
        // last because it is the only region nobody opens the app to check.
        const _ArraySection(),
        const _DockerSection(),
        ServiceOverviewPlaced.side(child: const _SystemSection()),
      ],
    );
  }
}

/// What a pull re-reads besides the readout (`ServiceOverviewPage`).
void _refresh(WidgetRef ref) {
  // The documents, and then the folds derived from them.
  ref.invalidate(unraidArrayProvider);
  ref.invalidate(unraidDockerProvider);
  ref.invalidate(unraidInfoProvider);
  ref.invalidate(unraidMetricsProvider);
  ref.invalidate(unraidNotificationsProvider);
  ref.invalidate(unraidOverviewArrayProvider);
  ref.invalidate(unraidOverviewDockerProvider);
  ref.invalidate(unraidOverviewSystemProvider);
}

// ─── 0. Needs you ───────────────────────────────────────────────────────────

/// Every slot the array has flagged and every warning or alert nobody has read,
/// as `unraidAlerts` pairs them.
///
/// Nothing while nothing does, and nothing while the two documents are still on
/// their way: a section drawn from silence would be a claim that the server has
/// no faults. One of them having answered is enough to draw what it holds, so a
/// failed notifications read does not hide a disabled disk.
class _NeedsYouSection extends ConsumerWidget {
  const _NeedsYouSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final array = ref.watch(unraidArrayProvider).asData?.value;
    final notifications = ref.watch(unraidNotificationsProvider).asData?.value;
    if (array == null && notifications == null) return const SizedBox.shrink();

    final alerts = unraidAlerts(array: array, notifications: notifications);
    if (alerts.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final connectionId = capabilityConnectionId(ref, ServiceKey.unraid);

    return ServiceOverviewSection(
      service: ServiceKey.unraid,
      title: 'Needs you',
      subtitle: alerts.length == 1 ? '1 fault' : '${alerts.length} faults',
      child: Column(
        children: [
          for (final alert in alerts)
            ServiceOverviewRow(
              key: ValueKey(alert.id),
              // A slot's headline already says what happened to it; the token
              // behind it (`DISK_DSBL`) is no word a person reads, so it stays
              // in the model and off the page.
              spoken: alert.isDisk
                  ? alert.title
                  : [alert.title, ?alert.reason].join(', '),
              leading: _Dot(tone: StatusTone.warning, colorScheme: colorScheme),
              title: alert.title,
              detail: alert.isDisk ? '' : alert.reason ?? '',
              // A flagged slot's place is the array; a notification's is on the
              // document Unraid raised it in, so its one control is Archive.
              onTap: alert.isDisk
                  ? () => openAttentionDoor(
                      context,
                      ServiceKey.unraid,
                      _arrayDoor,
                    )
                  : null,
              doorHint: alert.isDisk
                  ? attentionDoorHint(ServiceKey.unraid, _arrayDoor)
                  : null,
              action: alert.isDisk
                  ? null
                  : ServiceOverviewRowAction(
                      label: 'Archive',
                      hint: 'archives ${alert.title}',
                      onPressed: () =>
                          _archive(context, ref, alert, connectionId),
                    ),
            ),
        ],
      ),
    );
  }

  static const _arrayDoor = AttentionDoor.tab(ServiceTab.storage);

  void _archive(
    BuildContext context,
    WidgetRef ref,
    UnraidAlert alert,
    String connectionId,
  ) {
    // The same call and the same gate as the Notifications tab: the row is
    // drawn by the same rule, so a read-only key gets the same sentence here.
    UnraidNotification? item;
    for (final notification
        in ref.read(unraidNotificationsProvider).value?.items ??
            const <UnraidNotification>[]) {
      if ('notification-${notification.id}' == alert.id) {
        item = notification;
        break;
      }
    }
    if (item == null) return;
    if (!capabilityWriteAllowed(
      context,
      ref,
      service: ServiceKey.unraid,
      connectionId: connectionId,
      resource: UnraidResource.notifications.name,
      blockedMessage: 'This Unraid key can\'t archive notifications.',
    )) {
      return;
    }
    archiveUnraidNotification(
      context,
      ref,
      notification: item,
      connectionId: connectionId,
    );
  }
}

/// The dot a Needs you row leads with: the fault tone, and nothing else. The
/// words carry the state, the dot carries which kind of line it is.
class _Dot extends StatelessWidget {
  const _Dot({required this.tone, required this.colorScheme});

  final StatusTone tone;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
    decoration: BoxDecoration(
      color: statusToneColor(
        colorScheme,
        tone,
        surface: colorScheme.surfaceContainerLow,
      ),
      shape: BoxShape.circle,
    ),
  );
}

// ─── 1. Array ───────────────────────────────────────────────────────────────

/// The array, its capacity, and the slots that make it up.
class _ArraySection extends ConsumerWidget {
  const _ArraySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final digest = ref.watch(unraidOverviewArrayProvider);
    final data = digest.asData?.value;
    // `—` while the document is in flight, after it failed, and also when it
    // answered with nothing this header could state. A `0 disks` printed over
    // an unanswered question is a claim nobody made, and the claim it makes:
    // "there is no array" is the one a user would act on.
    final headline = data?.headline ?? '';
    // The check behind the parity slot: one line, and only when there is
    // something to say about it (a running check's progress, or the errors the
    // last one found).
    final check = ref.watch(unraidArrayProvider).asData?.value.parityCheck;
    // A check runs for hours: while it does, the array is read again on the
    // parity interval, as the Array tab reads it, so the percentage here
    // moves instead of freezing at the value read on landing.
    if (check?.running ?? false) {
      ref.watchWhileLive(context, unraidParityPollProvider);
    }
    final parityDetail = unraidParityOverviewDetail(check);
    final parityTone =
        check != null && !check.running && (check.errors ?? 0) > 0
        ? StatusTone.warning
        : StatusTone.info;

    return ServiceOverviewSection(
      service: ServiceKey.unraid,
      title: 'Array',
      subtitle: headline.isEmpty ? '—' : headline,
      // The Storage tab's first view, which is where a slot's row lives.
      destination: ServiceTab.storage,
      child: AsyncValueWidget<UnraidArrayDigest>.section(
        value: digest,
        service: ServiceKey.unraid,
        consequence: 'the array is not shown',
        loadingLabel: 'Loading the array',
        onRetry: () {
          ref.invalidate(unraidOverviewArrayProvider);
          ref.invalidate(unraidArrayProvider);
        },
        skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
        isEmpty: (value) => value.preview.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.storage_rounded,
          label: 'No disks reported',
        ),
        data: (value) => Column(
          children: [
            for (final disk in value.preview) _DiskRow(disk: disk),
            if (parityDetail != null)
              ServiceOverviewRow(
                spoken: 'Parity check, $parityDetail',
                leading: _Dot(
                  tone: parityTone,
                  colorScheme: Theme.of(context).colorScheme,
                ),
                title: 'Parity check',
                detail: parityDetail,
              ),
          ],
        ),
      ),
    );
  }
}

class _DiskRow extends StatelessWidget {
  const _DiskRow({required this.disk});

  final UnraidDisk disk;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Through the tone rule, never a raw `AppColors.warning`: the walk resolves
    // amber against the surface this row actually lands on, which on the light
    // theme is a different hue from the one the dark artboards draw. A drive
    // over the warning threshold, or a slot the array has flagged, is a
    // **fault** and therefore amber. Nothing on this page is ever red, because
    // red means the host did not answer, and a disk it told us about is proof
    // that it did.
    final tone = statusToneColor(
      colorScheme,
      disk.tone,
      surface: colorScheme.surfaceContainerLow,
    );
    // `Healthy · 18.0 TB · sdc`, and `reported 3 errors` after it in amber: the
    // same clauses, in the same order, as the Array tab's slot rows.
    final sizeLine = unraidDiskSizeLine(disk);
    final details = [
      unraidDiskStatusWords(disk.status),
      if (sizeLine.isNotEmpty) sizeLine,
      if (disk.hasErrors) unraidDiskErrorsClause(disk.numErrors!),
    ];

    return ServiceOverviewRow(
      spoken: unraidDiskSpoken(disk),
      // A dot, not a glyph: every row here is a disk, and a second picture per
      // row would say they are different kinds of thing.
      leading: Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
        decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
      ),
      // The slot as Unraid's pages name it (`Disk 1`), and its state in the
      // app's words, the same as the Array tab and Needs you say them; Unraid's
      // token (`DISK_OK`) is no word a person reads.
      title: unraidSlotName(disk.name),
      detail: details.join(dotSeparator),
      detailSpans: [
        for (final (index, part) in details.indexed) ...[
          if (index > 0) const TextSpan(text: dotSeparator),
          TextSpan(
            // Only the errors clause takes the tone: an 18 TB drive is not a
            // fault, and amber on the whole line would say it was.
            text: part,
            style: disk.hasErrors && index == details.length - 1
                ? TextStyle(color: tone)
                : null,
          ),
        ],
      ],
      // `spun down` in the figure's place, never `0 °C` and never an em dash:
      // we know precisely why there is no reading, and saying so is the rule
      // the Array tab already states.
      trailing: unraidDiskReading(disk),
    );
  }
}

// ─── 2. Docker ──────────────────────────────────────────────────────────────

/// What is running on the server, faults first.
class _DockerSection extends ConsumerWidget {
  const _DockerSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final digest = ref.watch(unraidOverviewDockerProvider);
    final data = digest.asData?.value;

    return ServiceOverviewSection(
      service: ServiceKey.unraid,
      title: 'Docker',
      // The **census**, not the length of the preview below it. Five rows over
      // forty containers would otherwise print "5 containers" and report the
      // other thirty-five nowhere; `docker { containers }` is not paged, so the
      // total this states is the whole population the rows are drawn from.
      subtitle: data == null ? '—' : data.headline,
      destination: ServiceTab.docker,
      child: AsyncValueWidget<UnraidDockerDigest>.section(
        value: digest,
        service: ServiceKey.unraid,
        consequence: 'its containers are not shown',
        loadingLabel: 'Loading the containers',
        onRetry: () {
          ref.invalidate(unraidOverviewDockerProvider);
          ref.invalidate(unraidDockerProvider);
        },
        skeleton: const ServiceOverviewRowsSkeleton(rows: 3),
        isEmpty: (value) => value.preview.isEmpty,
        emptyBuilder: const ServiceOverviewEmpty(
          icon: Symbols.widgets_rounded,
          label: 'No containers reported',
        ),
        data: (value) => Column(
          children: [
            for (final container in value.preview)
              _ContainerRow(container: container),
          ],
        ),
      ),
    );
  }
}

class _ContainerRow extends StatelessWidget {
  const _ContainerRow({required this.container});

  final UnraidDockerContainer container;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // Five arms, one row: green for a container that is up and whose
    // healthcheck agrees, amber for the faults, neutral for every deliberate
    // state: stopped, paused, never started. A container the user stopped is
    // **backlog**, and painting it amber beside one the kernel killed is how
    // the tone rule gets broken in a Docker list.
    final tone = statusToneColor(
      colorScheme,
      container.tone,
      surface: colorScheme.surfaceContainerLow,
    );

    return ServiceOverviewRow(
      spoken: '${container.name}, ${container.summary}',
      // A dot rather than the Docker tab's per-condition glyph set. The words
      // under the name already name the condition ("exited unexpectedly ·
      // exit 137 · 3 hours ago"), and a second copy of that glyph map living
      // here is a second copy that would drift from the first.
      leading: Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
        decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
      ),
      // The name stays in ink: the tone belongs to the dot, and a page where
      // every title is coloured has no way left to say one of them is
      // different.
      title: container.name,
      detail: container.summary,
    );
  }
}

// ─── 3. System ──────────────────────────────────────────────────────────────

/// What the server says about itself.
class _SystemSection extends ConsumerWidget {
  const _SystemSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facts = ref.watch(unraidOverviewSystemProvider);
    final metrics = ref.watch(unraidMetricsProvider);
    // CPU and Memory first, read again every few seconds while this page is
    // the one on screen. A server whose API has no `metrics` gets no rows,
    // and no poll either: the document was rejected whole, so re-sending it
    // every five seconds would only re-earn the refusal.
    if (!unraidMetricsRejected(metrics)) {
      ref.watchWhileLive(context, unraidMetricsPollProvider);
    }
    final load = unraidMetricFacts(metrics);

    return ServiceOverviewSection(
      service: ServiceKey.unraid,
      title: 'System',
      // No network figure, which the board's System region draws: `network`
      // is not in the API Unraid 7.2 ships, and asking for it would take the
      // CPU and Memory rows down with it there.
      //
      // The header leads to the System tab, which reads the services the box
      // runs and the settings it keeps.
      destination: ServiceTab.system,
      child: AsyncValueWidget<List<UnraidSystemFact>>.section(
        value: facts,
        service: ServiceKey.unraid,
        consequence: 'its uptime and release are not shown',
        loadingLabel: 'Loading the system',
        onRetry: () {
          ref.invalidate(unraidOverviewSystemProvider);
          ref.invalidate(unraidInfoProvider);
          ref.invalidate(unraidMetricsProvider);
        },
        skeleton: ServiceOverviewRowsSkeleton(rows: 2 + load.length),
        // Never empty: `info` either answers both facts (with `—` for one it
        // left out), or it fails, and a failure is the error state rather than
        // an empty one.
        data: (data) => Column(
          children: [
            for (final fact in [...load, ...data]) _SystemRow(fact: fact),
          ],
        ),
      ),
    );
  }
}

class _SystemRow extends StatelessWidget {
  const _SystemRow({required this.fact});

  final UnraidSystemFact fact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ServiceOverviewRow(
      spoken: fact.spoken,
      leading: Icon(
        fact.icon,
        size: DesignTokens.sizeIcon,
        color: colorScheme.onSurfaceVariant,
      ),
      // The figure in the title slot and its label beneath: the inverse of the
      // two regions above, and deliberately so. There the title is the subject
      // (a disk, a container) and the reading is secondary, which is the shape
      // `ServiceOverviewRow` was built for. System has no subject: "Uptime" is
      // chrome and "18 days" is the content, so putting the label first would
      // print the caption at full ink and dim the answer to 11pt at the right
      // margin.
      title: fact.value,
      detail: fact.label,
    );
  }
}
