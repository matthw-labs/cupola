import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_interface_trial.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../../test_helpers/settings_scope.dart';
import '../../test_helpers/truenas_interface_fakes.dart';

/// A home with TrueNAS at 192.168.1.10, Radarr on the same machine, and Plex
/// on another machine. TrueNAS has a pinned certificate at its origin.
SettingsModel _home(SettingsModel s) => s
    .copyWithService(
      ServiceKey.truenas,
      url: 'https://192.168.1.10',
      apiKey: 'k',
    )
    .copyWithTrustedCertificate(url: 'https://192.168.1.10', fingerprint: 'ab')
    .copyWithService(
      ServiceKey.radarr,
      url: 'https://192.168.1.10:7878',
      apiKey: 'r',
    )
    .copyWithService(
      ServiceKey.sonarr,
      url: 'https://192.168.1.50:8989',
      apiKey: 's',
    );

const _enp3s0 = TrueNasInterface(
  name: 'enp3s0',
  type: 'PHYSICAL',
  linkState: 'LINK_STATE_UP',
  addresses: ['192.168.1.10/24'],
  ipv4Dhcp: false,
  configuredAliases: [
    TrueNasAlias(type: 'INET', address: '192.168.1.10', netmask: 24),
    TrueNasAlias(type: 'INET6', address: 'fe80::10', netmask: 64),
  ],
);

/// The address the tests move TrueNAS to.
const _newAddress = Ipv4Cidr('192.168.1.30', 24);

