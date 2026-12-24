import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'testlab_host.dart';

/// Runs one of the lab's own commands, `testlab.py <arguments>`, and answers
/// what it printed.
///
/// The command finds the lab by itself, on this machine or on the one it is
/// connected to, which a script of the lab started by hand does not.
Future<String> labCommand(List<String> arguments) async {
  final result = await Process.run('python3', [
    'test/e2e/testlab/testlab.py',
    ...arguments,
  ], workingDirectory: Directory.current.path);
  if (result.exitCode != 0) {
    fail(
      'testlab.py ${arguments.join(' ')} answered ${result.exitCode}: '
      '${result.stdout}${result.stderr}',
    );
  }
  return result.stdout as String;
}

/// Whether [folder] is on the lab's disk, as the arr at [api] sees it.
///
/// The arr is asked because the disk is the lab's machine's, which need not
/// be this one: a folder looked for here would be missing whatever happened.
Future<bool> labHasFolder(String api, String folder) async {
  final cut = folder.lastIndexOf('/');
  final parent = Uri.encodeQueryComponent('${folder.substring(0, cut)}/');
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('$api/filesystem?path=$parent&includeFiles=false'),
    );
    request.headers.set('X-Api-Key', 'test-key');
    final response = await request.close();
    final body = await utf8.decodeStream(response);
    expect(response.statusCode, 200, reason: 'reading $parent: $body');
    final listed = (jsonDecode(body) as Map)['directories'] as List;
    return listed.cast<Map>().any(
      (entry) => entry['name'] == folder.substring(cut + 1),
    );
  } finally {
    client.close(force: true);
  }
}

/// The scenarios [names], applied before a file's tests and taken apart after.
void withLabScenarios(List<String> names) {
  setUpAll(() async {
    for (final name in names) {
      await labCommand(['scenario', 'apply', name]);
    }
  });
  tearDownAll(() async {
    for (final name in names.reversed) {
      await labCommand(['scenario', 'teardown', name]);
    }
  });
}

/// Makes [ports] of this machine's loopback lead to the lab's.
///
/// For the origins the lab names `*.localhost`: the name is what picks the
/// certificate, and it only ever resolves to the machine that asks. The bytes
/// pass untouched, so the TLS is still the lab's own. A lab on this machine
/// is already there.
Future<void> leadLoopbackToLab(List<int> ports) async {
  if (labHost == '127.0.0.1') return;
  for (final port in ports) {
    final here = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    addTearDown(here.close);
    here.listen((near) async {
      final Socket far;
      try {
        far = await Socket.connect(labHost, port);
      } on SocketException {
        near.destroy();
        return;
      }
      // Either side may go first, and its error is the other's end.
      near.cast<List<int>>().pipe(far).ignore();
      far.cast<List<int>>().pipe(near).ignore();
    });
  }
}
