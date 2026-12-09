import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';

TrueNasInterface _iface(
  String name, {
  List<String> addresses = const [],
  bool? dhcp,
}) => TrueNasInterface(
  name: name,
  type: 'PHYSICAL',
  addresses: addresses,
  ipv4Dhcp: dhcp,
);

void main() {
  final interfaces = [
    _iface(
      'enp3s0',
      addresses: ['192.168.1.10/24', 'fe80::10/64'],
      dhcp: false,
    ),
    _iface('br0', addresses: ['192.168.1.20/24'], dhcp: true),
  ];

  group('reachedHost', () {
    test('reads the host of the address Cupola reaches, IPv6 unbracketed', () {
      expect(reachedHost('https://192.168.1.10:443'), '192.168.1.10');
      expect(reachedHost('https://[fe80::10]:443'), 'fe80::10');
      expect(reachedHost('https://nas.local'), 'nas.local');
    });

    test('has no host for an address with none', () {
      expect(reachedHost(''), isNull);
    });
  });

  group('interfaceCarrying', () {
    test(
      'finds the interface that carries an IP address, without the prefix',
      () {
        expect(interfaceCarrying('192.168.1.10', interfaces)?.name, 'enp3s0');
        expect(interfaceCarrying('192.168.1.20', interfaces)?.name, 'br0');
        expect(interfaceCarrying('FE80::10', interfaces)?.name, 'enp3s0');
      },
    );

    test('finds nothing for a name, or an address no interface carries', () {
      expect(interfaceCarrying('nas.local', interfaces), isNull);
      expect(interfaceCarrying('192.168.1.99', interfaces), isNull);
      expect(interfaceCarrying('192.168.1.1', interfaces), isNull);
    });
  });

  group('reachLine', () {
    test('names the address and the interface, once', () {
      expect(
        reachLine('192.168.1.10', interfaces),
        'Cupola reaches TrueNAS at 192.168.1.10, through enp3s0.',
      );
    });

    test('is absent when the host is a name or no interface carries it', () {
      expect(reachLine('nas.local', interfaces), isNull);
      expect(reachLine('10.0.0.5', interfaces), isNull);
    });
  });

  group('reachedByMachineName', () {
    test('matches the hostname, hostname.domain and hostname.local', () {
      for (final host in ['nas', 'NAS', 'nas.lab', 'Nas.Local']) {
        expect(
          reachedByMachineName(host: host, hostname: 'nas', domain: 'lab'),
          isTrue,
          reason: host,
        );
      }
    });

    test('is false for an address, another name, or no hostname', () {
      expect(
        reachedByMachineName(host: '192.168.1.10', hostname: '192.168.1.10'),
        isFalse,
      );
      expect(
        reachedByMachineName(host: 'other.local', hostname: 'nas'),
        isFalse,
      );
      expect(reachedByMachineName(host: 'nas', hostname: null), isFalse);
    });
  });

  group('thisMachineWarning', () {
    test(
      'is the first sentence alone when Cupola reaches TrueNAS by an address',
      () {
        expect(
          thisMachineWarning(
            host: '192.168.1.10',
            hostname: 'nas',
            domain: 'local',
          ),
          trueNasAppliesAtOnce,
        );
      },
    );

    test('adds the name sentence when the host is the current name', () {
      expect(
        thisMachineWarning(host: 'nas.local', hostname: 'nas', domain: 'local'),
        '$trueNasAppliesAtOnce $trueNasNameWarning',
      );
    });

    test('is the first sentence alone when no host is known', () {
      expect(
        thisMachineWarning(host: null, hostname: 'nas'),
        trueNasAppliesAtOnce,
      );
    });
  });

  group('interfaceDetail', () {
    test('a fixed address and its addresses', () {
      expect(
        interfaceDetail(
          _iface('enp3s0', addresses: ['192.168.1.10/24'], dhcp: false),
        ),
        ['192.168.1.10/24', 'fixed address'],
      );
    });

    test('no address: DHCP alone, or No address', () {
      expect(interfaceDetail(_iface('br0', dhcp: true)), ['DHCP']);
      expect(interfaceDetail(_iface('br1', dhcp: false)), ['No address']);
      expect(interfaceDetail(_iface('br2')), ['No address']);
    });

    test('no mode word when the server did not say', () {
      expect(interfaceDetail(_iface('x', addresses: ['10.0.0.2/8'])), [
        '10.0.0.2/8',
      ]);
    });
  });

  group('the model', () {
    test(
      'reads the DHCP flag and the IPv6 gateway, and drops empty servers',
      () {
        final config = TrueNasNetworkConfig.fromJson({
          'hostname': 'nas',
          'ipv4gateway': '192.168.1.1',
          'ipv6gateway': '',
          'nameserver1': '192.168.1.1',
          'nameserver2': '',
          'nameserver3': '1.1.1.1',
        });
        expect(config.ipv6Gateway, isNull);
        expect(config.nameservers, ['192.168.1.1', '1.1.1.1']);
        expect(nameServersText(config.nameservers), '192.168.1.1\n1.1.1.1');
        expect(config.raw['hostname'], 'nas');

        expect(
          TrueNasInterface.fromJson({
            'name': 'br0',
            'ipv4_dhcp': true,
            'state': {'aliases': <Object>[]},
          }).ipv4Dhcp,
          isTrue,
        );
        expect(TrueNasInterface.fromJson({'name': 'br0'}).ipv4Dhcp, isNull);
      },
    );
  });
}
