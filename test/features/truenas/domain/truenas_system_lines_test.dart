import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/truenas/domain/models/credentials.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/truenas_system_lines.dart';
import 'package:cupola/features/truenas/domain/truenas_update.dart';

TrueNasServiceItem _service(String name, {required bool running}) =>
    TrueNasServiceItem(
      id: null,
      name: name,
      running: running,
      enabled: running,
      state: running ? 'RUNNING' : 'STOPPED',
    );

/// [count] services, the first [on] of them running.
List<TrueNasServiceItem> _services(List<String> names, {required int on}) => [
  for (var i = 0; i < names.length; i++) _service(names[i], running: i < on),
];

const _all12 = [
  'cifs',
  'nfs',
  'ssh',
  'iscsitarget',
  'snmp',
  'ups',
  'ftp',
  'rsync',
  's3',
  'webdav',
  'nvmet',
  'smartd',
];

TrueNasUser _user(String name, {bool builtin = false}) =>
    TrueNasUser.fromJson({'id': 1, 'username': name, 'builtin': builtin});

TrueNasGroup _group(String name, {bool builtin = false}) =>
    TrueNasGroup.fromJson({'id': 1, 'group': name, 'builtin': builtin});

TrueNasInterface _interface(String name) =>
    TrueNasInterface.fromJson({'name': name, 'type': 'PHYSICAL'});

Map<String, dynamic> _cert(String? until, {bool expired = false}) => {
  'expired': expired,
  'until': ?until,
};

