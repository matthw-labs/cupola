/// A module's Retry asks its failed sources again, driven through the app's
/// real clients on the profiles' fake network.
///
/// Downloads' and Arrived's Retry used to drop the summary and the merge. The
/// summary only delegates to the probe it awaits, and the merge awaits client
/// queues that hold a failure until somebody drops them, so a recovered
/// qBittorrent stayed missing from the queue and a recovered Radarr stayed
/// named at the top of the Home.
library;

import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/fault_band.dart';
import 'package:cupola/features/home/presentation/widgets/arrived_module.dart';
import 'package:cupola/features/home/presentation/widgets/downloads_module.dart';
import 'package:cupola/features/home/presentation/home_screen.dart';
import 'package:cupola/features/home/presentation/widgets/needs_you_banner.dart';

import '../../../test_helpers/profiles/profiles.dart';

/// Hosts that stop answering, then come back: while [down] says so, every
/// request to them fails the way a refused connection does.
void _goneWhile(
  ProfileNetwork network,
  Iterable<String> ids,
  bool Function() down,
) {
  NetworkReply? dead(NetworkRequest _) =>
      down() ? throw const SocketException('Connection refused') : null;
  for (final id in ids) {
    network
      ..on(id, 'GET', RegExp('.*'), dead)
      ..on(id, 'POST', RegExp('.*'), dead);
  }
}

Future<ProfileHarness> _pumpHome(
  WidgetTester tester,
  ConfigProfile profile, {
  required void Function(ProfileNetwork network) before,
}) async {
  final harness = await ProfileHarness.start(profile);
  before(harness.network);
  await tester.binding.setSurfaceSize(const Size(430, 6000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: harness.overrides,
      child: MaterialApp(theme: AppTheme.darkTheme(), home: const HomeScreen()),
    ),
  );
  await harness.settle(tester);
  return harness;
}

Finder _within(Type region, Finder matching) =>
    find.descendant(of: find.byType(region), matching: matching);

void main() {
  testWidgets('P1, every queue back: Downloads Retry brings back every '
      'client, not only the arrs', (tester) async {
    var down = true;
    final harness = await _pumpHome(
      tester,
      Profiles.p1,
      before: (network) => _goneWhile(network, const [
        WorldIds.radarr,
        WorldIds.radarr4k,
        WorldIds.sonarr,
        WorldIds.lidarr,
        WorldIds.qbittorrent,
        WorldIds.sabnzbd,
      ], () => down),
    );

    // No source answered: the module states no figure, and its fault line
    // stands under its heading.
    expect(find.text('Downloads'), findsOne);
    expect(find.textContaining('downloading'), findsNothing);
    expect(_within(HomeDownloadsModule, find.byType(FaultBand)), findsOne);

    down = false;
    await tester.tap(_within(HomeDownloadsModule, find.text('Retry')));
    await harness.settle(tester);

    // The arrs' queues are read straight off their clients and came back with
    // the merge; qBittorrent's and SABnzbd's are providers of their own that
    // kept the failure, and only dropping them brings their rows back.
    expect(_within(HomeDownloadsModule, find.byType(FaultBand)), findsNothing);
    // Both clients' rates are back in the sum: SABnzbd's rows are joined to
    // the 4K Radarr's, so its rate is the one thing only it can say.
    // Sintel waits its turn in SABnzbd: queued, not among the moving.
    expect(
      find.text(
        '4 moving\u00A0· 1 stuck\u00A0· 1 queued\u00A0· 40.4\u00A0MB/\u2060s',
      ),
      findsOne,
    );
    expect(find.textContaining('Not in the total'), findsNothing);

    await harness.unmount(tester);
  });

  testWidgets('P1, the arrs back: Arrived Retry re-asks whether they answer, '
      'so Needs you lets go of them', (tester) async {
    var down = true;
    final harness = await _pumpHome(
      tester,
      Profiles.p1,
      before: (network) => _goneWhile(network, const [
        WorldIds.radarr,
        WorldIds.radarr4k,
        WorldIds.sonarr,
        WorldIds.lidarr,
      ], () => down),
    );

    expect(find.text('Arrived'), findsOne);
    expect(find.textContaining('imported'), findsNothing);
    expect(
      _within(HomeArrivedModule, find.textContaining('Last 7 days')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(NeedsYouLine),
        matching: find.textContaining(
          'Radarr, Sonarr and Lidarr did not answer',
        ),
      ),
      findsOne,
      reason: 'the probes found the three arrs dark',
    );

    down = false;
    await tester.tap(_within(HomeArrivedModule, find.text('Retry')));
    await harness.settle(tester);

    // The Retry drops the week Arrived reads, not only the history page.
    expect(
      _within(HomeArrivedModule, find.text('Last 7 days\u00A0· 4 new')),
      findsOne,
    );
    // The probe itself was asked, not the summary that awaits its old answer.
    expect(find.textContaining('did not answer'), findsNothing);
    // What leads Needs you now is a fault of the stack, not a silence: its
    // way in is Review, never Retry.
    expect(
      find.descendant(
        of: find.byType(NeedsYouLine),
        matching: find.text('Review'),
      ),
      findsOne,
    );
    expect(
      find.descendant(
        of: find.byType(NeedsYouLine),
        matching: find.text('Retry'),
      ),
      findsNothing,
    );

    await harness.unmount(tester);
  });
}
