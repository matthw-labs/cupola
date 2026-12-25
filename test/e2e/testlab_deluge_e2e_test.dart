@Tags(['e2e'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/settings/data/service_verification.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/testlab_host.dart';

/// A Deluge somebody uses: the `homelab` house of the testlab
/// (`test/e2e/testlab/homelab_deluge.py`), which this runs in by
/// `testlab.py --house homelab e2e deluge`.
///
/// `deluge_e2e_test.dart` makes every write against an empty one. This reads
/// what only a Deluge with a life has: a torrent that seeds, one on its way
/// down, one stopped and one that fails.
void main() {
  final address = 'http://$labHost:8112';
  const seeding = 'debian-13.2-netinst.iso';
  const comingDown = 'Blender.Open.Movies.Collection.2160p';
  const stopped = 'archlinux-2026.12.01.iso';
  const refused = 'family-videos-backup.tar';

  late DelugeClient client;

  setUp(() {
    client = DelugeClient(url: address, password: _password());
    addTearDown(client.close);
  });

  Future<DelugeTorrent> named(String name) async =>
      (await client.torrents()).singleWhere((torrent) => torrent.name == name);

  test('passes the connection test', () async {
    final diagnosis = await diagnoseCredentials(
      ServiceKey.deluge,
      url: address,
      password: _password(),
    );
    expect(
      diagnosis.isConnected,
      isTrue,
      reason: diagnosis.messageFor(ServiceKey.deluge),
    );
  });

  test('its four torrents, each in its own state', () async {
    final states = {
      for (final torrent in await client.torrents())
        torrent.name: torrent.state,
    };
    expect(states, {
      seeding: DelugeState.seeding,
      comingDown: DelugeState.downloading,
      stopped: DelugeState.paused,
      refused: DelugeState.error,
    });
    expect((await named(seeding)).isFinished, isTrue);
    expect((await named(seeding)).label, 'linux');
    expect((await named(refused)).errorMessage, contains('ermission'));
  });

  test('one comes down, with its peer, its speed and its end', () async {
    final moving = await _until(
      () => named(comingDown),
      (torrent) => torrent.rateDownload > 0,
    );
    expect(moving.progress, inExclusiveRange(0, 100));
    expect(moving.peersConnected + moving.seedsConnected, greaterThan(0));
    expect(moving.eta, greaterThan(0));
    final snapshot = await client.snapshot();
    expect(snapshot.stats.downloadSpeed, greaterThan(0));
    expect(snapshot.stats.freeSpace, greaterThan(0));
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('it is stopped, and goes on from where it was', () async {
    final torrent = await named(comingDown);
    addTearDown(() => client.start([torrent.hash]));
    await client.stop([torrent.hash]);
    final held = await _until(
      () => named(comingDown),
      (now) => now.state == DelugeState.paused,
    );
    await client.start([torrent.hash]);
    final again = await _until(
      () => named(comingDown),
      (now) => now.state == DelugeState.downloading,
    );
    expect(again.totalDone, greaterThanOrEqualTo(held.totalDone));
  });
}

Future<DelugeTorrent> _until(
  Future<DelugeTorrent> Function() read,
  bool Function(DelugeTorrent now) holds,
) async {
  final waited = Stopwatch()..start();
  while (true) {
    final now = await read();
    if (holds(now)) return now;
    if (waited.elapsed > const Duration(seconds: 60)) {
      fail('still ${now.state.name} after ${waited.elapsed.inSeconds}s');
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}

String _password() {
  final path = Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE'] ?? '';
  final file = File(path);
  if (path.isEmpty || !file.existsSync()) {
    fail('run it with test/e2e/testlab/testlab.py --house homelab e2e');
  }
  const name = 'CUPOLA_TESTLAB_DELUGE_PASSWORD=';
  return file
      .readAsLinesSync()
      .singleWhere((line) => line.startsWith(name))
      .substring(name.length);
}
