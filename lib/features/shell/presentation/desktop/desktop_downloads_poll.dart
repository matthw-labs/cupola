import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/lifecycle/poll_clock.dart';
import 'package:cupola/features/activity/data/activity_live.dart';
import 'package:cupola/features/home/data/home_live.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/transmission/presentation/transmission_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The downloads the desktop's chrome draws from (the rail's lights, the
/// window's count of decisions), read again every [homeLiveInterval].
///
/// The desktop shell keeps that graph alive whatever page is open, and the
/// queue it draws from used to start again at every three-second tick of a
/// download client's own page, with an arr queue read behind it each time. It
/// now reads the clients' lists as they stand (`services_provider.dart`), and
/// this poll is what keeps the chrome current when no Home or Activity poll is
/// on: those two read the same group on their own clocks, and this one stands
/// aside while either has just run.
///
/// The polls that already read the group on their own clocks: the id each one
/// notes on its clock (`PollClock.note`) and its interval. Each id is the
/// literal its `gatedPoll` registers: `home.live` (`home_live.dart`),
/// `activity.live` (All), `activity.downloads` (the Downloads view and its
/// inspector), `sidebar.inflight` (`activity_live.dart`), and the four download
/// clients' list polls, whose intervals are the constants beside each provider.
const readersOfTheGroup = <({String id, Duration interval})>[
  (id: 'home.live', interval: homeLiveInterval),
  (id: 'activity.live', interval: activityLiveInterval),
  (id: 'activity.downloads', interval: activityLiveInterval),
  (id: 'sidebar.inflight', interval: homeLiveInterval),
  (id: 'qbittorrent.list', interval: qbittorrentPollInterval),
  (id: 'transmission.queue', interval: transmissionPollInterval),
  (id: 'sabnzbd.queue', interval: sabnzbdPollInterval),
  (id: 'nzbget.queue', interval: nzbgetPollInterval),
];

/// How long after a reader ticked the chrome stands aside: the longest interval
/// among [readersOfTheGroup] plus five seconds, so a reader that ticks at its
/// slowest still counts as having just read the group.
final desktopStandAsideWindow =
    readersOfTheGroup
        .map((reader) => reader.interval)
        .reduce((longest, next) => next > longest ? next : longest) +
    const Duration(seconds: 5);

/// Watched by the desktop shell and nothing else: a phone has no graph that
/// needs it, since nothing there outlives its page.
final desktopDownloadsPollProvider = Provider.autoDispose<void>((ref) {
  final anything = ref.watch(
    currentSettingsProvider.select(
      (settings) => ServiceKey.values.any(settings.isServiceConfigured),
    ),
  );
  if (!anything) return;
  ref.gatedPoll(
    id: 'desktop.downloads',
    interval: homeLiveInterval,
    onTick: () {
      final clock = ref.read(pollClockProvider);
      if (readersOfTheGroup.any(
        (reader) => clock.ranWithin(reader.id, desktopStandAsideWindow),
      )) {
        return;
      }
      ref.readAgainUnlessInFlight(homeDownloadsSources);
    },
  );
});
