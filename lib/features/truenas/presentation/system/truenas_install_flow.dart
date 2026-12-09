import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/features/truenas/data/system_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/truenas_update.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// Where an update install stands on the Update page: the page's own install,
/// a job found on open, or a restart the page asked for.
sealed class TrueNasInstallFlow {
  const TrueNasInstallFlow();
}

/// Nothing in flight: the page shows what `update.status` says.
final class TrueNasFlowIdle extends TrueNasInstallFlow {
  const TrueNasFlowIdle();
}

/// The install job runs. [job] is null until its first read.
final class TrueNasFlowInstalling extends TrueNasInstallFlow {
  const TrueNasFlowInstalling({this.version, this.job});
  final String? version;
  final TrueNasInstallJob? job;
}

/// The install job failed. [offer] is what Retry installs again; null when the
/// install was found running rather than started here, so Retry has nothing
/// to repeat.
final class TrueNasFlowFailed extends TrueNasInstallFlow {
  const TrueNasFlowFailed({required this.reason, this.version, this.offer});
  final String? version;
  final String reason;
  final TrueNasUpdateAvailable? offer;
}

/// The install job succeeded: a restart finishes it.
final class TrueNasFlowInstalled extends TrueNasInstallFlow {
  const TrueNasFlowInstalled({this.version});
  final String? version;
}

/// How long the page waits for TrueNAS to come back before it says so. The
/// wait goes on after the line appears: a return still gets its toast.
const truenasRestartPatience = Duration(minutes: 15);

/// The restart was asked for and the page waits for TrueNAS to come back.
/// [sawDown] is set once a read failed: until then a read that answers may
/// still be the old system, before the reboot. [late] is set once the wait
/// passes [truenasRestartPatience].
final class TrueNasFlowRestarting extends TrueNasInstallFlow {
  const TrueNasFlowRestarting({
    this.version,
    this.sawDown = false,
    this.late = false,
  });
  final String? version;
  final bool sawDown;
  final bool late;
}

/// TrueNAS answered again after a restart. Shown once as a toast; the page
/// then acknowledges it and the flow returns to [TrueNasFlowIdle].
final class TrueNasFlowBack extends TrueNasInstallFlow {
  const TrueNasFlowBack({this.version});
  final String? version;
}

final truenasInstallFlowProvider =
    NotifierProvider<TrueNasInstallFlowNotifier, TrueNasInstallFlow>(
      TrueNasInstallFlowNotifier.new,
    );

/// How often the Update page reads the flow while it is on screen, or `null`
/// when there is nothing to read. The page's `VisibilityPoller` runs at this
/// interval and calls [TrueNasInstallFlowNotifier.poll]; the page's visibility
/// gate is what stops the reads when the page is hidden, covered or the app is
/// in the background.
Duration? truenasInstallPollEvery(TrueNasInstallFlow flow) => switch (flow) {
  TrueNasFlowInstalling() => TrueNasInstallFlowNotifier._pollEvery,
  TrueNasFlowRestarting() => TrueNasInstallFlowNotifier._restartProbeEvery,
  _ => null,
};

/// Starts an install, follows its job, and waits for the restart after it.
///
/// The notifier holds no timer. The provider outlives the page, and the install
/// is server-side, so the page's visibility gate drives the reads: it calls
/// [poll] at [truenasInstallPollEvery] while it is on screen, and nothing reads
/// while it is not. [attach] runs once when the page opens, to find an install
/// already running (started earlier, or from the web UI). The next open finds
/// the same job again.
class TrueNasInstallFlowNotifier extends Notifier<TrueNasInstallFlow> {
  static const _pollEvery = Duration(seconds: 2);
  static const _restartProbeEvery = Duration(seconds: 3);
  static const _installDeadline = Duration(hours: 1);

  static const _stoppedReason = 'TrueNAS stopped the install.';
  static const _didNotStartReason = 'The install did not start.';
  static const _stillRunningReason =
      'Still installing after an hour. Reopen this page to check.';

  DateTime? _deadline;
  bool _busy = false;

  /// Probes sent since the restart. The wait is counted in probes, so its
  /// length is the probe interval times this count, on any clock.
  int _restartProbes = 0;

  // What the poll watches: the install job, or the restart's probe.
  int? _jobId;
  String? _jobVersion;
  TrueNasUpdateAvailable? _jobOffer;

  TrueNasSystemApi get _api => ref.read(truenasSystemApiProvider);

  @override
  TrueNasInstallFlow build() => const TrueNasFlowIdle();

  /// The page opened. Looks for an install already running, when nothing is
  /// in flight here.
  Future<void> attach() async {
    if (state is! TrueNasFlowIdle) return;
    final job = await _quiet(_api.findRunningInstall);
    if (job == null || !ref.mounted || state is! TrueNasFlowIdle) return;
    _watch(job.id, version: job.version, offer: null);
  }

