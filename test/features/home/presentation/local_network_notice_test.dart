import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/capability/audience.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/platform/local_network_access.dart';
import 'package:cupola/core/widgets/brief_failure_line.dart';
import 'package:cupola/features/home/data/home_layout_provider.dart';
import 'package:cupola/features/home/domain/home_layout.dart';
import 'package:cupola/features/home/domain/home_module.dart';
import 'package:cupola/features/home/presentation/home_screen.dart';
import 'package:cupola/features/requests/data/my_requests_provider.dart';
import 'package:cupola/features/settings/data/local_network_standing.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/shell/domain/shell_audience.dart';
import 'package:cupola/features/shell/domain/stack_health.dart';

import '../../../test_helpers/profiles/profiles.dart';

const _line = 'This device is keeping Cupola off the local network';
const _phone = Size(390, 2400);

/// The permission refused, for every connection the profile holds.
List<Override> _standing(LocalNetworkAccess access) => [
  localNetworkStandingProvider.overrideWith(() => _Standing(access)),
];

class _Standing extends LocalNetworkStandingNotifier {
  _Standing(this._access);

  final LocalNetworkAccess _access;

  @override
  LocalNetworkStanding build() => LocalNetworkStanding(
    access: _access,
    atHome: {
      for (final instance in ref.read(currentSettingsProvider).instances)
        instance.id,
    },
  );
}

class _Requester extends ShellAudienceNotifier {
  @override
  Audience build() => Audience.requester;
}

class _NothingShown extends HomeLayoutNotifier {
  @override
  HomeLayout build() => HomeLayout.defaultFor(
    Audience.operator,
  ).switched(HomeModule.needsYou, on: false);
}

/// The permission the whole app stands on is missing: the Home says it once,
/// over everything, with the way to give it.
void main() {
  testWidgets('says it once, in place of the servers it keeps silent', (
    tester,
  ) async {
    final harness = await pumpWithProfile(
      tester,
      Profiles.p1,
      child: const HomeScreen(),
      overrides: [
        ..._standing(LocalNetworkAccess.denied),
        unreachableServicesProvider.overrideWithValue(const [
          ServiceKey.radarr,
          ServiceKey.sonarr,
        ]),
      ],
      surfaceSize: _phone,
    );

    expect(find.text(_line), findsOne);
    expect(
      find.textContaining('Radarr and Sonarr did not answer'),
      findsNothing,
    );
    await harness.unmount(tester);
  });

  testWidgets('cannot be hidden with the modules', (tester) async {
    final harness = await pumpWithProfile(
      tester,
      Profiles.p1,
      child: const HomeScreen(),
      overrides: [
        ..._standing(LocalNetworkAccess.denied),
        homeLayoutProvider.overrideWith(_NothingShown.new),
      ],
      surfaceSize: _phone,
    );

    expect(find.text(_line), findsOne);
    await harness.unmount(tester);
  });

  testWidgets('the requester has it too, in place of their failure line', (
    tester,
  ) async {
    final harness = await pumpWithProfile(
      tester,
      Profiles.p3,
      child: const HomeScreen(),
      overrides: [
        ..._standing(LocalNetworkAccess.denied),
        shellAudienceProvider.overrideWith(_Requester.new),
        requesterHomeFailureProvider.overrideWithValue(
          const ClassifiedFailure(ServiceFailureReason.unreachable),
        ),
      ],
      surfaceSize: _phone,
    );

    expect(find.text(_line), findsOne);
    expect(find.byType(BriefFailureLine), findsNothing);
    await harness.unmount(tester);
  });

  testWidgets('is absent while the permission is open or not known', (
    tester,
  ) async {
    for (final access in [
      LocalNetworkAccess.granted,
      LocalNetworkAccess.unrestricted,
      LocalNetworkAccess.unknown,
    ]) {
      final harness = await pumpWithProfile(
        tester,
        Profiles.p1,
        child: const HomeScreen(),
        overrides: _standing(access),
        surfaceSize: _phone,
      );
      expect(find.text(_line), findsNothing, reason: '$access');
      await harness.unmount(tester);
    }
  });

  testWidgets('its button is the way out, named by what it does', (
    tester,
  ) async {
    final called = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(LocalNetworkPermission.channel, (
      call,
    ) async {
      called.add(call.method);
      return true;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        LocalNetworkPermission.channel,
        null,
      ),
    );

    for (final (platform, action, method) in [
      (TargetPlatform.android, 'Allow', 'repair'),
      (TargetPlatform.iOS, 'Open Settings', 'openSettings'),
      (TargetPlatform.macOS, 'Open Settings', 'openSettings'),
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      called.clear();
      final harness = await pumpWithProfile(
        tester,
        Profiles.p1,
        child: const HomeScreen(),
        overrides: _standing(LocalNetworkAccess.denied),
        surfaceSize: _phone,
      );

      expect(
        find.bySemanticsLabel('$_line. $action'),
        findsOne,
        reason: '$platform',
      );
      await tester.tap(find.text(_line));
      await tester.pump();
      expect(called, contains(method), reason: '$platform');
      await harness.unmount(tester);
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
