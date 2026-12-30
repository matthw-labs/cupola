import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/features/sabnzbd/data/sabnzbd_client.dart';

import '../../../test_helpers/capturing_http_adapter.dart';
import '../../../test_helpers/fixtures.dart';

SabnzbdClient _client(CapturingHttpAdapter adapter, {String key = 'SECRET'}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://sab.local'))
    ..httpClientAdapter = adapter;
  return SabnzbdClient(url: 'https://sab.local', apiKey: key, dio: dio);
}

void main() {
  group('SabnzbdClient', () {
    test('getVersion uses mode=version and omits the api key', () async {
      final adapter = CapturingHttpAdapter(response: {'version': '4.2.0'});
      final client = _client(adapter);

      expect(await client.getVersion(), '4.2.0');
      expect(adapter.lastUri!.queryParameters['mode'], 'version');
      expect(adapter.lastUri!.queryParameters.containsKey('apikey'), isFalse);
    });

    test('getQueue sends apikey + output=json and parses the queue', () async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('sabnzbd/queue.json'),
      );
      final client = _client(adapter);

      final queue = await client.getQueue();

      expect(adapter.lastUri!.queryParameters['mode'], 'queue');
      expect(adapter.lastUri!.queryParameters['apikey'], 'SECRET');
      expect(adapter.lastUri!.queryParameters['output'], 'json');
      expect(queue.paused, isFalse);
      expect(queue.slots, hasLength(1));
      expect(queue.slots.first.percentage, 50);
      expect(queue.speedLabel, '2.0\u00A0MB/\u2060s');
      expect(queue.sizeLeftLabel, '1.5\u00A0GB');
    });

    test('getHistory parses completed and failed slots', () async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('sabnzbd/history.json'),
      );
      final slots = await _client(adapter).getHistory();

      expect(slots, hasLength(2));
      expect(slots.first.failed, isFalse);
      expect(slots[1].failed, isTrue);
      expect(slots[1].failMessage, contains('Unpacking failed'));
    });

    test('throws a SabnzbdException on an API error envelope', () async {
      final adapter = CapturingHttpAdapter(
        response: {'status': false, 'error': 'API Key Incorrect'},
      );
      final client = _client(adapter);

      expect(client.getQueue(), throwsA(isA<SabnzbdException>()));
    });

    test('a bare {"status": false} is a failure, not a silent success', () {
      // Regression: the guard used to require BOTH `status == false` AND a
      // non-null `error`, so SABnzbd's bare refusal (what it answers for a
      // queue command against an nzo_id that left the queue between the poll
      // and the tap) fell through as success and the UI reported "Job
      // removed" for work the server never did.
      final adapter = CapturingHttpAdapter(response: {'status': false});
      final client = _client(adapter);

      expect(
        client.deleteJob('nzo_gone'),
        throwsA(
          isA<SabnzbdException>().having(
            (e) => e.message,
            'message',
            contains('rejected'),
          ),
        ),
      );
    });

    test('a no from SABnzbd changed nothing; no answer at all may have', () {
      Matcher refused() => throwsA(
        isA<SabnzbdException>()
            .having(isServiceRefusal, 'refused', isTrue)
            .having(writeMayHaveLanded, 'may have landed', isFalse),
      );
      SabnzbdClient answering(Map<String, dynamic> body) =>
          _client(CapturingHttpAdapter(response: body));

      expect(answering({'status': false}).deleteJob('nzo_gone'), refused());
      expect(
        answering({'status': false}).addFile('a.nzb', const [1]),
        refused(),
      );
      expect(
        answering({
          'status': true,
          'nzo_ids': <String>[],
        }).addFile('a.nzb', const [1]),
        refused(),
      );

      const lost = SabnzbdException(
        'SABnzbd request failed',
        reason: ServiceFailureReason.timeout,
      );
      expect(isServiceRefusal(lost), isFalse);
      expect(writeMayHaveLanded(lost), isTrue);
    });

    test('a bare refusal is not misreported as an auth problem', () {
      final adapter = CapturingHttpAdapter(response: {'status': false});
      final client = _client(adapter);

      expect(
        client.pauseJob('nzo_gone'),
        throwsA(
          isA<SabnzbdException>().having(
            (e) => e.reason,
            'reason',
            ServiceFailureReason.unknown,
          ),
        ),
      );
    });

    test('a rejected API key is reported as unauthorized, not unreachable', () {
      // SABnzbd answers 200 for a bad key, so the reason comes from the
      // message: this is what lets onboarding say "key rejected".
      final adapter = CapturingHttpAdapter(
        response: {'status': false, 'error': 'API Key Incorrect'},
      );
      final client = _client(adapter);

      expect(
        client.getQueue(),
        throwsA(
          isA<SabnzbdException>().having(
            (e) => e.reason,
            'reason',
            ServiceFailureReason.unauthorized,
          ),
        ),
      );
    });

    test('redactSabnzbdSecrets strips the api key from any string', () {
      final redacted = redactSabnzbdSecrets(
        'https://sab.local/api?mode=queue&apikey=SECRET123&output=json',
      );
      expect(redacted, isNot(contains('SECRET123')));
      expect(redacted, contains('apikey=***'));
    });

    test('getServerStats parses lifetime totals', () async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('sabnzbd/server_stats.json'),
      );
      final stats = await _client(adapter).getServerStats();

      expect(adapter.lastUri!.queryParameters['mode'], 'server_stats');
      expect(stats.total, 5497558138880);
      expect(stats.totalLabel, '5.0\u00A0TB');
    });

    test('getServers reads only the servers config section', () async {
      final adapter = CapturingHttpAdapter(
        response: {
          'config': {
            'servers': [
              {
                'name': 'primary',
                'displayname': 'Primary news',
                'host': 'news.example.test',
                'port': 563,
                'connections': 20,
                'enable': true,
                'ssl': true,
                'optional': false,
                'priority': 0,
                'password': 'must-not-escape',
              },
            ],
          },
        },
      );

      final servers = await _client(adapter).getServers();

      final query = adapter.lastUri!.queryParameters;
      expect(query['mode'], 'get_config');
      expect(query['section'], 'servers');
      expect(servers.single.name, 'Primary news');
      expect(servers.single.host, 'news.example.test');
      expect(servers.single.ssl, isTrue);
    });

    test('getCategories returns the category list', () async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('sabnzbd/get_cats.json'),
      );
      final cats = await _client(adapter).getCategories();

      expect(adapter.lastUri!.queryParameters['mode'], 'get_cats');
      expect(cats, containsAll(['*', 'movies', 'tv', 'software']));
    });

    test(
      'getFeeds reads the rss config section and counts filters only',
      () async {
        final adapter = CapturingHttpAdapter(
          response: jsonFixtureMap('sabnzbd/get_config_rss.json'),
        );
        final client = _client(adapter);

        final feeds = await client.getFeeds();

        final query = adapter.lastUri!.queryParameters;
        expect(query['mode'], 'get_config');
        expect(query['section'], 'rss');
        expect(query['apikey'], 'SECRET');
        expect(feeds, hasLength(1));
        expect(feeds.single.name, 'zzprobe');
        expect(feeds.single.urls, ['http://127.0.0.1:9/rss.xml']);
        expect(feeds.single.hosts, ['127.0.0.1']);
        expect(feeds.single.category, '*');
        expect(feeds.single.enabled, isTrue);
        // One `filter0` entry in the capture: a count, never an interpretation.
        expect(feeds.single.filterCount, 1);
      },
    );

    test(
      'getFeeds is an empty list when the config carries no feeds',
      () async {
        final adapter = CapturingHttpAdapter(
          response: {
            'config': {'rss': <Object?>[]},
          },
        );

        expect(await _client(adapter).getFeeds(), isEmpty);
      },
    );

    test(
      'setFeedEnabled sends only keyword and enable beside section',
      () async {
        final adapter = CapturingHttpAdapter(
          response: jsonFixtureMap('sabnzbd/set_config_rss_enable_only.json'),
        );
        final client = _client(adapter);

        await client.setFeedEnabled('zzprobe', false);

        final query = adapter.lastUri!.queryParameters;
        expect(query['mode'], 'set_config');
        expect(query['section'], 'rss');
        expect(query['keyword'], 'zzprobe');
        expect(query['enable'], '0');
        // Nothing else rides along: every other feed field stays on the server.
        expect(query.keys, {
          'mode',
          'output',
          'apikey',
          'section',
          'keyword',
          'enable',
        });
      },
    );

    test('readRssNow asks SABnzbd to read its feeds', () async {
      final adapter = CapturingHttpAdapter(response: {'status': true});
      final client = _client(adapter);

      await client.readRssNow();

      expect(adapter.lastUri!.queryParameters['mode'], 'rss_now');
      expect(adapter.lastUri!.queryParameters['apikey'], 'SECRET');
    });

    test('addUrl passes the NZB URL + category via query parameters', () async {
      final adapter = CapturingHttpAdapter(response: {'status': true});
      final client = _client(adapter);

      await client.addUrl(
        'https://indexer.local/get/x.nzb',
        category: 'tv',
        priority: 1,
      );

      final q = adapter.lastUri!.queryParameters;
      expect(q['mode'], 'addurl');
      expect(q['name'], 'https://indexer.local/get/x.nzb');
      expect(q['cat'], 'tv');
      expect(q['priority'], '1');
      expect(q['apikey'], 'SECRET');
    });

    test(
      'addFile posts the file as multipart with the key in the query',
      () async {
        final adapter = CapturingHttpAdapter(
          response: jsonFixtureMap('sabnzbd/addfile_reply.json'),
        );
        final client = _client(adapter);

        final ids = await client.addFile('Local.Release.nzb', [
          60,
          110,
          122,
          98,
        ], category: 'tv');

        expect(ids, ['3ff2b232-e404-4b30-b994-b21028149ae3']);
        // The key travels the way this client always sends it: the query string.
        expect(adapter.lastUri!.queryParameters['apikey'], 'SECRET');
        expect(adapter.lastUri!.queryParameters, isNot(contains('mode')));
        // The body is the multipart form: mode, output, cat and the file under
        // `name`, carrying its own filename and bytes.
        final body = adapter.lastBody as String;
        expect(body, contains('name="mode"'));
        expect(body, contains('addfile'));
        expect(body, contains('name="output"'));
        expect(body, contains('name="name"'));
        expect(body, contains('filename="Local.Release.nzb"'));
        expect(body, contains('<nzb'));
        expect(body, contains('name="cat"'));
        expect(body, contains('tv'));
      },
    );

    test('addFile omits the category when none was picked', () async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('sabnzbd/addfile_reply.json'),
      );

      await _client(adapter).addFile('a.nzb', [60]);

      expect(adapter.lastBody as String, isNot(contains('name="cat"')));
    });

    test('addFile fails when the reply names no created job', () async {
      final adapter = CapturingHttpAdapter(response: {'status': true});
      expect(
        _client(adapter).addFile('a.nzb', [60]),
        throwsA(isA<SabnzbdException>()),
      );
    });

    test('addFile fails on an empty nzo_ids list', () async {
      final adapter = CapturingHttpAdapter(
        response: {'status': true, 'nzo_ids': <String>[]},
      );
      expect(
        _client(adapter).addFile('a.nzb', [60]),
        throwsA(isA<SabnzbdException>()),
      );
    });

    test('addFile fails when a web page answers instead of SABnzbd', () async {
      final adapter = CapturingHttpAdapter(
        response: '<html><body>Sign in</body></html>',
      );
      expect(
        _client(adapter).addFile('a.nzb', [60]),
        throwsA(isA<SabnzbdException>()),
      );
    });

    test('pauseJob / resumeJob / deleteJob target a single NZO id', () async {
      final adapter = CapturingHttpAdapter(response: {'status': true});
      final client = _client(adapter);

      await client.pauseJob('nzo_1');
      expect(adapter.lastUri!.queryParameters['name'], 'pause');
      expect(adapter.lastUri!.queryParameters['value'], 'nzo_1');

      await client.resumeJob('nzo_1');
      expect(adapter.lastUri!.queryParameters['name'], 'resume');

      await client.deleteJob('nzo_1');
      expect(adapter.lastUri!.queryParameters['name'], 'delete');
      expect(adapter.lastUri!.queryParameters['value'], 'nzo_1');
      // SABnzbd keeps what it downloaded unless told otherwise.
      expect(adapter.lastUri!.queryParameters, isNot(contains('del_files')));
    });

    test('bulk pause sends every id comma separated in one request', () async {
      final adapter = CapturingHttpAdapter(
        response: jsonFixtureMap('sabnzbd/queue_bulk_pause_reply.json'),
      );
      final client = _client(adapter);

      final ids = await client.pauseJobs(['nzo_1', 'nzo_2']);

      expect(ids, [
        '3ff2b232-e404-4b30-b994-b21028149ae3',
        'ef6d27bf-ef1f-4e61-9b2a-aa9e1c442c8c',
      ]);
      expect(adapter.callCount, 1);
      final query = adapter.lastUri!.queryParameters;
      expect(query['mode'], 'queue');
      expect(query['name'], 'pause');
      expect(query['value'], 'nzo_1,nzo_2');
      expect(query['apikey'], 'SECRET');
    });

    test('bulk resume and delete ride the same one request', () async {
      final adapter = CapturingHttpAdapter(response: {'status': true});
      final client = _client(adapter);

      await client.resumeJobs(['nzo_1', 'nzo_2', 'nzo_3']);
      expect(adapter.lastUri!.queryParameters['name'], 'resume');
      expect(adapter.lastUri!.queryParameters['value'], 'nzo_1,nzo_2,nzo_3');

      await client.deleteJobs(['nzo_3', 'nzo_1']);
      expect(adapter.lastUri!.queryParameters['name'], 'delete');
      // The caller's order rides along, and the files stay unless asked.
      expect(adapter.lastUri!.queryParameters['value'], 'nzo_3,nzo_1');
      expect(adapter.lastUri!.queryParameters, isNot(contains('del_files')));
      expect(adapter.callCount, 2);
    });

    test('bulk delete removes the downloaded files only when asked', () async {
      final adapter = CapturingHttpAdapter(response: {'status': true});

      await _client(adapter).deleteJobs(['nzo_1', 'nzo_2'], deleteFiles: true);

      expect(adapter.lastUri!.queryParameters['name'], 'delete');
      expect(adapter.lastUri!.queryParameters['del_files'], '1');
    });

    test('deleteJob removes the downloaded files only when asked', () async {
      final adapter = CapturingHttpAdapter(response: {'status': true});
      final client = _client(adapter);

      await client.deleteJob('nzo_1', deleteFiles: true);

      expect(adapter.lastUri!.queryParameters['name'], 'delete');
      expect(adapter.lastUri!.queryParameters['value'], 'nzo_1');
      expect(adapter.lastUri!.queryParameters['del_files'], '1');
    });
  });
}
