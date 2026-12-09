import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';
import 'package:cupola/features/truenas/domain/models/app_live.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

final truenasAppsProvider = FutureProvider.autoDispose<List<TrueNasApp>>((
  ref,
) async {
  ref.watch(truenasClientProvider);
  return ref.watch(truenasAppsApiProvider).getApps();
}, retry: noProviderRetry);

final truenasAppProvider = FutureProvider.autoDispose
    .family<TrueNasApp?, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasAppsApiProvider).getApp(name);
    }, retry: noProviderRetry);

/// The next version's changelog, read only for an app with an update. A
/// failure is the card's business: it still offers the update, without text.
final truenasAppUpgradeSummaryProvider = FutureProvider.autoDispose
    .family<TrueNasUpgradeSummary, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasAppsApiProvider).upgradeSummary(name);
    }, retry: noProviderRetry);

/// Versions the app can go back to. A failure hides the earlier-versions row
/// rather than promising a rollback the app cannot do.
final truenasAppRollbackVersionsProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, name) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasAppsApiProvider).rollbackVersions(name);
    }, retry: noProviderRetry);

/// How often the app page's resource line reads a fresh `app.stats` frame.
const truenasAppStatsInterval = 5;

/// The most lines a Logs page keeps in memory. A container logs without end,
/// so the oldest go first.
const truenasLogLineCap = 1000;

/// How many lines the Logs page asks the server for first (`tail_lines`).
const truenasLogTailLines = 200;

/// One app's live figures, read from the shared `app.stats` subscription and
/// kept to [name]. The subscription lives as long as the page that watches it.
final truenasAppStatsProvider = StreamProvider.autoDispose
    .family<TrueNasAppStats?, String>((ref, name) async* {
      final client = ref.watch(truenasClientProvider);
      await for (final params in client.subscribe('app.stats', {
        'interval': truenasAppStatsInterval,
      })) {
        // The replay marker carries no figures: the last figure stays.
        if (params['msg'] == truenasResubscribedMarker) continue;
        yield TrueNasAppStats.forApp(params['fields'], name);
      }
    }, retry: noProviderRetry);

/// The Logs page's state: the lines read so far, oldest first, and whether the
/// server has ended the stream.
class TrueNasContainerLog {
  const TrueNasContainerLog({required this.lines, required this.ended});

  final List<TrueNasLogLine> lines;

  /// True once the server ended the stream cleanly: the container stopped or
  /// the follow finished. A failure is an error, not an end.
  final bool ended;
}

/// The lines a Logs page holds after one subscription frame. A replay marker
/// (after a reconnect) empties them, because the server sends the tail again;
/// a line adds to them, the oldest past [cap] going; any other frame leaves
/// them as they are and returns the same list.
List<TrueNasLogLine> logLinesAfterFrame(
  List<TrueNasLogLine> lines,
  Map<String, dynamic> params, {
  required int cap,
}) {
  if (params['msg'] == truenasResubscribedMarker) {
    return const <TrueNasLogLine>[];
  }
  final line = TrueNasLogLine.tryFromFields(params['fields']);
  if (line == null) return lines;
  return keepNewestLines(lines, line, cap: cap);
}

/// The key of a container's log: its app and container id.
typedef TrueNasLogKey = ({String appName, String containerId});

/// The last [truenasLogTailLines] lines of a container, then each new line as
/// the container writes it. Holds at most [truenasLogLineCap] lines.
final truenasContainerLogProvider = StreamProvider.autoDispose
    .family<TrueNasContainerLog, TrueNasLogKey>((ref, key) async* {
      final client = ref.watch(truenasClientProvider);
      var lines = const <TrueNasLogLine>[];
      // Subscribed, nothing yet: the page says `No lines yet.` until a line.
      yield const TrueNasContainerLog(lines: [], ended: false);
      await for (final params in client.subscribe('app.container_log_follow', {
        'app_name': key.appName,
        'container_id': key.containerId,
        'tail_lines': truenasLogTailLines,
      })) {
        final next = logLinesAfterFrame(lines, params, cap: truenasLogLineCap);
        if (identical(next, lines)) continue;
        lines = next;
        yield TrueNasContainerLog(lines: lines, ended: false);
      }
      yield TrueNasContainerLog(lines: lines, ended: true);
    }, retry: noProviderRetry);
