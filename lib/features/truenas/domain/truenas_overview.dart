import 'package:cupola/core/status/media_status.dart' show StatusTone;
import 'package:cupola/core/utils/date_format.dart' show formatDayWords;
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/features/home/domain/storage.dart' show StoragePool;
import 'package:cupola/features/services/domain/attention_door.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/services/domain/services_semantics.dart'
    show servicesNamed;
import 'package:cupola/features/truenas/domain/models/alert.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';

/// The pure folds behind the TrueNAS Overview: what it says, never how it draws.
///
/// Each fold is a function of what TrueNAS answered, so the wording and the
/// tones are tests rather than screen reading.

/// One TrueNAS service's id in the web UI's words. Anything unknown is the id
/// as TrueNAS gave it.
/// How many pools are healthy, as the Overview's Pools subtitle says it.
String trueNasPoolsHeadline(List<StoragePool> pools) {
  if (pools.isEmpty) return 'No pools';
  final healthy = pools.where((pool) => pool.healthy).length;
  if (healthy == pools.length) return '${pools.length} healthy';
  return '$healthy of ${pools.length} healthy';
}

/// A line of the Overview that says something without needing anybody.
///
/// [door] is where the notice leads, or null for one that is only read.
typedef TrueNasNotice = ({
  String title,
  String detail,
  StatusTone tone,
  AttentionDoor? door,
});

/// What the Notices section holds: the apps with an update first, then each
/// alert that is news (INFO or NOTICE, not dismissed), newest first.
List<TrueNasNotice> trueNasNotices(
  List<TrueNasAlert> alerts,
  List<TrueNasApp> apps, {
  required DateTime now,
}) {
  final updating = [
    for (final app in apps)
      if (app.upgradeAvailable) app.title,
  ];
  final news =
      alerts
          .where((alert) => !alert.dismissed && !alert.needsAttention)
          .toList()
        ..sort((a, b) => (b.datetimeMs ?? 0).compareTo(a.datetimeMs ?? 0));
  return [
    if (updating.isNotEmpty)
      (
        title: updating.length == 1
            ? 'Update for 1 app'
            : 'Updates for ${updating.length} apps',
        detail: updating.join(', '),
        tone: StatusTone.info,
        door: const AttentionDoor.tab(ServiceTab.apps),
      ),
    for (final alert in news)
      (
        title: trueNasAlertHeadline(alert),
        detail: alert.datetimeMs == null
            ? ''
            : formatDayWords(
                DateTime.fromMillisecondsSinceEpoch(alert.datetimeMs!),
                now: now,
              ),
        tone: StatusTone.neutral,
        door: null,
      ),
  ];
}

/// One line of the Overview's Running section.
typedef TrueNasLine = ({String title, String detail, StatusTone? detailTone});

/// The apps line: how many run, then the crashed and the updates, in that
/// order of precedence.
TrueNasLine trueNasAppsLine(List<TrueNasApp> apps) {
  final running = apps.where((app) => app.isRunning).length;
  final total = apps.length;
  final crashed = apps
      .where((app) => app.state.toUpperCase() == 'CRASHED')
      .length;
  final updates = apps.where((app) => app.upgradeAvailable).length;
  // None installed: `0 of 0 apps · All up to date` counted nothing and
  // vouched for it. The row still leads to the Apps tab, where one is added.
  if (total == 0) {
    return (
      title: 'No apps installed',
      detail: 'Add one from Apps',
      detailTone: null,
    );
  }
  final title = total == 1 ? '$running of 1 app' : '$running of $total apps';
  if (crashed > 0) {
    return (
      title: title,
      detail: '$crashed stopped unexpectedly',
      detailTone: StatusTone.warning,
    );
  }
  if (updates > 0) {
    return (
      title: title,
      detail: updates == 1 ? '1 has an update' : '$updates have an update',
      detailTone: StatusTone.info,
    );
  }
  return (title: title, detail: 'All up to date', detailTone: null);
}

/// The virtual machines or the containers line, or null when there are none
/// of that type: the Overview does not draw a line for a kind it does not run.
///
/// With one of the server's subsystems unread, the count is a floor and the
/// line says so, rather than vouching for instances nobody saw.
TrueNasLine? trueNasInstancesLine(
  TrueNasVirtListing listing, {
  required bool vms,
}) {
  final instances = listing.instances;
  if (listing.isPartial) {
    final running = instances.where((i) => i.isRunning).length;
    return (
      title: '$running+ ${vms ? 'virtual machines' : 'containers'} running',
      detail: 'Some could not be read',
      detailTone: StatusTone.warning,
    );
  }
  if (instances.isEmpty) return null;
  final total = instances.length;
  final running = instances.where((i) => i.isRunning).length;
  final off = instances.where((i) => !i.isRunning).toList();
  final noun = vms
      ? (total == 1 ? 'virtual machine' : 'virtual machines')
      : (total == 1 ? 'container' : 'containers');
  final title = '$running of $total $noun';
  if (off.isEmpty) {
    return (title: title, detail: 'All running', detailTone: null);
  }
  // A classic VM whose state TrueNAS could not read is not known to be off.
  final unread = off.where((i) => i.isUnread && !i.isIncus).length;
  if (unread > 0) {
    return (
      title: title,
      detail: unread == 1
          ? '1 has no known state'
          : '$unread have no known state',
      detailTone: null,
    );
  }
  if (off.length == 1) {
    return (
      title: title,
      detail: '${off.single.name} is off',
      detailTone: null,
    );
  }
  return (title: title, detail: '${off.length} are off', detailTone: null);
}

/// The services line: the running services by their names, up to three and
/// then the count, with how many are on and off.
TrueNasLine trueNasServicesLine(List<TrueNasServiceItem> services) {
  final running = [
    for (final service in services)
      if (service.running) serviceNameWord(service.name),
  ];
  final on = running.length;
  final off = services.length - on;
  final detail = '$on on$dotSeparator$off off';
  // TrueNAS answered with no services at all: `0 on · 0 off` is no detail.
  if (services.isEmpty) {
    return (title: 'No services', detail: 'None reported', detailTone: null);
  }
  if (running.isEmpty) {
    return (title: 'No services running', detail: detail, detailTone: null);
  }
  return (title: servicesNamed(running), detail: detail, detailTone: null);
}

/// The Machine section's rows: the CPU and memory fractions (0 to 1) and the
/// uptime's words. A figure TrueNAS did not give is absent, never `0%`.
List<({String value, String label})> trueNasMachineRows({
  double? cpuFraction,
  double? memoryFraction,
  String? uptime,
}) => [
  if (cpuFraction != null)
    (value: formatPercent(cpuFraction * 100), label: 'CPU'),
  if (memoryFraction != null)
    (value: formatPercent(memoryFraction * 100), label: 'Memory'),
  if (uptime != null) (value: uptime, label: 'Uptime'),
];
