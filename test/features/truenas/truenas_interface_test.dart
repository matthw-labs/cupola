import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';

void main() {
  group('interfaceAddressError', () {
    test('an IPv4 address with a prefix from 1 to 32 is valid', () {
      expect(interfaceAddressError('192.168.1.20/24'), isNull);
      expect(interfaceAddressError(' 10.0.0.1/1 '), isNull);
      expect(interfaceAddressError('10.0.0.1/32'), isNull);
    });

    test('an empty address, a missing prefix and a bad IPv4 each say why', () {
      expect(
        interfaceAddressError(''),
        'Enter an address, such as 192.168.1.20/24.',
      );
      expect(
        interfaceAddressError('192.168.1.20'),
        'Add the prefix length after a slash, such as /24.',
      );
      expect(
        interfaceAddressError('192.168.1/24'),
        'That is not an IPv4 address.',
      );
      expect(
        interfaceAddressError('192.168.1.300/24'),
        'That is not an IPv4 address.',
      );
      expect(
        interfaceAddressError('fe80::1/64'),
        'That is not an IPv4 address.',
      );
    });

    test('a prefix outside 1 to 32, or not a number, is refused', () {
      const sentence = 'The prefix must be a number from 1 to 32.';
      expect(interfaceAddressError('192.168.1.20/0'), sentence);
      expect(interfaceAddressError('192.168.1.20/33'), sentence);
      expect(interfaceAddressError('192.168.1.20/x'), sentence);
      expect(interfaceAddressError('192.168.1.20/'), sentence);
    });
  });

  test('parseInterfaceAddress reads the address and prefix', () {
    final cidr = parseInterfaceAddress('192.168.1.20/24');
    expect(cidr?.address, '192.168.1.20');
    expect(cidr?.prefix, 24);
    expect(parseInterfaceAddress('192.168.1.20'), isNull);
  });

  group('aliasesWithFirstIpv4', () {
    const v4a = TrueNasAlias(
      type: 'INET',
      address: '192.168.1.10',
      netmask: 24,
    );
    const v4b = TrueNasAlias(type: 'INET', address: '10.0.0.5', netmask: 8);
    const v6 = TrueNasAlias(type: 'INET6', address: 'fe80::10', netmask: 64);
    const next = TrueNasAlias(
      type: 'INET',
      address: '192.168.1.30',
      netmask: 24,
    );

    test('only the first IPv4 alias is replaced; IPv6 and the rest stay', () {
      expect(aliasesWithFirstIpv4([v6, v4a, v4b], next), [v6, next, v4b]);
    });

    test('an interface with no IPv4 alias gets the new one at the end', () {
      expect(aliasesWithFirstIpv4([v6], next), [v6, next]);
    });
  });

  test('the alias payload is exactly type, address and an integer netmask', () {
    const alias = TrueNasAlias(
      type: 'INET',
      address: '192.168.1.30',
      netmask: 24,
    );
    expect(alias.toJson(), {
      'type': 'INET',
      'address': '192.168.1.30',
      'netmask': 24,
    });
  });

  test('the model reads configured aliases, and refuses to invent them', () {
    final iface = TrueNasInterface.fromJson({
      'name': 'enp3s0',
      'ipv4_dhcp': false,
      'aliases': [
        {'type': 'INET', 'address': '192.168.1.10', 'netmask': 24},
        {'type': 'INET6', 'address': 'fe80::10', 'netmask': 64},
        {'type': 'INET', 'address': '', 'netmask': 24},
      ],
      'state': {'link_state': 'LINK_STATE_UP', 'aliases': <Object>[]},
      'mtu': 1500,
      'bridge_members': [
        {'name': 'enp1s0'},
        'enp2s0',
      ],
    });
    expect(iface.configuredAliases?.length, 2);
    expect(iface.mtu, 1500);
    expect(iface.bridgeMembers, ['enp1s0', 'enp2s0']);

    final unsent = TrueNasInterface.fromJson({'name': 'enp1s0'});
    expect(unsent.configuredAliases, isNull);
  });

  group('trialHostFor', () {
    const iface = TrueNasInterface(
      name: 'enp3s0',
      type: 'PHYSICAL',
      addresses: ['192.168.1.10/24'],
    );
    const other = TrueNasInterface(
      name: 'enp2s0',
      type: 'PHYSICAL',
      addresses: ['192.168.1.50/24'],
    );

    test(
      'at home, through an address this interface carries: the new address',
      () {
        final host = trialHostFor(
          oldHost: '192.168.1.10',
          dhcpAfter: false,
          onHome: true,
          iface: iface,
          newAddress: '192.168.1.30',
        );
        expect(host.host, '192.168.1.30');
        expect(host.path, TrialPath.moved);
      },
    );

    test('DHCP after the change on the carrying interface: the old host, and '
        'the DHCP path', () {
      final host = trialHostFor(
        oldHost: '192.168.1.10',
        dhcpAfter: true,
        onHome: true,
        iface: iface,
        newAddress: null,
      );
      expect(host.host, '192.168.1.10');
      expect(host.path, TrialPath.dhcp);
    });

    test('DHCP on another interface: the host stays, and the change does not '
        'touch it', () {
      final host = trialHostFor(
        oldHost: '192.168.1.10',
        dhcpAfter: true,
        onHome: true,
        iface: const TrueNasInterface(name: 'enp2s0', type: 'PHYSICAL'),
        newAddress: null,
      );
      expect(host.host, '192.168.1.10');
      expect(host.path, TrialPath.untouched);
    });

    test('a fixed address on another interface: the host stays, untouched', () {
      final host = trialHostFor(
        oldHost: '192.168.1.10',
        dhcpAfter: false,
        onHome: true,
        iface: other,
        newAddress: '192.168.1.60',
      );
      expect(host.host, '192.168.1.10');
      expect(host.path, TrialPath.untouched);
    });

    test('a name, the address away from home: the host stays, untouched', () {
      final name = trialHostFor(
        oldHost: 'nas.local',
        dhcpAfter: false,
        onHome: true,
        iface: iface,
        newAddress: '192.168.1.30',
      );
      expect(name.host, 'nas.local');
      expect(name.path, TrialPath.untouched);

      final away = trialHostFor(
        oldHost: '192.168.1.10',
        dhcpAfter: false,
        onHome: false,
        iface: iface,
        newAddress: '192.168.1.30',
      );
      expect(away.host, '192.168.1.10');
      expect(away.path, TrialPath.untouched);
    });

    test('a name with DHCP on the interface: still untouched, not DHCP', () {
      final name = trialHostFor(
        oldHost: 'nas.local',
        dhcpAfter: true,
        onHome: true,
        iface: iface,
        newAddress: null,
      );
      expect(name.host, 'nas.local');
      expect(name.path, TrialPath.untouched);
    });
  });

  test('movedUrl keeps the scheme and the port, and moves only the host', () {
    expect(
      movedUrl('https://192.168.1.10', '192.168.1.30'),
      'https://192.168.1.30',
    );
    expect(
      movedUrl('https://192.168.1.10:7878', '192.168.1.30'),
      'https://192.168.1.30:7878',
    );
    expect(
      movedUrl('http://192.168.1.10:9000/', '192.168.1.30'),
      'http://192.168.1.30:9000',
    );
  });

  test('the kept-network sentence names what TrueNAS keeps', () {
    expect(
      keptNetworkSentence(
        toBeRemoved: const ['ipv4gateway', 'nameserver1'],
        gateway: '192.168.1.1',
        nameservers: const ['192.168.1.1'],
      ),
      'TrueNAS keeps the gateway 192.168.1.1 and the name servers it has now.',
    );
    expect(
      keptNetworkSentence(
        toBeRemoved: const ['ipv4gateway'],
        gateway: '192.168.1.1',
        nameservers: const [],
      ),
      'TrueNAS keeps the gateway 192.168.1.1 it has now.',
    );
    expect(
      keptNetworkSentence(
        toBeRemoved: const ['nameserver2'],
        gateway: null,
        nameservers: const ['1.1.1.1'],
      ),
      'TrueNAS keeps the name servers it has now.',
    );
    expect(
      keptNetworkSentence(
        toBeRemoved: const [],
        gateway: '192.168.1.1',
        nameservers: const [],
      ),
      isNull,
    );
  });

  test('the trial line says where Cupola goes, and names DHCP when it may change '
      'the address', () {
    expect(
      trialInfoLine(
        newHost: '192.168.1.30',
        oldHost: '192.168.1.10',
        path: TrialPath.moved,
      ),
      'TrueNAS tries them for 60 seconds. Cupola reconnects at 192.168.1.30; '
      'if it reaches TrueNAS there, you choose to keep them. If not, TrueNAS '
      'goes back to the old settings by itself.',
    );
    expect(
      trialInfoLine(
        newHost: '192.168.1.10',
        oldHost: '192.168.1.10',
        path: TrialPath.dhcp,
      ),
      'TrueNAS tries them for 60 seconds. Cupola tries 192.168.1.10, where DHCP '
      'may put it again; if it reaches TrueNAS there, you choose to keep them. '
      'If not, TrueNAS goes back to the old settings by itself.',
    );
  });

  test('the trial line of an untouched change names the host it reaches and '
      'says the change does not touch it', () {
    expect(
      trialInfoLine(
        newHost: '192.168.1.10',
        oldHost: '192.168.1.10',
        path: TrialPath.untouched,
      ),
      'TrueNAS tries them for 60 seconds. Cupola reaches it at 192.168.1.10, '
      'which this change does not touch; if it still reaches TrueNAS, you '
      'choose to keep them. If not, TrueNAS goes back to the old settings by '
      'itself.',
    );
  });
}
