import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dot_separator.dart';

import 'package:cupola/features/unraid/domain/unraid_system_words.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';

void main() {
  group('a service line', () {
    test('says the state, the version and when it started', () {
      final service = UnraidService.fromJson({
        'name': 'SMB',
        'online': true,
        'version': '1.0',
        'uptime': {'timestamp': '2026-11-26T03:00:00.000Z'},
      });
      final line = unraidServiceLine(service);
      expect(
        line,
        startsWith('running${dotSeparator}1.0${dotSeparator}since '),
      );
    });

    test('drops what the server did not send rather than printing a dash', () {
      final service = UnraidService.fromJson({'name': 'X', 'online': false});
      expect(unraidServiceLine(service), 'stopped');
    });

    test('an unanswered state is not a service that is down', () {
      expect(unraidServiceStateWord(null), 'state not reported');
      expect(unraidServiceStateWord(false), 'stopped');
      expect(unraidServiceStateWord(true), 'running');
    });
  });

  group('the NTP servers', () {
    test('are joined, and empty slots are dropped', () {
      final vars = UnraidVars.fromJson({
        'useNtp': true,
        'ntpServer1': 'pool.ntp.org',
        'ntpServer2': '',
        'ntpServer3': 'time.cloudflare.com',
      });
      expect(unraidNtpWord(vars), 'pool.ntp.org, time.cloudflare.com');
    });

    test('Off when the server said it does not use NTP', () {
      expect(unraidNtpWord(const UnraidVars(useNtp: false)), 'Off');
    });

    test('null when it said neither yes nor no and named no server', () {
      expect(unraidNtpWord(const UnraidVars()), isNull);
    });
  });

  test('a switch carries its port only when it is on', () {
    expect(unraidSwitchWord(true, port: 22), 'On${dotSeparator}port 22');
    expect(unraidSwitchWord(true), 'On');
    expect(unraidSwitchWord(false, port: 22), 'Off');
    expect(unraidSwitchWord(null, port: 22), isNull);
  });

  test('a port nobody sent is no figure', () {
    expect(unraidPortWord(null), isNull);
    expect(unraidPortWord(80), '80');
  });

  test('the array starting with the server reads in words', () {
    expect(unraidStartArrayWord(true), 'On boot');
    expect(unraidStartArrayWord(false), 'Not on boot');
    expect(unraidStartArrayWord(null), isNull);
  });
}