void main() {
  late TrialClock clock;
  late TrialDevice device;

  Future<ProviderContainer> setUp({
    String version = '25.04.2.6',
    List<String> removed = const [],
    bool gatewayKnown = true,
    String oldHost = '192.168.1.10',
    SettingsModel Function(SettingsModel)? customize,
  }) async {
    clock = TrialClock();
    device = TrialDevice(clock, oldHost: oldHost);
    final main = TrialMainClient(
      device,
      version: version,
      removed: removed,
      gatewayKnown: gatewayKnown,
    );
    final container = ProviderContainer(
      overrides: [
        ...await settingsScopeOverrides(
          configured: const [
            ServiceKey.truenas,
            ServiceKey.radarr,
            ServiceKey.sonarr,
          ],
          customize: customize ?? _home,
        ),
        truenasClientProvider.overrideWithValue(main),
        truenasProbeFactoryProvider.overrideWithValue(
          (reach, key) => TrialProbe(device, reach.url, key),
        ),
        truenasTrialClockProvider.overrideWithValue(() => clock.now),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  TrueNasInterfaceTrial notifier(ProviderContainer c) =>
      c.read(truenasInterfaceTrialProvider.notifier);

  TrialMainClient main(ProviderContainer c) =>
      c.read(truenasClientProvider) as TrialMainClient;

  SettingsModel settings(ProviderContainer c) =>
      c.read(currentSettingsProvider);

  test('reached and kept: TrueNAS moves with its pin, the other services sheet '
      'offers the services at the old host', () async {
    final c = await setUp();
    final trial = notifier(c);

    expect(
      await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress),
      isNull,
    );
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialTrying>());

    await trial.poll();
    final reached = c.read(truenasInterfaceTrialProvider);
    expect(reached, isA<TrialReached>());
    expect((reached as TrialReached).remaining, trueNasTrialSeconds);

    await trial.keep();
    final kept = c.read(truenasInterfaceTrialProvider);
    expect(kept, isA<TrialKept>());
    final movable = (kept as TrialKept).movable;
    expect(movable.map((i) => i.service), [ServiceKey.radarr]);

    final s = settings(c);
    final truenas = s.primaryOf(ServiceKey.truenas)!;
    expect(truenas.url, 'https://192.168.1.30');
    expect(s.pinForUrl('https://192.168.1.30'), 'ab');
    expect(s.pinForUrl('https://192.168.1.10'), isNull);
    // Radarr waits for the sheet.
    expect(s.primaryOf(ServiceKey.radarr)!.url, 'https://192.168.1.10:7878');

    await trial.moveOthers([]);
    expect(
      settings(c).primaryOf(ServiceKey.radarr)!.url,
      'https://192.168.1.10:7878',
      reason: 'an unticked service stays where it is',
    );
  });

  test('moveOthers moves the ticked services, keeping port and pin', () async {
    final c = await setUp();
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    await trial.poll();
    await trial.keep();
    final radarr =
        (c.read(truenasInterfaceTrialProvider) as TrialKept).movable.single;

    await trial.moveOthers([radarr.id]);
    final s = settings(c);
    expect(s.primaryOf(ServiceKey.radarr)!.url, 'https://192.168.1.30:7878');
    expect(s.primaryOf(ServiceKey.sonarr)!.url, 'https://192.168.1.50:8989');
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialIdle>());
  });

  test(
    'reached and gone back: the old host answers and the notice says so',
    () async {
      final c = await setUp();
      final trial = notifier(c);
      await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      await trial.poll();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialReached>());

      await trial.goBackNow();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialReturning>());
      await trial.poll();

      final idle = c.read(truenasInterfaceTrialProvider) as TrialIdle;
      expect(idle.notice, 'TrueNAS went back to the old settings.');
      expect(idle.amber, isFalse);
      expect(
        settings(c).primaryOf(ServiceKey.truenas)!.url,
        'https://192.168.1.10',
      );
    },
  );

  test(
    'not reached, then back on the old host when the countdown ends',
    () async {
      final c = await setUp();
      final trial = notifier(c);
      await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      device.blocked.add('192.168.1.30');

      await trial.poll();
      // Inside the grace window after the commit: still trying, not amber.
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialTrying>());

      clock.advance(16);
      await trial.poll();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialNotReached>());

      clock.advance(trueNasTrialSeconds + 1 - 16);
      // The countdown's end returns Cupola to the old host in the same tick.
      await trial.poll();
      expect(device.live, {'192.168.1.10'});
      final idle = c.read(truenasInterfaceTrialProvider) as TrialIdle;
      expect(idle.notice, 'TrueNAS went back to the old settings.');
      expect(
        settings(c).primaryOf(ServiceKey.truenas)!.url,
        'https://192.168.1.10',
      );
    },
  );

  test(
    'a host that never answers gives up after the two-minute window',
    () async {
      final c = await setUp();
      final trial = notifier(c);
      await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      device.blocked.addAll(['192.168.1.30', '192.168.1.10']);

      await trial.poll();
      clock.advance(trueNasTrialSeconds);
      await trial.poll();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialReturning>());

      clock.advance(TrueNasInterfaceTrial.returnWindow.inSeconds);
      await trial.poll();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialUnreachable>());
    },
  );

  test(
    'DHCP after the change: Cupola tries the old host, and says so',
    () async {
      final c = await setUp();
      final trial = notifier(c);
      await trial.start(iface: _enp3s0, ipv4Dhcp: true, address: null);

      final trying = c.read(truenasInterfaceTrialProvider) as TrialTrying;
      expect(trying.run.path, TrialPath.dhcp);
      expect(trying.run.newHost, '192.168.1.10');

      await trial.poll();
      expect(device.probed, contains('192.168.1.10'));
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialReached>());

      await trial.keep();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialIdle>());
      expect(
        settings(c).primaryOf(ServiceKey.truenas)!.url,
        'https://192.168.1.10',
      );
    },
  );

  test('the host is a name: nothing moves on keep', () async {
    final c = await setUp(
      oldHost: 'nas.local',
      customize: (s) => _home(s).copyWithService(
        ServiceKey.truenas,
        url: 'https://nas.local',
        apiKey: 'k',
      ),
    );
    final trial = notifier(c);
    device.names.add('nas.local');
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);

    final trying = c.read(truenasInterfaceTrialProvider) as TrialTrying;
    expect(trying.run.newHost, 'nas.local');
    expect(trying.run.moves, isFalse);

    await trial.poll();
    await trial.keep();
    expect(settings(c).primaryOf(ServiceKey.truenas)!.url, 'https://nas.local');
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialIdle>());
  });

  test(
    '25.10 saves the gateway before the commit, and 25.04 never asks',
    () async {
      final c25 = await setUp(
        version: '25.10.9',
        removed: const ['ipv4gateway'],
      );
      await notifier(
        c25,
      ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      final calls25 = main(c25).calls;
      expect(calls25, contains('interface.save_network_config'));
      expect(
        calls25.indexOf('interface.save_network_config'),
        lessThan(calls25.indexOf('interface.commit')),
      );
      expect(main(c25).saved['ipv4gateway'], '192.168.1.1');

      final c04 = await setUp(removed: const ['ipv4gateway']);
      await notifier(
        c04,
      ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      expect(main(c04).calls, isNot(contains('interface.save_network_config')));
      expect(
        main(c04).calls,
        isNot(contains('interface.network_config_to_be_removed')),
      );
    },
  );

  test('25.10 with a gateway it cannot keep refuses before the commit, and '
      'undoes the staged change', () async {
    final c = await setUp(
      version: '25.10.9',
      removed: const ['ipv4gateway'],
      gatewayKnown: false,
    );
    final failure = await notifier(
      c,
    ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    expect(failure?.message, contains('Cupola cannot keep'));
    expect(main(c).calls, isNot(contains('interface.commit')));
    expect(main(c).calls, contains('interface.rollback'));
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialIdle>());
  });

  test('a version read that fails refuses before anything is staged', () async {
    final c = await setUp(version: '25.10.9', removed: const ['ipv4gateway']);
    main(c).failures['system.version'] = StateError('no reply');

    final failure = await notifier(
      c,
    ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    expect(failure?.message, 'Could not read the TrueNAS version. Retry.');
    expect(main(c).calls, isNot(contains('interface.update')));
    expect(main(c).calls, isNot(contains('interface.commit')));
  });

  test(
    'a failure after staging undoes the staged change before refusing',
    () async {
      final c = await setUp(version: '25.10.9', removed: const ['ipv4gateway']);
      main(c).failures['network.configuration.config'] = StateError('no reply');

      final failure = await notifier(
        c,
      ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      expect(
        failure?.message,
        'Could not reach TrueNAS to change the interface. Retry.',
      );
      expect(main(c).calls, contains('interface.update'));
      expect(main(c).calls, contains('interface.rollback'));
      expect(main(c).calls, isNot(contains('interface.commit')));
    },
  );

  test(
    '25.10 with only a name server at risk and no gateway still starts',
    () async {
      final c = await setUp(
        version: '25.10.9',
        removed: const ['nameserver1'],
        gatewayKnown: false,
      );

      final failure = await notifier(
        c,
      ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      expect(failure, isNull);
      expect(main(c).saved.containsKey('ipv4gateway'), isFalse);
      expect(main(c).saved['nameserver1'], '192.168.1.1');
      expect(main(c).calls, contains('interface.commit'));
    },
  );

  test('a lost commit reply is trying, not a failure', () async {
    final c = await setUp();
    main(c).failures['interface.commit'] = TimeoutException('no reply');

    final failure = await notifier(
      c,
    ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    expect(failure, isNull);
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialTrying>());
  });

  test(
    'a refusal before the commit is returned, not turned into a trial',
    () async {
      final c = await setUp();
      main(c).failures['interface.update'] = const TrueNasRpcException(
        '[EINVAL] The network 192.168.1.30/24 is already in use.',
      );

      final failure = await notifier(
        c,
      ).start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      expect(
        failure?.message,
        '[EINVAL] The network 192.168.1.30/24 is already in use.',
      );
      expect(main(c).calls, isNot(contains('interface.commit')));
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialIdle>());
    },
  );

  test(
    'a pending trial when the page opens is found, not started over',
    () async {
      final c = await setUp();
      device.commit('192.168.1.30');
      device.live = {'192.168.1.10'};

      await notifier(c).attach();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialPending>());
      expect(main(c).calls, contains('interface.has_pending_changes'));
      expect(main(c).calls, isNot(contains('interface.update')));
    },
  );

  test(
    'probes run at most every three seconds, and only while polled',
    () async {
      final c = await setUp();
      final trial = notifier(c);
      await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      device.blocked.add('192.168.1.30');

      await trial.poll();
      await trial.poll();
      expect(device.probed.where((h) => h == '192.168.1.30'), hasLength(1));

      clock.advance(2);
      await trial.poll();
      expect(device.probed.where((h) => h == '192.168.1.30'), hasLength(1));

      clock.advance(1);
      await trial.poll();
      expect(device.probed.where((h) => h == '192.168.1.30'), hasLength(2));
    },
  );

  test('probe failures stay Trying through the grace window; a failure after '
      'it shows amber, and a later success shows Reached', () async {
    final c = await setUp();
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    device.blocked.add('192.168.1.30');

    for (var t = 1; t <= 15; t++) {
      clock.advance(1);
      await trial.poll();
      expect(
        c.read(truenasInterfaceTrialProvider),
        isA<TrialTrying>(),
        reason: 'a failure at ${t}s is still trying inside the grace window',
      );
    }

    clock.advance(1);
    await trial.poll();
    expect(
      c.read(truenasInterfaceTrialProvider),
      isA<TrialNotReached>(),
      reason: 'a failure at 16s is after the grace window',
    );

    device.blocked.clear();
    for (var t = 17; t <= 20; t++) {
      clock.advance(1);
      await trial.poll();
    }
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialReached>());
  });

  test('a checkin reply lost and not landed: the read-back still pends, so '
      'Reached again with the notice', () async {
    final c = await setUp();
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    await trial.poll();
    device.lost['interface.checkin'] = false;

    await trial.keep();
    final again = c.read(truenasInterfaceTrialProvider) as TrialReached;
    expect(again.notice, 'TrueNAS did not confirm. Press Keep again.');
    expect(device.pending, isTrue);
    expect(
      settings(c).primaryOf(ServiceKey.truenas)!.url,
      'https://192.168.1.10',
    );
  });

  test('a checkin reply lost but landed: the interface settles it as kept, '
      'and the address moves', () async {
    final c = await setUp();
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    await trial.poll();
    device.lost['interface.checkin'] = true;

    await trial.keep();
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialKept>());
    expect(
      settings(c).primaryOf(ServiceKey.truenas)!.url,
      'https://192.168.1.30',
    );
  });

  test('a checkin reply lost but landed at the same host: settled by the '
      'interface, kept, nothing moves', () async {
    final c = await setUp(
      oldHost: 'nas.local',
      customize: (s) => _home(s).copyWithService(
        ServiceKey.truenas,
        url: 'https://nas.local',
        apiKey: 'k',
      ),
    );
    device.names.add('nas.local');
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    await trial.poll();
    device.lost['interface.checkin'] = true;

    await trial.keep();
    final idle = c.read(truenasInterfaceTrialProvider) as TrialIdle;
    expect(idle.notice, 'TrueNAS keeps the new settings.');
    expect(settings(c).primaryOf(ServiceKey.truenas)!.url, 'https://nas.local');
  });

  test(
    'returning at the same host with the settings back: went back',
    () async {
      final c = await setUp(
        oldHost: 'nas.local',
        customize: (s) => _home(s).copyWithService(
          ServiceKey.truenas,
          url: 'https://nas.local',
          apiKey: 'k',
        ),
      );
      device.names.add('nas.local');
      final trial = notifier(c);
      await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
      await trial.poll();
      await trial.goBackNow();
      expect(c.read(truenasInterfaceTrialProvider), isA<TrialReturning>());

      await trial.poll();
      final idle = c.read(truenasInterfaceTrialProvider) as TrialIdle;
      expect(idle.notice, 'TrueNAS went back to the old settings.');
    },
  );

  test('returning while TrueNAS\'s clock is a few seconds behind: a trial '
      'still pending is asked again, not settled as pending', () async {
    final c = await setUp(
      oldHost: 'nas.local',
      customize: (s) => _home(s).copyWithService(
        ServiceKey.truenas,
        url: 'https://nas.local',
        apiKey: 'k',
      ),
    );
    device.names.add('nas.local');
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    // TrueNAS goes back three seconds after this phone's clock runs out.
    device.revertAt = device.revertAt!.add(const Duration(seconds: 3));

    device.blocked.add('nas.local');
    clock.advance(20);
    await trial.poll();
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialNotReached>());

    device.blocked.clear();
    clock.advance(40);
    await trial.poll();
    expect(device.pending, isTrue);
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialReturning>());

    clock.advance(4);
    await trial.poll();
    final idle = c.read(truenasInterfaceTrialProvider) as TrialIdle;
    expect(idle.notice, 'TrueNAS went back to the old settings.');
  });

  test('returning at the same host with the new settings: kept', () async {
    final c = await setUp(
      oldHost: 'nas.local',
      customize: (s) => _home(s).copyWithService(
        ServiceKey.truenas,
        url: 'https://nas.local',
        apiKey: 'k',
      ),
    );
    device.names.add('nas.local');
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    device.checkin();

    await trial.poll();
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialReturning>());
    await trial.poll();
    final idle = c.read(truenasInterfaceTrialProvider) as TrialIdle;
    expect(idle.notice, 'TrueNAS keeps the new settings.');
    expect(settings(c).primaryOf(ServiceKey.truenas)!.url, 'https://nas.local');
  });

  test('returning with the old host silent and the new settings held at the '
      'new host: kept, and the address moves', () async {
    final c = await setUp();
    final trial = notifier(c);
    await trial.start(iface: _enp3s0, ipv4Dhcp: false, address: _newAddress);
    device.checkin();

    await trial.poll();
    await trial.poll();
    expect(c.read(truenasInterfaceTrialProvider), isA<TrialKept>());
    expect(
      settings(c).primaryOf(ServiceKey.truenas)!.url,
      'https://192.168.1.30',
    );
  });
}
