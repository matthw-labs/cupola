@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha1;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';

/// Drives the real [DelugeClient] against the Docker instance from
/// docker-compose.e2e.yml: the password sign-in and its cookie, the split
/// between the Web UI and its daemon, and every write the app makes.
/// Auto-skipped unless `--tags e2e --run-skipped`.
///
/// Nothing is downloaded: the torrents it adds are made here, stopped, and
/// name a tracker that cannot exist.
void main() {
  final address =
      Platform.environment['CUPOLA_DELUGE_URL'] ?? 'http://127.0.0.1:8112';
  final password = Platform.environment['CUPOLA_DELUGE_PASSWORD'] ?? 'deluge';

  late DelugeClient client;

  setUp(() => client = DelugeClient(url: address, password: password));

  tearDown(() => client.close());

  Future<DelugeTorrent?> held(String hash) async {
    for (final torrent in await client.torrents()) {
      if (torrent.hash == hash) return torrent;
    }
    return null;
  }

  test('a wrong password is refused once and not asked again', () async {
    final wrong = DelugeClient(url: address, password: 'not-this');
    addTearDown(wrong.close);
    for (var i = 0; i < 2; i++) {
      await expectLater(
        wrong.version(),
        throwsA(
          isA<DelugeException>().having(
            (e) => e.reason,
            'reason',
            ServiceFailureReason.unauthorized,
          ),
        ),
      );
    }
  });

  test('signs in, reads the version, the settings and the queue', () async {
    expect(await client.version(), startsWith('2.'));

    final session = await client.session();
    expect(session.version, startsWith('2.'));
    expect(session.downloadLocation, isNotEmpty);
    expect(session.maxConnections, isNotNull);
    expect(session.activePort, isNotNull);

    final snapshot = await client.snapshot();
    expect(snapshot.stats.freeSpace, greaterThan(0));
    expect((await client.sessionTotals()).downloaded, greaterThanOrEqualTo(0));
  });

  test('a Web UI without its daemon is connected again', () async {
    await client.version();
    // What a daemon restart leaves behind: the Web UI up, and connected to
    // nothing.
    final dio = Dio();
    addTearDown(dio.close);
    final signedIn = await dio.post<dynamic>(
      '$address/json',
      data: {
        'method': 'auth.login',
        'params': [password],
        'id': 1,
      },
    );
    final cookie = signedIn.headers['set-cookie']!.first.split(';').first;
    await dio.post<dynamic>(
      '$address/json',
      data: {'method': 'web.disconnect', 'params': <Object>[], 'id': 2},
      options: Options(headers: {'Cookie': cookie}),
    );

    final later = DelugeClient(url: address, password: password);
    addTearDown(later.close);
    expect((await later.snapshot()).stats.freeSpace, greaterThan(0));
  });

  test('every write lands and is read back', () async {
    final torrent = _torrent('cupola e2e $pid');

    final added = await client.addTorrentFile(torrent.bytes, paused: true);
    addTearDown(() async {
      if (await held(torrent.hash) != null) {
        await client.removeTorrents([torrent.hash], deleteLocalData: true);
      }
    });
    expect(added.hash, torrent.hash);
    expect(added.isDuplicate, isFalse);

    final again = await client.addTorrentFile(torrent.bytes, paused: true);
    expect(again.isDuplicate, isTrue);
    expect(again.hash, torrent.hash);

    final magnet = await client.addTorrent(
      'magnet:?xt=urn:btih:${torrent.hash}',
    );
    expect(magnet.isDuplicate, isTrue);

    expect((await held(torrent.hash))!.state, DelugeState.paused);

    // The files, and one of them set aside: the whole list is written back.
    final files = await client.torrentFiles(torrent.hash);
    expect(files.map((f) => f.path.split('/').last), ['a.mkv', 'b.srt']);
    await client.setFilePriority(torrent.hash, [
      files.last.index,
    ], DelugeFilePriority.skip);
    final after = await client.torrentFiles(torrent.hash);
    expect(after.first.priority, DelugeFilePriority.normal);
    expect(after.last.priority, DelugeFilePriority.skip);

    final trackers = await client.torrentTrackers(torrent.hash);
    expect(trackers.single.url, 'http://tracker.invalid/announce');

    await client.setSpeedLimits(
      [torrent.hash],
      downloadKbPerSec: 512,
      uploadKbPerSec: 64,
    );
    var now = (await held(torrent.hash))!;
    expect((now.downloadLimitKb, now.uploadLimitKb), (512, 64));
    await client.setSpeedLimits([torrent.hash], downloadKbPerSec: 0);
    now = (await held(torrent.hash))!;
    expect((now.downloadLimitKb, now.uploadLimitKb), (-1, 64));

    await client.enableLabels();
    await client.setLabel(torrent.hash, 'Cupola-E2E');
    expect((await held(torrent.hash))!.label, 'cupola-e2e');
    expect((await client.snapshot()).labels, contains('cupola-e2e'));
    await client.setLabel(torrent.hash, '');
    expect((await held(torrent.hash))!.label, isEmpty);

    await client.queueMove([torrent.hash], DelugeQueueMove.top);
    await client.start([torrent.hash]);
    await client.reannounce([torrent.hash]);
    await client.verify([torrent.hash]);
    // One hash the daemon never held does not stop the others.
    await client.stop(['0' * 40, torrent.hash]);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect((await held(torrent.hash))!.state, DelugeState.paused);

    await client.removeTorrents([torrent.hash], deleteLocalData: true);
    expect(await held(torrent.hash), isNull);
    // Removing what is already gone is what was asked for.
    await client.removeTorrents([torrent.hash]);
  });

  test('a setting written is the setting read, and put back', () async {
    final before = await client.session();
    addTearDown(
      () => client.setSessionPreferences(
        downloadLimitKb: before.downloadLimitKb,
        maxActiveDownloading: before.maxActiveDownloading,
        stopSeedRatio: before.stopSeedRatio,
      ),
    );
    await client.setSessionPreferences(
      downloadLimitKb: 2048,
      maxActiveDownloading: 7,
      stopSeedRatio: 1.5,
    );
    final after = await client.session();
    expect(after.downloadLimitKb, 2048);
    expect(after.maxActiveDownloading, 7);
    expect(after.stopSeedRatio, 1.5);
  });

  test("a refusal is Deluge's own sentence and nothing more", () async {
    await expectLater(
      client.addTorrent('magnet:?x=1'),
      throwsA(
        isA<DelugeException>()
            .having((e) => e.rejectedByDaemon, 'rejectedByDaemon', isTrue)
            .having((e) => e.message, 'message', contains('invalid magnet'))
            .having((e) => e.message, 'message', isNot(contains('Traceback'))),
      ),
    );
  });
}

/// A two-file torrent made on the spot, and its info hash.
({Uint8List bytes, String hash}) _torrent(String name) {
  String text(String value) => '${utf8.encode(value).length}:$value';
  final pieces = '12:${'x' * 12}';
  final piece = sha1.convert(utf8.encode(pieces)).bytes;
  final info = BytesBuilder()
    ..add(
      utf8.encode(
        'd5:filesl'
        'd6:lengthi16000e4:pathl5:a.mkvee'
        'd6:lengthi300e4:pathl5:b.srteee'
        '4:name${text(name)}'
        '12:piece lengthi16384e'
        '6:pieces20:',
      ),
    )
    ..add(piece)
    ..add(utf8.encode('e'));
  final infoBytes = info.toBytes();
  final whole = BytesBuilder()
    ..add(
      utf8.encode(
        'd8:announce${text('http://tracker.invalid/announce')}4:info',
      ),
    )
    ..add(infoBytes)
    ..add(utf8.encode('e'));
  return (bytes: whole.toBytes(), hash: sha1.convert(infoBytes).toString());
}
