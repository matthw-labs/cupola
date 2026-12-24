import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/capability/role_gate_provider.dart';
import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/lifecycle/poll_clock.dart';
import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/release_search/presentation/release_search_jobs_provider.dart';
import 'package:cupola/features/activity/data/activity_live.dart';
import 'package:cupola/features/discover/presentation/discover_provider.dart';
import 'package:cupola/features/home/data/home_live.dart';
import 'package:cupola/features/prowlarr/presentation/prowlarr_provider.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/services/presentation/services_decisions.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/shell/presentation/desktop/desktop_rail_services.dart'
    show faultCountsByService;
import 'package:cupola/features/tracearr/presentation/tracearr_provider.dart';

/// The number on Activity, in the phone's bar, the tablet's rail and the
/// desktop's sidebar alike.
typedef ActivityBadge = ({
  int count,

  /// Amber when something needs the person; blue when only requests and
  /// finished searches wait.
  StatusTone tone,

  /// The count is the least there is: a read it comes from stopped short.
  bool floor,

  /// What a screen reader hears after `Activity`: both counts, when both.
  String spoken,
});

/// The number on Activity, or null when nothing waits.
///
/// **Amber** when something needs the person: the faults as Needs you counts
/// them, each group weighing its own count (eighteen imports blocked alike are
/// eighteen, the problems people reported on Seerr as many as are open), the
/// operator's alone. **Blue** when no fault is left: the
/// requests waiting for an answer this account may give, and the finished
/// searches nobody has opened. Downloads in progress never count: they ask
/// for nothing. A service that did not answer is the sidebar's red, not a
/// number here.
///
/// The spoken words say both counts whichever colour wins: `3 need you, 2
/// requests wait for you`.
ActivityBadge? activityBadgeOf({
  required int faults,
  required bool faultsFloor,
  required int requests,
  required bool requestsFloor,
  required int searches,
}) {
  String figure(int count, bool floor) => floor ? 'at least $count' : '$count';
  final waiting = [
    if (requests > 0)
      '${figure(requests, requestsFloor)} '
          '${requests == 1 ? 'request waits' : 'requests wait'} '
          'for you',
    if (searches > 0)
      '$searches finished search${searches == 1 ? '' : 'es'} to look at',
  ];
  if (faults > 0) {
    return (
      count: faults,
      tone: StatusTone.warning,
      floor: faultsFloor,
      spoken: [
        '${figure(faults, faultsFloor)} '
            '${faults == 1 ? 'needs' : 'need'} you',
        ...waiting,
      ].join(', '),
    );
  }
  final blue = requests + searches;
  if (blue == 0) return null;
  return (
    count: blue,
    tone: StatusTone.info,
    floor: requestsFloor && requests > 0,
    spoken: waiting.join(', '),
  );
}

/// [activityBadgeOf] over what the shell holds: the stack's decisions, the
/// requests waiting, the finished searches. Faults are the operator's only.
final activityBadgeProvider = Provider<ActivityBadge?>((ref) {
  final operator = ref.watch(audienceProvider) == Audience.operator;
  final read = operator ? ref.watch(dashboardDecisionsProvider) : null;
  final faults = read == null
      ? 0
      : faultCountsByService(
          read.decisions,
          withReports: true,
        ).values.fold<int>(0, (sum, count) => sum + count);
  final waiting = ref.watch(pendingRequestCountProvider).value;
  return activityBadgeOf(
    faults: faults,
    faultsFloor: read?.coverage.isFloor ?? false,
    requests: waiting?.count ?? 0,
    requestsFloor: waiting?.floor ?? false,
    searches: ref.watch(unseenReleaseSearchCountProvider),
  );
});

/// How often the badge's own figures are read again while the shell is live.
const activityBadgeInterval = Duration(seconds: 60);

/// The window in which a read by the Activity requests poll counts as this
/// one: the slower of the Home and Activity live polls (whose ticks no longer
/// stand this poll aside, see below), plus a margin, so a tick that lands just
/// after a requests read still stands aside. Derived from their intervals,
/// never a literal.
final Duration _standAside =
    Duration(seconds: 5) +
    (homeLiveInterval > activityLiveInterval
        ? homeLiveInterval
        : activityLiveInterval);

/// What the faults are counted from and keeps its answer, a group per service:
/// one still being read holds back its own group and nobody else's.
///
/// Not Nginx Proxy Manager's certificates, which expire over days: a pull or
/// a Retry reads them.
final List<List<ProviderOrFamily>> _faultSources = [
  [prowlarrIndexerStatusProvider, prowlarrIndexerStatusForProvider],
  [tracearrFlaggedProvider],
  [pveReadingProvider, pveReadingForProvider],
];

/// What Seerr's part of the badge is counted from: the requests waiting and
/// the problems reported.
final List<ProviderOrFamily> _seerrSources = [
  pendingRequestCountProvider,
  pendingRequestsForProvider,
  issueCountProvider,
  latestOpenIssuesProvider,
];

/// The badge's clock: the decisions and the requests waiting, read again every
/// [activityBadgeInterval] while the app is on screen, so a number left on
/// Discover or Settings does not freeze. The shell watches it with
/// `watchWhileLive`; a glance away costs nothing.
///
/// The decisions only fold what their sources hold, and several of those keep
/// their answer until somebody drops them: read again without them, the badge
/// counted the same requests, reports, indexers, violations and nodes until
/// the app was restarted ([_faultSources], [_seerrSources]).
///
/// Seerr's stand aside when the Activity requests poll has read within
/// [_standAside], since that poll re-reads them all. The
/// Home and Activity live polls do not stand it aside: Home reads only
/// downloads, sessions and Tracearr, and Activity live reads only the queue
/// decision (plus sessions on the All view), so neither refreshes the other
/// decision sources the badge counts, and standing aside for them (every 30
/// and 15 seconds, inside a 35 second window) froze every fault kind but
/// queue and requests while either page was on screen.
/// `readAgainUnlessInFlight` already keeps a tick from reading twice over a
/// read still in flight.
final activityBadgePollProvider = Provider.autoDispose<void>((ref) {
  ref.gatedPoll(
    id: 'shell.badge',
    interval: activityBadgeInterval,
    onTick: () {
      for (final sources in _faultSources) {
        ref.readAgainUnlessInFlight(sources);
      }
      final clock = ref.read(pollClockProvider);
      if (!clock.ranWithin('activity.requests', _standAside)) {
        ref.readAgainUnlessInFlight(_seerrSources);
      }
      ref.readAgainUnlessInFlight([dashboardDecisionSourceProvider]);
    },
  );
});