void main() {
  final now = DateTime(2026, 12, 7, 12);
  String at(Duration ahead) => now.add(ahead).toIso8601String();

  group('update', () {
    test('up to date is green', () {
      expect(updateLine(const TrueNasUpToDate()), (
        text: 'Up to date',
        tone: StatusTone.success,
      ));
    });

    test('an available update names its version, in blue', () {
      expect(updateLine(const TrueNasUpdateAvailable(version: '25.10.1')), (
        text: '25.10.1 available',
        tone: StatusTone.info,
      ));
    });

    test('an available update with no version still says so', () {
      expect(updateLine(const TrueNasUpdateAvailable()), (
        text: 'An update is available',
        tone: StatusTone.info,
      ));
    });

    test('a download names its version and percent, in blue', () {
      expect(
        updateLine(
          const TrueNasUpdateDownloading(version: '25.10.1', percent: 40),
        ),
        (text: 'Downloading 25.10.1\u00A0· 40%', tone: StatusTone.info),
      );
    });

    test('a download without a percent or version still reads', () {
      expect(updateLine(const TrueNasUpdateDownloading()), (
        text: 'Downloading an update',
        tone: StatusTone.info,
      ));
      expect(updateLine(const TrueNasUpdateDownloading(version: '25.10.1')), (
        text: 'Downloading 25.10.1',
        tone: StatusTone.info,
      ));
    });

    test('a restart to finish is blue: it waits on the person', () {
      expect(updateLine(const TrueNasUpdateRestartNeeded()), (
        text: 'Restart to finish the update',
        tone: StatusTone.info,
      ));
    });

    test('a failed check is amber, and names no reason on the row', () {
      expect(updateLine(const TrueNasUpdateCheckFailed(reason: 'Nope')), (
        text: 'Could not check for updates',
        tone: StatusTone.warning,
      ));
    });

    test('no state, or one this app does not name, is no value', () {
      expect(updateLine(null), isNull);
      expect(
        updateLine(const TrueNasUpdateOther('Maintenance window')),
        isNull,
      );
    });
  });

  group('services', () {
    test('three running name them in the list order, with the off count', () {
      final line = servicesLine(_services(_all12, on: 3));
      expect(line, (text: 'SMB, NFS and SSH on\u00A0· 9 off', tone: null));
    });

    test('more than three running name three and count the rest', () {
      final line = servicesLine(_services(_all12, on: 5));
      expect(line?.text, 'SMB, NFS, SSH and 2 more on\u00A0· 7 off');
    });

    test('one running reads as one name', () {
      final line = servicesLine(_services(_all12, on: 1));
      expect(line?.text, 'SMB on\u00A0· 11 off');
    });

    test('two running join with and', () {
      final line = servicesLine(_services(_all12, on: 2));
      expect(line?.text, 'SMB and NFS on\u00A0· 10 off');
    });

    test('none running reads as all off, with the total', () {
      final line = servicesLine(_services(_all12, on: 0));
      expect(line, (text: 'All 12 off', tone: null));
    });

    test('every service running leaves out the off count', () {
      final line = servicesLine(_services(['cifs', 'nfs'], on: 2));
      expect(line?.text, 'SMB and NFS on');
    });

    test('an unknown service shows its name in sentence case', () {
      final line = servicesLine([_service('openvpn_client', running: true)]);
      expect(line?.text, 'Openvpn client on');
    });

    test('no services read is no value', () {
      expect(servicesLine(null), isNull);
      expect(servicesLine(const []), isNull);
    });
  });

  group('general', () {
    test('time zone and the web UI port', () {
      expect(generalLine({'timezone': 'Europe/Rome', 'ui_httpsport': 443}), (
        text: 'Europe/Rome\u00A0· web UI on port 443',
        tone: null,
      ));
    });

    test('no port reads the time zone alone', () {
      expect(generalLine({'timezone': 'Europe/Rome'}), (
        text: 'Europe/Rome',
        tone: null,
      ));
    });

    test('no time zone reads the port alone', () {
      expect(generalLine({'ui_httpsport': '443'})?.text, 'web UI on port 443');
    });

    test('an answer with neither is no value', () {
      expect(generalLine(null), isNull);
      expect(generalLine(const {}), isNull);
    });
  });

  group('network', () {
    test('hostname with its domain, interfaces and name servers', () {
      final line = networkLine(
        config: TrueNasNetworkConfig.fromJson({
          'hostname': 'nas',
          'domain': 'local',
          'nameserver1': '192.168.1.1',
          'nameserver2': '1.1.1.1',
        }),
        interfaces: [
          _interface('enp1s0'),
          _interface('enp2s0'),
          _interface('br0'),
        ],
      );
      expect(line?.text, 'nas.local\u00A0· 3 interfaces\u00A0· 2 name servers');
    });

    test('one interface and one name server are singular', () {
      final line = networkLine(
        config: TrueNasNetworkConfig.fromJson({
          'hostname': 'nas',
          'nameserver1': '192.168.1.1',
        }),
        interfaces: [_interface('enp1s0')],
      );
      expect(line?.text, 'nas\u00A0· 1 interface\u00A0· 1 name server');
    });

    test('a part that is missing is left out', () {
      final line = networkLine(
        config: TrueNasNetworkConfig.fromJson({'hostname': 'nas'}),
      );
      expect(line?.text, 'nas');
    });

    test('an unread network is no value', () {
      expect(networkLine(), isNull);
      expect(networkLine(config: TrueNasNetworkConfig.fromJson({})), isNull);
    });
  });

  group('users and groups', () {
    test('counts only the ones an operator made', () {
      final line = usersAndGroupsLine(
        users: [
          _user('root', builtin: true),
          _user('matt'),
          _user('anna'),
          _user('guest'),
        ],
        groups: [
          _group('wheel', builtin: true),
          _group('media'),
          _group('family'),
        ],
      );
      expect(line?.text, '3 users\u00A0· 2 groups of yours');
    });

    test('one of each is singular', () {
      final line = usersAndGroupsLine(
        users: [_user('matt')],
        groups: [_group('media')],
      );
      expect(line?.text, '1 user\u00A0· 1 group of yours');
    });

    test(
      'only TrueNAS own when both answered and none are the operator\'s',
      () {
        final line = usersAndGroupsLine(
          users: [_user('root', builtin: true)],
          groups: [_group('wheel', builtin: true)],
        );
        expect(line, (text: "Only TrueNAS's own", tone: null));
      },
    );

    test('a read that did not answer is left out, never claimed as none', () {
      expect(usersAndGroupsLine(users: [_user('matt')]), (
        text: '1 user',
        tone: null,
      ));
      expect(usersAndGroupsLine(groups: [_group('media'), _group('a')]), (
        text: '2 groups of yours',
        tone: null,
      ));
      expect(usersAndGroupsLine(users: const []), isNull);
      expect(usersAndGroupsLine(), isNull);
    });
  });

  group('certificates', () {
    test('two valid certificates read as all valid, with no dot', () {
      final line = certificatesLine([
        _cert(at(const Duration(days: 300))),
        _cert(at(const Duration(days: 200))),
      ], now: now);
      expect(line, (text: '2 certificates, all valid', tone: null));
    });

    test('one valid certificate is singular', () {
      final line = certificatesLine([
        _cert(at(const Duration(days: 300))),
      ], now: now);
      expect(line?.text, '1 certificate, valid');
    });

    test('one expiring in 21 days is amber, and counted of the total', () {
      final line = certificatesLine([
        _cert(at(const Duration(days: 21))),
        _cert(at(const Duration(days: 200))),
      ], now: now);
      expect(line, (
        text: '1 of 2 expires in 21 days',
        tone: StatusTone.warning,
      ));
    });

    test('the soonest of the expiring ones sets the days', () {
      final line = certificatesLine([
        _cert(at(const Duration(days: 25))),
        _cert(at(const Duration(days: 4))),
      ], now: now);
      expect(line, (text: '2 of 2 expire in 4 days', tone: StatusTone.warning));
    });

    test('a day left is singular', () {
      final line = certificatesLine([
        _cert(at(const Duration(days: 1))),
      ], now: now);
      expect(line?.text, '1 of 1 expires in 1 day');
    });

    test('an expired certificate is amber and wins over expiring ones', () {
      final line = certificatesLine([
        _cert(at(const Duration(days: 21))),
        _cert(at(const Duration(days: -2)), expired: true),
        _cert(at(const Duration(days: 200))),
      ], now: now);
      expect(line, (text: '1 of 3 has expired', tone: StatusTone.warning));
    });

    test('a date more than 30 days out is not expiring', () {
      final line = certificatesLine([
        _cert(at(const Duration(days: 31))),
      ], now: now);
      expect(line?.text, '1 certificate, valid');
    });

    test('a date that does not parse is skipped, never guessed', () {
      final line = certificatesLine([
        _cert('next Tuesday'),
        _cert(at(const Duration(days: 21))),
      ], now: now);
      expect(line?.text, '1 of 2 expires in 21 days');
      final onlyUnparsed = certificatesLine([_cert(null)], now: now);
      expect(onlyUnparsed?.text, '1 certificate, valid');
    });

    test('no certificates read is no value', () {
      expect(certificatesLine(null, now: now), isNull);
      expect(certificatesLine(const [], now: now), isNull);
    });
  });

  group('email', () {
    test('sends through the outgoing server', () {
      expect(emailLine({'outgoingserver': 'smtp.example.com'}), (
        text: 'Sends through smtp.example.com',
        tone: null,
      ));
    });

    test('no outgoing server is not set up, with no dot', () {
      expect(emailLine(const {}), (text: 'Not set up', tone: null));
      expect(emailLine({'outgoingserver': ''}), (
        text: 'Not set up',
        tone: null,
      ));
    });

    test('an unread mail config is no value', () {
      expect(emailLine(null), isNull);
    });
  });

  group('alert services', () {
    Map<String, dynamic> alert(String name, {required bool enabled}) => {
      'name': name,
      'enabled': enabled,
    };

    test('one of two on names it and counts the rest', () {
      final line = alertServicesLine([
        alert('Mail', enabled: true),
        alert('Slack', enabled: false),
      ]);
      expect(line?.text, 'Mail on\u00A0· 1 more off');
    });

    test('two on join with and', () {
      final line = alertServicesLine([
        alert('Mail', enabled: true),
        alert('Slack', enabled: true),
      ]);
      expect(line?.text, 'Mail and Slack on');
    });

    test('none on reads as all off, with the total', () {
      final line = alertServicesLine([
        alert('Mail', enabled: false),
        alert('Slack', enabled: false),
      ]);
      expect(line?.text, 'All 2 off');
    });

    test('no alert service set up reads as none set up', () {
      expect(alertServicesLine(const []), (text: 'None set up', tone: null));
      expect(alertServicesLine(null), isNull);
    });
  });

  group('time servers', () {
    test('counts the servers, singular for one', () {
      expect(
        timeServersLine([
          {'address': 'a'},
          {'address': 'b'},
          {'address': 'c'},
        ])?.text,
        '3 servers',
      );
      expect(
        timeServersLine([
          {'address': 'a'},
        ])?.text,
        '1 server',
      );
    });

    test('none set up, and no read is no value', () {
      expect(timeServersLine(const []), (text: 'None set up', tone: null));
      expect(timeServersLine(null), isNull);
    });
  });

  group('trueNasWebUiUri', () {
    test('keeps the origin of a wss address and reads it as https', () {
      expect(
        trueNasWebUiUri('wss://nas.local/api/current', '/ui/system/shell'),
        Uri.parse('https://nas.local/ui/system/shell'),
      );
    });

    test('a ws address reads as http, and keeps a non-default port', () {
      expect(
        trueNasWebUiUri('ws://192.168.1.10:8080/websocket', '/ui/system/audit'),
        Uri.parse('http://192.168.1.10:8080/ui/system/audit'),
      );
    });

    test('an https address with a port keeps the port and drops the path', () {
      expect(
        trueNasWebUiUri(
          'https://nas.local:8443/some/deep/path?token=x',
          '/ui/credentials/directory-services',
        ),
        Uri.parse('https://nas.local:8443/ui/credentials/directory-services'),
      );
    });

    test('an address the browser cannot open is no address', () {
      expect(trueNasWebUiUri('', '/ui/system/boot'), isNull);
      expect(trueNasWebUiUri('ftp://nas.local', '/ui/system/boot'), isNull);
      expect(trueNasWebUiUri('nas.local', '/ui/system/boot'), isNull);
    });
  });

  group('certificate dates', () {
    test('ISO 8601 with a zone reads as that instant', () {
      expect(
        parseTrueNasCertDate('2026-12-28T14:00:00Z'),
        DateTime.utc(2026, 12, 28, 14),
      );
    });

    test('ISO 8601 without a zone reads as local time', () {
      expect(
        parseTrueNasCertDate('2026-12-28T14:00:00'),
        DateTime(2026, 12, 28, 14),
      );
    });

    test('ctime with a two-digit day reads as local time', () {
      expect(
        parseTrueNasCertDate('Sat Nov 14 10:31:29 2026'),
        DateTime(2026, 11, 14, 10, 31, 29),
      );
    });

    test('ctime with a space-padded day reads as local time', () {
      expect(
        parseTrueNasCertDate('Sat Nov  4 10:31:29 2026'),
        DateTime(2026, 11, 4, 10, 31, 29),
      );
    });

    test('an impossible day is no date', () {
      expect(parseTrueNasCertDate('Mon Nov 31 10:31:29 2026'), isNull);
    });

    test('garbage, empty and null are no date', () {
      expect(parseTrueNasCertDate('next Tuesday'), isNull);
      expect(parseTrueNasCertDate('   '), isNull);
      expect(parseTrueNasCertDate(''), isNull);
      expect(parseTrueNasCertDate(null), isNull);
    });

    test('a ctime date 21 days ahead expires in 21 days', () {
      final until = now.add(const Duration(days: 21));
      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      String two(int n) => n.toString().padLeft(2, '0');
      final ctime =
          '${weekdays[until.weekday - 1]} ${months[until.month - 1]} '
          '${until.day.toString().padLeft(2)} '
          '${two(until.hour)}:${two(until.minute)}:${two(until.second)} '
          '${until.year}';
      final line = certificatesLine([
        _cert(ctime),
        _cert(at(const Duration(days: 200))),
      ], now: now);
      expect(line, (
        text: '1 of 2 expires in 21 days',
        tone: StatusTone.warning,
      ));
    });
  });

  group('alert service names', () {
    test('the name, then the type, then the attributes type', () {
      expect(
        alertServicesLine([
          {'name': 'Mail', 'type': 'Slack', 'enabled': true},
        ])?.text,
        'Mail on',
      );
      expect(
        alertServicesLine([
          {'type': 'Slack', 'enabled': true},
        ])?.text,
        'Slack on',
      );
      expect(
        alertServicesLine([
          {
            'attributes': {'type': 'PagerDuty'},
            'enabled': true,
          },
        ])?.text,
        'PagerDuty on',
      );
    });

    test('a service with no name reads as Unnamed, never a dash', () {
      expect(
        alertServicesLine([
          {'enabled': true},
        ])?.text,
        'Unnamed on',
      );
    });
  });
}