  /// One read of whatever the flow waits on: the install job, or the restart's
  /// probe. Does nothing in any other state. Called by the Update page at
  /// [truenasInstallPollEvery]; [_busy] keeps two polls from overlapping.
  Future<void> poll() async {
    switch (state) {
      case TrueNasFlowInstalling() when _jobId != null:
        await _tick(_jobId!);
      case TrueNasFlowRestarting():
        await _probeRestart();
      default:
    }
  }

  /// Starts [offer]. If the start throws, a job that began anyway (a reply
  /// lost after the send) is attached to rather than started a second time.
  Future<void> install(TrueNasUpdateAvailable offer) async {
    _forget();
    _set(TrueNasFlowInstalling(version: offer.version));
    final int id;
    try {
      id = await _api.startUpdateInstall(offer);
    } catch (error) {
      final running = await _quiet(_api.findRunningInstall);
      if (running != null) {
        _watch(
          running.id,
          version: offer.version ?? running.version,
          offer: offer,
        );
        return;
      }
      _set(
        TrueNasFlowFailed(
          version: offer.version,
          reason: error is TrueNasException
              ? error.message
              : _didNotStartReason,
          offer: offer,
        ),
      );
      return;
    }
    _watch(id, version: offer.version, offer: offer);
  }

  /// Asks TrueNAS to restart now. The reply never comes (the host goes down
  /// first), so nothing waits on it: the flow waits for a read to answer again.
  void restart({String? version}) {
    _forget();
    _restartProbes = 0;
    _set(TrueNasFlowRestarting(version: version));
    unawaited(_api.reboot().catchError((Object _) {}));
  }

  /// The page has shown [TrueNasFlowBack]: back to what the status says.
  void acknowledgeBack() {
    if (state is! TrueNasFlowBack) return;
    _set(const TrueNasFlowIdle());
  }

  /// Starts watching job [id]. Reads it once at once, so the page shows
  /// progress without waiting for the first poll.
  void _watch(
    int id, {
    required String? version,
    required TrueNasUpdateAvailable? offer,
  }) {
    _forget();
    _set(TrueNasFlowInstalling(version: version));
    _jobId = id;
    _jobVersion = version;
    _jobOffer = offer;
    _deadline = DateTime.now().add(_installDeadline);
    unawaited(_tick(id));
  }

  Future<void> _tick(int id) async {
    if (_busy) return;
    _busy = true;
    try {
      final TrueNasInstallJob? job;
      try {
        job = await _api.getInstallJob(id);
      } catch (_) {
        // A read that fails says nothing about the job; keep polling.
        return;
      }
      if (!ref.mounted) return;
      final version = _jobVersion;
      if (job != null && job.isDone) {
        _forget();
        _set(TrueNasFlowInstalled(version: job.version ?? version));
        ref.invalidate(truenasUpdateStatusProvider);
        return;
      }
      if (job != null && job.isFailed) {
        // Read before _forget clears the watch: Retry needs the offer.
        final failedOffer = _jobOffer;
        _forget();
        _set(
          TrueNasFlowFailed(
            version: version,
            reason: job.error ?? _stoppedReason,
            offer: failedOffer,
          ),
        );
        return;
      }
      if (_deadline != null && DateTime.now().isAfter(_deadline!)) {
        _forget();
        _set(TrueNasFlowFailed(version: version, reason: _stillRunningReason));
        return;
      }
      _set(TrueNasFlowInstalling(version: job?.version ?? version, job: job));
    } finally {
      _busy = false;
    }
  }

  Future<void> _probeRestart() async {
    if (_busy) return;
    _busy = true;
    try {
      final current = state;
      if (current is! TrueNasFlowRestarting) return;
      _restartProbes++;
      final late =
          current.late ||
          _restartProbes * _restartProbeEvery.inMilliseconds >=
              truenasRestartPatience.inMilliseconds;
      final String? running;
      try {
        running = await _api.getRunningVersion();
      } catch (_) {
        if (ref.mounted) {
          _set(
            TrueNasFlowRestarting(
              version: current.version,
              sawDown: true,
              late: late,
            ),
          );
        }
        return;
      }
      // An answer before any failed read is the old system still up.
      if (running == null || !current.sawDown || !ref.mounted) {
        if (ref.mounted && late != current.late) {
          _set(
            TrueNasFlowRestarting(
              version: current.version,
              sawDown: current.sawDown,
              late: late,
            ),
          );
        }
        return;
      }
      _forget();
      _set(TrueNasFlowBack(version: running));
      ref.invalidate(truenasUpdateStatusProvider);
    } finally {
      _busy = false;
    }
  }

  void _set(TrueNasInstallFlow next) {
    if (ref.mounted) state = next;
  }

  /// Ends the watch for good: the job is over or replaced.
  void _forget() {
    _deadline = null;
    _jobId = null;
    _jobVersion = null;
    _jobOffer = null;
  }
}

/// [call] answers null on any failure: a look-up that fails is not shown; the
/// page keeps what it has.
Future<T?> _quiet<T>(Future<T?> Function() call) async {
  try {
    return await call();
  } catch (_) {
    return null;
  }
}
