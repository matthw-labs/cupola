import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/redirect_guard.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';

import '../../../test_helpers/fake_deluge_web.dart';
import '../../../test_helpers/scripted_http_adapter.dart';

const _pack = '33efc160e7375e5bf9c7d8c8474cce97dee8f7ea';
const _solo = 'f7b0bd44bef67b82b5bb20e0ba4748f40fa0d0ca';

DelugeClient _clientOver(FakeDelugeWeb web, {String? password = 'hunter2'}) =>
    DelugeClient(
      url: 'https://nas.local:8112',
      password: password,
      dio: web.dio(),
    );

Matcher _throwsDeluge(ServiceFailureReason reason, [Object? message]) =>
    throwsA(
      isA<DelugeException>()
          .having((e) => e.reason, 'reason', reason)
          .having((e) => e.message, 'message', message ?? anything),
    );

void main() {
  group('the endpoint on the wire', () {
    const cases = {
      'https://nas.local': 'https://nas.local/json',
      'http://nas.local:8112': 'http://nas.local:8112/json',
      'http://nas.local:8112/': 'http://nas.local:8112/json',
      // The Web UI's `base` setting, or a proxy's path in front of it.
      'https://nas.local/deluge': 'https://nas.local/deluge/json',
      'https://nas.local/deluge/': 'https://nas.local/deluge/json',
      // The endpoint itself, copied out of another client's settings.
      'https://nas.local/deluge/json': 'https://nas.local/deluge/json',
      'nas.local/deluge': 'https://nas.local/deluge/json',
    };
    for (final MapEntry(key: url, value: endpoint) in cases.entries) {
      test('$url posts to exactly $endpoint', () async {
        final web = FakeDelugeWeb();
        final client = DelugeClient(url: url, password: 'hunter2');
        addTearDown(client.close);
        client.dio.httpClientAdapter = web;

        await client.version();

        expect({for (final call in web.calls) '${call.uri}'}, {endpoint});
      });
    }
  });

  group('the transport', () {
    test('installs the redirect guard and refuses to auto-follow', () {
      final client = DelugeClient(url: 'https://nas.local:8112');
      addTearDown(client.close);

      // The session cookie is set by hand, so nothing but this guard keeps it
      // from following a redirect to another host.
      expect(
        client.dio.interceptors.whereType<SameOriginRedirectInterceptor>(),
        isNotEmpty,
      );
      expect(client.dio.options.followRedirects, isFalse);
    });

    test('installs a pinned adapter only when a fingerprint is given', () {
      final unpinned = DelugeClient(url: 'https://nas.local:8112');
      final pinned = DelugeClient(
        url: 'https://nas.local:8112',
        certFingerprint: 'ab12cd34',
      );
      addTearDown(unpinned.close);
      addTearDown(pinned.close);

      expect(
        pinned.dio.httpClientAdapter,
        isNot(unpinned.dio.httpClientAdapter),
      );
    });

    test('a web page at the address is not Deluge', () async {
      final adapter = ScriptedHttpAdapter([
        const ScriptedReply(
          body: '<html><title>nginx</title></html>',
          headers: {
            'content-type': ['text/html'],
          },
        ),
      ]);
      final client = DelugeClient(url: 'https://nas.local');
      addTearDown(client.close);
      client.dio.httpClientAdapter = adapter;

      await expectLater(
        client.version(),
        _throwsDeluge(
          ServiceFailureReason.notFound,
          contains('did not answer at this address'),
        ),
      );
    });

    test('JSON with no result in it is another service', () async {
      final adapter = ScriptedHttpAdapter([
        const ScriptedReply(body: {'status': 'OK'}),
      ]);
      final client = DelugeClient(url: 'https://nas.local');
      addTearDown(client.close);
      client.dio.httpClientAdapter = adapter;

      await expectLater(
        client.version(),
        _throwsDeluge(ServiceFailureReason.notFound),
      );
    });

    test('a 405 is a server that is not at this path', () async {
      final adapter = ScriptedHttpAdapter([
        const ScriptedReply(statusCode: 405, body: ''),
      ]);
      final client = DelugeClient(url: 'https://nas.local');
      addTearDown(client.close);
      client.dio.httpClientAdapter = adapter;

      await expectLater(
        client.version(),
        _throwsDeluge(ServiceFailureReason.notFound),
      );
    });
  });

  group('signing in', () {
    test(
      'sends the password in the body and the session in a header',
      () async {
        final web = FakeDelugeWeb();
        final client = _clientOver(web);

        expect(await client.version(), '2.2.0');

        expect(web.methods.first, 'auth.login');
        expect(web.calls.first.params, ['hunter2']);
        expect(web.calls.first.headers, isNot(contains('Cookie')));
        expect(web.calls.last.headers['Cookie'], '_session_id=session-1');
        for (final call in web.calls) {
          expect('${call.uri}', isNot(contains('hunter2')));
        }
      },
    );

    test("the server's clock does not throw the session away", () async {
      // The fake dates every cookie to 1970: a server whose clock is behind.
      final web = FakeDelugeWeb();
      final client = _clientOver(web);

      await client.version();
      await client.version();

      expect(web.to('auth.login'), hasLength(1));
    });

    test('three questions at once are one sign-in', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);

      await Future.wait([
        client.snapshot(),
        client.version(),
        client.sessionTotals(),
      ]);

      expect(web.to('auth.login'), hasLength(1));
    });

    test('an expired session is renewed once and the call repeated', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);
      await client.version();

      web.restart();

      expect(await client.version(), '2.2.0');
      expect(web.to('auth.login'), hasLength(2));
    });

    test('an expired session is renewed once for all that was asked', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);
      await client.snapshot();
      await client.sessionTotals();

      web.restart();
      // What one poll of an open page asks. The second call used to fail, with
      // a sentence about a proxy that eats cookies.
      await Future.wait([client.snapshot(), client.sessionTotals()]);

      expect(web.to('auth.login'), hasLength(2));
    });

    test('a proxy that eats the cookie does not sign in for ever', () async {
      final web = FakeDelugeWeb()..keepsSessions = false;
      final client = _clientOver(web);

      await expectLater(
        client.version(),
        _throwsDeluge(
          ServiceFailureReason.invalidResponse,
          contains('forwards cookies'),
        ),
      );
      expect(web.to('auth.login'), hasLength(2));
    });

    test('a refused password is asked once and never again', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web, password: 'wrong');

      for (var tick = 0; tick < 3; tick++) {
        await expectLater(
          client.snapshot(),
          _throwsDeluge(ServiceFailureReason.unauthorized),
        );
      }

      expect(web.methods, ['auth.login']);
    });

    test('no failure ever carries the password or the session', () async {
      final web = FakeDelugeWeb();
      final refused = _clientOver(web, password: 'wrong-secret');
      Object? error;
      try {
        await refused.version();
      } catch (e) {
        error = e;
      }
      expect('$error', isNot(contains('wrong-secret')));

      web.on('daemon.get_version', const DelugeReply.error('boom'));
      try {
        await _clientOver(web).version();
      } catch (e) {
        error = e;
      }
      expect('$error', isNot(contains('hunter2')));
      expect('$error', isNot(contains('session-')));
    });
  });

  group('the daemon behind the Web UI', () {
    test('the only one on the list is connected without asking', () async {
      final web = FakeDelugeWeb()..connected = false;
      final client = _clientOver(web);

      expect(await client.version(), '2.2.0');

      expect(web.to('web.connect').single.params, ['host-1']);
    });

    test('is connected again after the Web UI restarts, for all that was '
        'asked', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);
      // A poll a moment ago: the proof it left still stands.
      await Future.wait([client.snapshot(), client.sessionTotals()]);

      web
        ..restart()
        ..connected = false;
      await Future.wait([client.snapshot(), client.sessionTotals()]);

      expect(web.to('web.connect'), hasLength(1));
      expect(web.to('auth.login'), hasLength(2));
    });

    test('is connected once, whatever asks at the same moment', () async {
      final web = FakeDelugeWeb()..connected = false;
      final client = _clientOver(web);
      var connecting = 0;
      // The real one refuses a second connection while the first is made.
      web.reply('web.connect', (_) {
        if (++connecting > 1) web.connected = false;
        return null;
      });
      web.reply('web.connected', (_) => connecting == 1);
      web.replace('web.update_ui', {
        'connected': true,
        'torrents': const <String, Object?>{},
        'filters': const <String, Object?>{},
        'stats': const <String, Object?>{},
      });
      web.on('core.get_session_status', const <String, Object?>{});
      web.on('daemon.get_version', '2.2.0');

      await Future.wait([client.sessionTotals(), client.version()]);

      expect(web.to('web.connect'), hasLength(1));
    });

    test('of several, the one on its own machine is', () async {
      final web = FakeDelugeWeb()
        ..connected = false
        ..hosts = [
          ['far', 'seedbox.example', 58846, 'matt'],
          ['near', '127.0.0.1', 58846, 'localclient'],
        ];
      final client = _clientOver(web);

      await client.version();

      expect(web.to('web.connect').single.params, ['near']);
    });

    test('two remote ones are a choice, and the choice is not ours', () async {
      final web = FakeDelugeWeb()
        ..connected = false
        ..hosts = [
          ['a', 'one.example', 58846, 'matt'],
          ['b', 'two.example', 58846, 'matt'],
        ];
      final client = _clientOver(web);

      await expectLater(client.version(), throwsA(isA<DelugeDaemonDetached>()));
      expect(web.to('web.connect'), isEmpty);
    });

    test('a daemon that is down is said as such, and tried again only '
        'after a pause', () async {
      final web = FakeDelugeWeb()
        ..connected = false
        ..connects = false;
      var now = DateTime(2026, 12, 21, 21);
      final client = _clientOver(web)..clock = () => now;

      for (var tick = 0; tick < 3; tick++) {
        await expectLater(
          client.snapshot(),
          throwsA(
            isA<DelugeDaemonDetached>()
                .having(
                  (e) => e.reason,
                  'reason',
                  ServiceFailureReason.serverError,
                )
                .having((e) => e.failureDetail, 'detail', contains('deluged')),
          ),
        );
        now = now.add(const Duration(seconds: 3));
      }
      expect(web.to('web.connect'), hasLength(1));

      now = now.add(const Duration(seconds: 15));
      web.connects = true;
      expect((await client.snapshot()).torrents, isEmpty);
      expect(web.to('web.connect'), hasLength(2));
    });

    test('one proof covers what a page asks beside its poll', () async {
      final web = FakeDelugeWeb();
      var now = DateTime(2026, 12, 21, 21);
      final client = _clientOver(web)..clock = () => now;

      await client.snapshot();
      await client.sessionTotals();
      await client.torrentFiles(_pack);
      expect(web.to('web.connected'), isEmpty);

      now = now.add(const Duration(seconds: 11));
      await client.sessionTotals();
      expect(web.to('web.connected'), hasLength(1));
    });

    test('an unknown core method means the daemon went away', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);
      await client.snapshot();

      web.on(
        'core.get_session_status',
        const DelugeReply.error('Unknown method', code: 2),
      );

      await expectLater(
        client.sessionTotals(),
        throwsA(isA<DelugeDaemonDetached>()),
      );
    });

    test('an unknown label method is the daemon gone, when it is, and the '
        'question is asked again once it is back', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);
      await client.snapshot();

      // The Web UI restarted: no daemon behind it, and no method of one known.
      web.connected = false;
      web.reply(
        'label.get_labels',
        (_) => web.connected
            ? const ['tv']
            : const DelugeReply.error('Unknown method', code: 2),
      );
      web.on('label.set_torrent', null);

      await client.setLabel(_pack, 'tv');

      expect(web.to('web.connect'), hasLength(1));
      expect(web.to('label.set_torrent'), hasLength(1));
    });

    test('with the daemon there, it is the plugin that is off', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);
      await client.snapshot();
      web.on(
        'label.get_labels',
        const DelugeReply.error('Unknown method', code: 2),
      );

      await expectLater(
        client.setLabel(_pack, 'tv'),
        throwsA(
          isA<DelugeException>()
              .having((e) => e, 'type', isNot(isA<DelugeDaemonDetached>()))
              .having((e) => e.rejectedByDaemon, 'refused', isTrue),
        ),
      );
      expect(web.to('web.connect'), isEmpty);
    });
  });

  group('the snapshot, off a real 2.2.0', () {
    test(
      'reads the torrents, the figures and the labels in one call',
      () async {
        final web = FakeDelugeWeb()
          ..on('web.update_ui', delugeFixture('update_ui'));
        final client = _clientOver(web);

        final snapshot = await client.snapshot();

        expect(web.methods, ['auth.login', 'web.update_ui']);
        expect(snapshot.torrents.map((t) => t.name), [
          'pack',
          'solo.iso',
          'show',
          'Some Magnet',
        ]);
        // `All` and the unlabelled are the filter's own entries, not labels.
        expect(snapshot.labels, ['movies', 'tv']);
        expect(snapshot.stats.freeSpace, greaterThan(0));
      },
    );

    test('asks for the fields a menu and a row start from', () async {
      final web = FakeDelugeWeb();
      await _clientOver(web).snapshot();

      final keys = web.to('web.update_ui').single.params.first as List;
      expect(
        keys,
        containsAll(<String>[
          'max_download_speed',
          'max_upload_speed',
          'tracker_status',
          'time_since_transfer',
          'active_time',
          'label',
        ]),
      );
      // One torrent's page asks for these; the list's poll never does.
      expect(keys, isNot(contains('files')));
      expect(keys, isNot(contains('trackers')));
    });

    test(
      'no label filter is the plugin being off, not a lack of labels',
      () async {
        final answer = delugeFixture('update_ui') as Map<String, dynamic>;
        (answer['filters'] as Map).remove('label');
        final web = FakeDelugeWeb()..on('web.update_ui', answer);

        expect((await _clientOver(web).snapshot()).labels, isNull);
      },
    );

    test("a seedbox's worth reads the same off the UI isolate", () async {
      final web = FakeDelugeWeb()
        ..on('web.update_ui', {
          'connected': true,
          'torrents': {
            for (var i = 0; i < 250; i++)
              'hash$i': {'name': 'Torrent $i', 'state': 'Seeding'},
          },
          'filters': null,
          'stats': const <String, Object?>{},
        });

      final torrents = (await _clientOver(web).snapshot()).torrents;

      expect(torrents, hasLength(250));
      expect(torrents.first.name, 'Torrent 0');
      expect(torrents.last.name, 'Torrent 249');
    });

    test('the read after a write asks the daemon, not the cache', () async {
      final web = FakeDelugeWeb()
        ..on('web.update_ui', {
          'connected': true,
          'torrents': {
            _pack: {'name': 'pack', 'state': 'Seeding'},
          },
          'filters': null,
          'stats': const <String, Object?>{},
        })
        ..on('core.get_torrents_status', {
          _pack: {'name': 'pack', 'state': 'Paused'},
        });
      var now = DateTime(2026, 12, 21, 21);
      final client = _clientOver(web)..clock = () => now;

      expect((await client.torrents()).single.state, DelugeState.seeding);
      await client.stop([_pack]);
      expect((await client.torrents()).single.state, DelugeState.paused);

      now = now.add(const Duration(seconds: 6));
      await client.torrents();
      expect(web.to('core.get_torrents_status'), hasLength(1));
    });

    test('a torrent seen to start again is dated from then', () async {
      Map<String, Object?> ui(String state) => {
        'connected': true,
        'torrents': {
          _pack: {
            'name': 'pack',
            'state': state,
            'time_added': 1000,
            'time_since_transfer': 900000,
          },
        },
        'filters': null,
        'stats': const <String, Object?>{},
      };
      final web = FakeDelugeWeb()
        ..on('web.update_ui', ui('Paused'))
        ..on('web.update_ui', ui('Downloading'));
      final now = DateTime(2026, 12, 21, 21);
      final client = _clientOver(web)..clock = () => now;

      expect((await client.torrents()).single.resumedDate, 0);
      expect(
        (await client.torrents()).single.resumedDate,
        now.millisecondsSinceEpoch ~/ 1000,
      );
    });
  });

  group("one torrent's files and trackers, off a real 2.2.0", () {
    test('files keep the index a priority is written by', () async {
      final web = FakeDelugeWeb()
        ..on('core.get_torrent_status', delugeFixture('torrent_files'));

      final files = await _clientOver(web).torrentFiles(_pack);

      expect(web.to('core.get_torrent_status').single.params, [
        _pack,
        ['files', 'file_progress', 'file_priorities'],
      ]);
      expect(files.map((f) => (f.index, f.path)), [
        (0, 'pack/sub/c.nfo'),
        (1, 'pack/a.mkv'),
        (2, 'pack/b.srt'),
      ]);
      expect(files.first.priority, DelugeFilePriority.normal);
    });

    test('trackers read the last announce', () async {
      final web = FakeDelugeWeb()
        ..on('core.get_torrent_status', delugeFixture('torrent_trackers'));

      final trackers = await _clientOver(web).torrentTrackers(_pack);

      expect(trackers.first.url, 'http://tracker.invalid/announce');
      expect(trackers.first.fails, 1);
    });

    test('a priority goes out as the whole list, one entry changed', () async {
      final web = FakeDelugeWeb()
        ..on('core.get_torrent_status', {
          'file_priorities': [4, 4, 0],
        });

      await _clientOver(
        web,
      ).setFilePriority(_pack, [1], DelugeFilePriority.high);

      expect(web.to('core.set_torrent_options').single.params, [
        [_pack],
        {
          'file_priorities': [4, 7, 0],
        },
      ]);
    });

    test('an index the torrent does not have never reaches it', () async {
      final web = FakeDelugeWeb()
        ..on('core.get_torrent_status', {
          'file_priorities': [4],
        });

      await expectLater(
        _clientOver(web).setFilePriority(_pack, [3], DelugeFilePriority.skip),
        throwsA(isA<DelugeException>()),
      );
      expect(web.to('core.set_torrent_options'), isEmpty);
    });
  });

  group('writes', () {
    test('an empty selection throws before it is sent', () async {
      // `core.pause_torrents` with no list is every torrent there is.
      final web = FakeDelugeWeb();
      final client = _clientOver(web);

      for (final write in <Future<void> Function()>[
        () => client.start([]),
        () => client.stop([]),
        () => client.verify([]),
        () => client.reannounce([]),
        () => client.queueMove([], DelugeQueueMove.top),
        () => client.removeTorrents([]),
        () => client.setSpeedLimits([], downloadKbPerSec: 5),
      ]) {
        await expectLater(write(), throwsA(isA<DelugeException>()));
      }
      expect(web.calls, isEmpty);
    });

    test('each command is its own method, with the hashes', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);

      await client.start([_pack]);
      await client.stop([_pack]);
      await client.verify([_pack]);
      await client.reannounce([_pack]);
      await client.queueMove([_pack], DelugeQueueMove.bottom);

      final writes = web.calls.where((call) => call.method.startsWith('core.'));
      expect(writes.map((call) => call.method), [
        'core.resume_torrents',
        'core.pause_torrents',
        'core.force_recheck',
        'core.force_reannounce',
        'core.queue_bottom',
      ]);
      for (final call in writes) {
        expect(call.params, [
          [_pack],
        ]);
      }
    });

    test(
      'a torrent gone from the selection does not hold back the rest',
      () async {
        final web = FakeDelugeWeb()
          ..on(
            'core.pause_torrents',
            DelugeReply.error(_keyError(_solo), code: 4),
          )
          ..on('core.pause_torrents', null)
          ..on('core.get_session_state', [_pack]);
        final client = _clientOver(web);

        await client.stop([_pack, _solo]);

        expect(
          web.to('core.pause_torrents').map((call) => call.params.single),
          [
            [_pack, _solo],
            [_pack],
          ],
        );
      },
    );

    test('one torrent that is gone says so', () async {
      final web = FakeDelugeWeb()
        ..on(
          'core.pause_torrents',
          DelugeReply.error(_keyError(_solo), code: 4),
        );

      await expectLater(
        _clientOver(web).stop([_solo]),
        throwsA(
          isA<DelugeException>().having(
            (e) => e.message,
            'message',
            'This torrent is no longer in Deluge.',
          ),
        ),
      );
    });

    test('remove keeps the downloaded files unless it is told', () async {
      final web = FakeDelugeWeb()
        ..on('core.remove_torrents', const <Object?>[]);
      final client = _clientOver(web);

      await client.removeTorrents([_pack]);
      await client.removeTorrents([_pack], deleteLocalData: true);

      expect(web.to('core.remove_torrents').map((call) => call.params.last), [
        false,
        true,
      ]);
    });

    test('a no from Deluge changed nothing; an answer that broke off may '
        'have', () async {
      final web = FakeDelugeWeb()
        ..on(
          'core.pause_torrents',
          const DelugeReply.error('Permission denied'),
        );
      await expectLater(
        _clientOver(web).stop([_pack]),
        throwsA(
          isA<DelugeException>()
              .having(isServiceRefusal, 'refused', isTrue)
              .having(writeMayHaveLanded, 'may have landed', isFalse),
        ),
      );

      const lost = DelugeException(
        'Deluge request failed',
        reason: ServiceFailureReason.timeout,
      );
      expect(isServiceRefusal(lost), isFalse);
      expect(writeMayHaveLanded(lost), isTrue);
    });

    test('a write with no daemon behind the Web UI changed nothing, and can '
        'be sent again', () async {
      final web = FakeDelugeWeb()
        ..connected = false
        ..connects = false;

      await expectLater(
        _clientOver(web).stop([_pack]),
        throwsA(
          isA<DelugeDaemonDetached>()
              .having(writeMayHaveLanded, 'may have landed', isFalse)
              .having(isServiceRefusal, 'refused as made', isFalse),
        ),
      );
      expect(web.to('core.pause_torrents'), isEmpty);
    });

    test('what could not be removed is in the answer, and said', () async {
      final web = FakeDelugeWeb()
        ..on('core.remove_torrents', [
          [_pack, 'Permission denied'],
          [_solo, 'torrent_id $_solo not in session.'],
        ]);

      await expectLater(
        _clientOver(web).removeTorrents([_pack, _solo]),
        throwsA(
          isA<DelugeException>().having(
            (e) => e.message,
            'message',
            '1 of 2 were not removed: Permission denied',
          ),
        ),
      );
    });

    test('a torrent already gone is what a remove asked for', () async {
      final web = FakeDelugeWeb()
        ..on('core.remove_torrents', [
          [_solo, 'torrent_id $_solo not in session.'],
        ]);

      await _clientOver(web).removeTorrents([_solo]);
    });

    test('no limit is -1 on the wire, never 0', () async {
      // Deluge's 0 is a limit of nothing: the torrent stops without a word.
      final web = FakeDelugeWeb();
      final client = _clientOver(web);

      await client.setSpeedLimits([_pack], downloadKbPerSec: 0);
      await client.setSpeedLimits([_pack], uploadKbPerSec: 512);
      await client.setSessionPreferences(downloadLimitKb: 0);

      expect(web.to('core.set_torrent_options').map((c) => c.params.last), [
        {'max_download_speed': -1},
        {'max_upload_speed': 512},
      ]);
      expect(web.to('core.set_config').single.params.single, {
        'max_download_speed': -1,
      });
    });

    test('the settings write sends only what was changed', () async {
      final web = FakeDelugeWeb();
      final client = _clientOver(web);

      await client.setSessionPreferences();
      expect(web.calls, isEmpty);

      await client.setSessionPreferences(
        listenPort: 51413,
        encryption: DelugeEncryption.forced,
      );
      expect(web.to('core.set_config').single.params.single, {
        'listen_ports': [51413, 51413],
        'enc_in_policy': 0,
        'enc_out_policy': 0,
      });
    });
  });

  group('adding', () {
    test(
      'a magnet, an address and a file each take their own method',
      () async {
        final web = FakeDelugeWeb()
          ..on('core.add_torrent_magnet', _pack)
          ..on('core.add_torrent_url', _pack)
          ..on('core.add_torrent_file', _pack);
        final client = _clientOver(web);

        await client.addTorrent('  magnet:?xt=urn:btih:$_pack ');
        await client.addTorrent(
          'https://example.net/a.torrent',
          downloadLocation: ' /data ',
          paused: true,
        );
        await client.addTorrentFile(
          Uint8List.fromList([1, 2, 3]),
          name: 'a.torrent',
        );

        expect(web.to('core.add_torrent_magnet').single.params, [
          'magnet:?xt=urn:btih:$_pack',
          <String, Object?>{},
        ]);
        expect(web.to('core.add_torrent_url').single.params, [
          'https://example.net/a.torrent',
          {'add_paused': true, 'download_location': '/data'},
        ]);
        expect(web.to('core.add_torrent_file').single.params, [
          'a.torrent',
          base64Encode([1, 2, 3]),
          <String, Object?>{},
        ]);
      },
    );

    test('a duplicate is a duplicate, not a failure', () async {
      final web = FakeDelugeWeb()
        ..on(
          'core.add_torrent_magnet',
          const DelugeReply.error(
            "Failure: [Failure instance: Traceback (failure with no frames): "
            "<class 'deluge.error.AddTorrentError'>: Torrent already in "
            'session ($_pack).\n]',
            code: 4,
          ),
        );

      final outcome = await _clientOver(
        web,
      ).addTorrent('magnet:?xt=urn:btih:$_pack');

      expect(outcome.isDuplicate, isTrue);
      expect(outcome.hash, _pack);
    });

    test('a null answer with no reason is not an add', () async {
      final web = FakeDelugeWeb()..on('core.add_torrent_magnet', null);

      await expectLater(
        _clientOver(web).addTorrent('magnet:?xt=urn:btih:$_pack'),
        throwsA(isA<DelugeException>()),
      );
    });

    test('a label that fails leaves the torrent added, and says so', () async {
      final web = FakeDelugeWeb()
        ..on('core.add_torrent_magnet', _pack)
        ..on('label.get_labels', const <Object?>[])
        ..on('label.add', const DelugeReply.error('Unknown method', code: 2));

      final outcome = await _clientOver(
        web,
      ).addTorrent('magnet:?xt=urn:btih:$_pack', label: 'movies');

      expect(outcome.hash, _pack);
      expect(outcome.labelFailure, isNotEmpty);
    });
  });

  group('labels', () {
    test('a new one is made first, in the case the plugin keeps', () async {
      final web = FakeDelugeWeb()..on('label.get_labels', ['tv']);
      final client = _clientOver(web);

      await client.setLabel(_pack, ' Movies ');
      await client.setLabel(_pack, 'tv');
      await client.setLabel(_pack, '');

      expect(web.to('label.add').map((call) => call.params), [
        ['movies'],
      ]);
      expect(web.to('label.set_torrent').map((call) => call.params), [
        [_pack, 'movies'],
        [_pack, 'tv'],
        [_pack, ''],
      ]);
    });

    test('knows the names the plugin refuses', () {
      expect(DelugeClient.isValidLabel('tv-sonarr'), isTrue);
      expect(DelugeClient.isValidLabel(' Movies_4k.uhd '), isTrue);
      expect(DelugeClient.isValidLabel('two words'), isFalse);
      expect(DelugeClient.isValidLabel('perché'), isFalse);
      expect(DelugeClient.isValidLabel(''), isFalse);
    });

    test('switching the plugin on is proved by its being on', () async {
      final web = FakeDelugeWeb()
        ..on('core.enable_plugin', true)
        ..on('core.get_enabled_plugins', ['Label'])
        ..on('core.get_enabled_plugins', const <Object?>[]);
      final client = _clientOver(web);

      await client.enableLabels();
      await expectLater(
        client.enableLabels(),
        throwsA(
          isA<DelugeException>().having(
            (e) => e.message,
            'message',
            contains('did not start'),
          ),
        ),
      );
    });
  });

  group("Deluge's own words", () {
    test('come out of the traceback around them', () {
      expect(
        DelugeClient.sentenceOf(
          'Failure: [Failure instance: Traceback (failure with no frames): '
          "<class 'deluge.error.InvalidTorrentError'>: Unable to add torrent, "
          'decoding filedump failed: unexpected end\n'
          '/usr/lib/python3/site-packages/deluge/core.py:12:add\n]',
        ),
        'Unable to add torrent, decoding filedump failed: unexpected end',
      );
    });

    test('a hash alone is a torrent that is gone', () {
      expect(
        DelugeClient.sentenceOf(_keyError(_pack)),
        'This torrent is no longer in Deluge.',
      );
    });

    test('nothing at all still says something', () {
      expect(DelugeClient.sentenceOf(''), 'Deluge refused the request.');
    });
  });

  test('the settings read the recorded configuration', () async {
    final web = FakeDelugeWeb()
      ..on('core.get_config_values', delugeFixture('config_values'))
      ..on('core.get_listen_port', 51765);

    final session = await _clientOver(web).session();

    expect(session.version, '2.2.0');
    expect(session.activePort, 51765);
    expect(session.maxActiveDownloading, 3);
    expect(session.encryptionIn, DelugeEncryption.enabled);
  });
}

String _keyError(String hash) =>
    'Failure: [Failure instance: Traceback (failure with no frames): '
    "<class 'KeyError'>: '$hash'\n]";
