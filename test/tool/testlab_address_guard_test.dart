import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The testlab runs on the Mac that builds the app or on a machine of its own,
/// so nothing may assume the first. These are the three places where the
/// assumption would come back unnoticed: it would keep working on the Mac.
void main() {
  final compose = File('docker-compose.testlab.yml').readAsStringSync();
  final published = RegExp(
    r'^\s+- "(\S*?):?(\d+):\d+(?:/udp)?"',
    multiLine: true,
  ).allMatches(compose).toList();

  test('every published port listens where the lab is told to', () {
    expect(published, hasLength(greaterThan(50)));
    final elsewhere = [
      for (final port in published)
        // The seeder's peer port is BitTorrent's own, open on every interface.
        if (port[2] != '6881' &&
            port[1] != r'${CUPOLA_TESTLAB_BIND:-127.0.0.1}')
          port[0]!.trim(),
    ];
    expect(elsewhere, isEmpty);
  });

  test('no run spells the address of the lab: it takes labHost', () {
    final ports = {for (final port in published) port[2]!}
      ..addAll({'8444', '8466', '8799'})
      ..remove('6881');
    final spelled = RegExp(r'127\.0\.0\.1:(\d+)');
    final offenders = <String>[];
    final files = [
      ...Directory('test/e2e').listSync(),
      ...Directory('integration_test').listSync(recursive: true),
    ].whereType<File>().where((file) => file.path.endsWith('.dart'));
    for (final file in files) {
      final name = file.uri.pathSegments.last;
      if (file.path.startsWith('test/e2e') && !name.startsWith('testlab_')) {
        continue;
      }
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (spelled
            .allMatches(lines[i])
            .any((match) => ports.contains(match[1]))) {
          offenders.add('${file.path}:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('the lease of a shared lab keeps its rules', () async {
    final result = await Process.run('python3', [
      '-B',
      '-m',
      'unittest',
      'discover',
      '-s',
      'test/e2e/testlab',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
  });
}
