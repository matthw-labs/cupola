import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/qbittorrent/data/qbittorrent_client.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/models/qbittorrent_preferences.dart';
import 'package:cupola/features/qbittorrent/domain/models/torrent.dart';
import 'package:cupola/features/qbittorrent/domain/queue_order.dart';

/// In-memory [HttpClientAdapter] keyed by request path. Decodes the request
/// stream to expose form-urlencoded bodies as a Map for easier assertions.
class _StubAdapter implements HttpClientAdapter {
  final Map<String, dynamic> responses = {};
  final Map<String, Exception> exceptions = {};

  final List<RequestOptions> requests = [];
  final List<Map<String, String>> requestBodies = [];

  /// Per-path HTTP status. Anything absent answers 200. A qBittorrent older
  /// than 5.1 answers 404 for the endpoints that release introduced, which is
  /// what this exists to reproduce.
  final Map<String, int> statuses = {};

  void setJson(String path, dynamic body) {
    responses[path] = body;
    _registerContentType(path, isJson: true);
  }

  void setText(String path, String body) {
    responses[path] = body;
    _registerContentType(path, isJson: false);
  }

  final Map<String, bool> _jsonPaths = {};

  void _registerContentType(String path, {required bool isJson}) {
    _jsonPaths[path] = isJson;
  }

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);

    if (requestStream != null) {
      final bytes = await _collectBytes(requestStream);
      final text = utf8.decode(bytes);
      if (text.isNotEmpty) {
        requestBodies.add(_parseForm(text));
      } else {
        requestBodies.add({});
      }
    } else {
      requestBodies.add({});
    }

    if (exceptions.containsKey(options.path)) {
      throw exceptions[options.path]!;
    }

    final isJson = _jsonPaths[options.path] ?? false;
    final body = responses[options.path] ?? (isJson ? <String, dynamic>{} : '');
    final bytes = body is String
        ? utf8.encode(body)
        : Uint8List.fromList(utf8.encode(jsonEncode(body)));
    return ResponseBody.fromBytes(
      bytes,
      statuses[options.path] ?? 200,
      headers: {
        Headers.contentTypeHeader: [
          isJson ? 'application/json' : 'text/plain; charset=utf-8',
        ],
      },
    );
  }

  Future<Uint8List> _collectBytes(Stream<Uint8List> stream) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.toBytes();
  }

  Map<String, String> _parseForm(String text) {
    final out = <String, String>{};
    for (final pair in text.split('&')) {
      if (pair.isEmpty) continue;
      final eq = pair.indexOf('=');
      if (eq < 0) {
        out[Uri.decodeComponent(pair)] = '';
      } else {
        out[Uri.decodeComponent(pair.substring(0, eq))] = Uri.decodeComponent(
          pair.substring(eq + 1),
        );
      }
    }
    return out;
  }
}

QbittorrentService _service(_StubAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080'));
  dio.httpClientAdapter = adapter;
  final client = QbittorrentClient(
    url: 'http://localhost:8080',
    username: 'admin',
    password: 'adminadmin',
    dio: dio,
  );
  return QbittorrentService(client);
}

Map<String, dynamic> _torrentJson({
  String hash = 'aaa',
  String state = 'downloading',
}) => {
  'hash': hash,
  'name': 'A',
  'size': 100,
  'progress': 0.5,
  'state': state,
  'dlspeed': 1024,
  'upspeed': 0,
  'eta': 60,
  'category': '',
  'tracker': '',
  'tags': <String>[],
  'ratio': 1.0,
  'added_on': 0,
  'completed': 0,
  'num_leechs': 0,
  'num_seeds': 0,
};

void main() {
  group('QbittorrentService', () {
    test('mainData reads sync/maindata from the start', () async {
      final adapter = _StubAdapter()
        ..setJson('/api/v2/sync/maindata', {
          'rid': 1,
          'full_update': true,
          'torrents': {
            'aaa': {..._torrentJson()}..remove('hash'),
          },
          'server_state': {'dl_info_speed': 1024, 'use_alt_speed_limits': true},
        });
      final service = _service(adapter);

      final data = await service.mainData();
      expect(data.torrents.single.hash, 'aaa');
      expect(data.torrents.single.parsedState, TorrentState.downloading);
      expect(data.transfer.dlSpeed, 1024);
      expect(data.transfer.altSpeedEnabled, isTrue);
      expect(adapter.requests.last.path, '/api/v2/sync/maindata');
      expect(adapter.requests.last.queryParameters['rid'], 0);
    });

    test('pauseTorrents joins hashes with pipe and POSTs', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/stop', '');
      final service = _service(adapter);

      await service.pauseTorrents(['a', 'b', 'c']);
      final req = adapter.requests.last;
      expect(req.path, '/api/v2/torrents/stop');
      expect(req.method, 'POST');
      expect(adapter.requestBodies.last, {'hashes': 'a|b|c'});
    });

    test('resumeTorrents sends POST with hashes', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/start', '');
      final service = _service(adapter);

      await service.resumeTorrents(['x']);
      expect(adapter.requests.last.path, '/api/v2/torrents/start');
      expect(adapter.requestBodies.last, {'hashes': 'x'});
    });

    // `/torrents/start` and `/torrents/stop` arrived with qBittorrent 5.1's
    // pause-to-stop rename. A 4.x or 5.0 server has never heard of them and
    // answers 404, so the pause and resume buttons are controls that fail on
    // every install older than 5.1: the one failure mode this app is not
    // allowed to ship. The legacy spelling is the fallback, not the default:
    // `/pause` and `/resume` are deprecated from 5.1 on and will go.
    test('pauseTorrents falls back to /pause when /stop is unknown', () async {
      final adapter = _StubAdapter()
        ..setText('/api/v2/torrents/stop', '')
        ..setText('/api/v2/torrents/pause', '')
        ..statuses['/api/v2/torrents/stop'] = 404;
      final service = _service(adapter);

      await service.pauseTorrents(['a', 'b']);

      expect(
        adapter.requests.map((r) => r.path),
        containsAllInOrder(['/api/v2/torrents/stop', '/api/v2/torrents/pause']),
      );
      expect(adapter.requestBodies.last, {'hashes': 'a|b'});
    });

    test(
      'resumeTorrents falls back to /resume when /start is unknown',
      () async {
        final adapter = _StubAdapter()
          ..setText('/api/v2/torrents/start', '')
          ..setText('/api/v2/torrents/resume', '')
          ..statuses['/api/v2/torrents/start'] = 404;
        final service = _service(adapter);

        await service.resumeTorrents(['x']);

        expect(
          adapter.requests.map((r) => r.path),
          containsAllInOrder([
            '/api/v2/torrents/start',
            '/api/v2/torrents/resume',
          ]),
        );
        expect(adapter.requestBodies.last, {'hashes': 'x'});
      },
    );

    test('deleteTorrents sends deleteFiles as string true/false', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/delete', '');
      final service = _service(adapter);

      await service.deleteTorrents(['a'], deleteFiles: true);
      expect(adapter.requestBodies.last['hashes'], 'a');
      expect(adapter.requestBodies.last['deleteFiles'], 'true');

      await service.deleteTorrents(['b'], deleteFiles: false);
      expect(adapter.requestBodies.last['deleteFiles'], 'false');
    });

    test('addTorrentUrl sends urls, category and savepath', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/add', '');
      final service = _service(adapter);

      await service.addTorrentUrl(
        'magnet:?xt=urn:btih:abc',
        category: 'linux',
        savePath: '/downloads',
      );
      final body = adapter.requestBodies.last;
      expect(body['urls'], 'magnet:?xt=urn:btih:abc');
      expect(body['category'], 'linux');
      expect(body['savepath'], '/downloads');
    });

    test('addTorrentUrl omits empty optional fields', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/add', '');
      final service = _service(adapter);

      await service.addTorrentUrl('magnet:?xt=urn:btih:abc');
      expect(adapter.requestBodies.last, {'urls': 'magnet:?xt=urn:btih:abc'});
    });

    test('setCategory sends hashes and category', () async {
      final adapter = _StubAdapter()
        ..setText('/api/v2/torrents/setCategory', '');
      final service = _service(adapter);

      await service.setCategory(['a', 'b'], 'linux');
      expect(adapter.requestBodies.last, {
        'hashes': 'a|b',
        'category': 'linux',
      });
    });

    test('addTags and removeTags join tags with comma', () async {
      final adapter = _StubAdapter()
        ..setText('/api/v2/torrents/addTags', '')
        ..setText('/api/v2/torrents/removeTags', '');
      final service = _service(adapter);

      await service.addTags(['h1'], ['a', 'b']);
      expect(adapter.requestBodies.last, {'hashes': 'h1', 'tags': 'a,b'});

      await service.removeTags(['h2'], ['a']);
      expect(adapter.requestBodies.last, {'hashes': 'h2', 'tags': 'a'});
    });

    test('setDownloadLimit and setUploadLimit send limit in bytes', () async {
      final adapter = _StubAdapter()
        ..setText('/api/v2/torrents/setDownloadLimit', '')
        ..setText('/api/v2/torrents/setUploadLimit', '');
      final service = _service(adapter);

      await service.setDownloadLimit(['h'], 1024);
      expect(adapter.requestBodies.last, {'hashes': 'h', 'limit': '1024'});

      await service.setUploadLimit(['h'], 2048);
      expect(adapter.requestBodies.last, {'hashes': 'h', 'limit': '2048'});
    });

    test(
      'the session limits post to the transfer endpoints, in bytes',
      () async {
        // The two endpoints `/transfer/info`'s `dl_rate_limit` / `up_rate_limit`
        // are written back through, with the same unit and the same `0` for *no
        // limit* (`qbittorrentGlobalLimitLabel`).
        final adapter = _StubAdapter()
          ..setText('/api/v2/transfer/setDownloadLimit', '')
          ..setText('/api/v2/transfer/setUploadLimit', '');
        final service = _service(adapter);

        await service.setGlobalDownloadLimit(2 * 1024 * 1024);
        expect(adapter.requests.last.path, '/api/v2/transfer/setDownloadLimit');
        expect(adapter.requestBodies.last, {'limit': '${2 * 1024 * 1024}'});

        await service.setGlobalUploadLimit(0);
        expect(adapter.requests.last.path, '/api/v2/transfer/setUploadLimit');
        expect(adapter.requestBodies.last, {'limit': '0'});
      },
    );

    test('setForceStart posts value as true/false string', () async {
      final adapter = _StubAdapter()
        ..setText('/api/v2/torrents/setForceStart', '');
      final service = _service(adapter);

      await service.setForceStart(['h'], true);
      expect(adapter.requestBodies.last, {'hashes': 'h', 'value': 'true'});

      await service.setForceStart(['h'], false);
      expect(adapter.requestBodies.last, {'hashes': 'h', 'value': 'false'});
    });

    test('toggleAlternativeSpeedLimits posts to toggle endpoint', () async {
      final adapter = _StubAdapter()
        ..setText('/api/v2/transfer/toggleSpeedLimitsMode', '');
      final service = _service(adapter);

      await service.toggleAlternativeSpeedLimits();
      final req = adapter.requests.last;
      expect(req.path, '/api/v2/transfer/toggleSpeedLimitsMode');
      expect(req.method, 'POST');
    });

    test('getTorrentFiles parses array payload', () async {
      final adapter = _StubAdapter()
        ..setJson('/api/v2/torrents/files', [
          {
            'index': 0,
            'name': 'a.iso',
            'size': 10,
            'progress': 0.5,
            'priority': 1,
          },
        ]);
      final service = _service(adapter);

      final files = await service.getTorrentFiles('h');
      expect(files, hasLength(1));
      expect(files.first.name, 'a.iso');
      expect(adapter.requests.last.queryParameters, {'hash': 'h'});
    });

    test('getTorrentTrackers parses array payload', () async {
      final adapter = _StubAdapter()
        ..setJson('/api/v2/torrents/trackers', [
          {
            'url': 'udp://tracker',
            'status': 2,
            'tier': 0,
            'num_peers': 5,
            'num_seeds': 2,
            'num_leeches': 1,
            'num_downloaded': 10,
            'msg': 'ok',
          },
        ]);
      final service = _service(adapter);

      final trackers = await service.getTorrentTrackers('h');
      expect(trackers, hasLength(1));
      expect(trackers.first.status, 2);
      expect(trackers.first.numSeeds, 2);
    });

    test(
      'getTorrentProperties parses object payload and sends hash query param',
      () async {
        final adapter = _StubAdapter()
          ..setJson('/api/v2/torrents/properties', {
            'save_path': '/downloads/Ubuntu',
            'creation_date': 1700000000,
            'piece_size': 32768,
            'comment': 'ubuntu-24.04',
            'total_wasted': 0,
            'total_uploaded': 1048576,
            'total_uploaded_session': 0,
            'total_downloaded': 2097152,
            'total_downloaded_session': 0,
            'up_limit': -1,
            'dl_limit': 1024,
            'time_elapsed': 7200,
            'seeding_time': 600,
            'nb_connections': 5,
            'nb_connections_limit': 100,
            'share_ratio': 1.5,
            'addition_date': 1700000000,
            'completion_date': 1700001000,
            'created_by': 'qBittorrent v4.6.0',
            'dl_speed_avg': 1024,
            'dl_speed': 2048,
            'eta': 3600,
            'last_seen': 1700005000,
            'peers': 5,
            'peers_total': 10,
            'pieces_have': 32,
            'pieces_num': 64,
            'reannounce': 30,
            'seeds': 7,
            'seeds_total': 15,
            'total_size': 2147483648,
            'up_speed_avg': 512,
            'up_speed': 256,
            'is_private': 1,
          });
        final service = _service(adapter);

        final props = await service.getTorrentProperties('abc');

        expect(adapter.requests.last.path, '/api/v2/torrents/properties');
        expect(adapter.requests.last.queryParameters, {'hash': 'abc'});
        expect(props.savePath, '/downloads/Ubuntu');
        expect(props.timeElapsed, 7200);
        expect(props.seedingTime, 600);
        expect(props.totalSize, 2147483648);
        expect(props.shareRatio, 1.5);
        expect(props.dlLimit, 1024);
        expect(props.upLimit, -1);
        expect(props.isPrivate, isTrue);
      },
    );

    test('getTorrentProperties propagates transport errors', () async {
      // The family provider needs AsyncValue.error to fire on /properties
      // failures (older qB versions return 404, network drops, etc.) so the
      // UI's _PropRow can render "—" per cell. The service must NOT swallow
      // the error here.
      final adapter = _StubAdapter()
        ..exceptions['/api/v2/torrents/properties'] = Exception('boom');
      final service = _service(adapter);

      expect(
        () => service.getTorrentProperties('abc'),
        throwsA(isA<Exception>()),
      );
    });

    test(
      'addTorrentFiles sends multipart with each file and optional fields',
      () async {
        final adapter = _StubAdapter()..setText('/api/v2/torrents/add', '');
        final service = _service(adapter);

        final f1 = MultipartFile.fromBytes([1, 2, 3], filename: 'a.torrent');
        final f2 = MultipartFile.fromBytes([4, 5, 6], filename: 'b.torrent');
        await service.addTorrentFiles(
          [f1, f2],
          category: 'movies',
          savePath: '/dl',
        );

        final req = adapter.requests.last;
        expect(req.path, '/api/v2/torrents/add');
        expect(req.method, 'POST');
        expect(
          req.headers[Headers.contentTypeHeader],
          contains(Headers.multipartFormDataContentType.toString()),
        );
        // The body bytes won't roundtrip cleanly through `_StubAdapter` for
        // multipart (it tries to URL-decode them). Just confirm the request
        // hit the right endpoint with multipart content type.
      },
    );

    test('addTorrentFiles omits empty optional fields', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/add', '');
      final service = _service(adapter);

      await service.addTorrentFiles([
        MultipartFile.fromBytes([1], filename: 'a.torrent'),
      ]);
      expect(adapter.requests.last.path, '/api/v2/torrents/add');
    });

    test('filePrio sends hash, file indexes and priority', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/filePrio', '');
      final service = _service(adapter);

      await service.filePrio(hash: 'h1', fileIndexes: [0, 2, 4], priority: 6);
      final body = adapter.requestBodies.last;
      expect(body['hash'], 'h1');
      expect(body['id'], '0|2|4');
      expect(body['priority'], '6');
    });

    test('recheck posts single hash', () async {
      final adapter = _StubAdapter()..setText('/api/v2/torrents/recheck', '');
      final service = _service(adapter);

      await service.recheck('h1');
      expect(adapter.requests.last.path, '/api/v2/torrents/recheck');
      expect(adapter.requestBodies.last, {'hashes': 'h1'});
    });

    test(
      'getPreferences reads the document and keeps only its ten fields',
      () async {
        final adapter = _StubAdapter()
          ..setJson('/api/v2/app/preferences', {
            'queueing_enabled': true,
            'max_active_downloads': 5,
            'max_ratio': 1.5,
            'max_ratio_act': 0,
            'encryption': 1,
            // The document's secrets: they never reach the model.
            'proxy_password': 'proxy-secret',
            'web_ui_username': 'admin',
            'save_path': '/mnt/tank/downloads',
          });
        final service = _service(adapter);

        final prefs = await service.getPreferences();

        expect(adapter.requests.last.path, '/api/v2/app/preferences');
        expect(prefs.queueingEnabled, isTrue);
        expect(prefs.maxActiveDownloads, 5);
        expect(prefs.maxRatio, 1.5);
        expect(prefs.maxRatioAct, QbittorrentRatioAction.pause);
        expect(prefs.encryption, QbittorrentEncryption.forceOn);
      },
    );

    test('setPreferences sends one json field with only the changed keys, '
        'numbers and booleans unquoted', () async {
      // WebUI API, *Set application preferences*: "A json object with key-value
      // pairs of the settings you want to change and their new values", and
      // "no need to pass all possible preferences' token:value pairs".
      final adapter = _StubAdapter()..setText('/api/v2/app/setPreferences', '');
      final service = _service(adapter);

      await service.setPreferences({
        'max_active_downloads': 8,
        'queueing_enabled': false,
        'encryption': 2,
      });

      expect(adapter.requests.last.path, '/api/v2/app/setPreferences');
      // One form field, exactly.
      expect(adapter.requestBodies.last.keys, ['json']);
      final sent =
          jsonDecode(adapter.requestBodies.last['json']!)
              as Map<String, dynamic>;
      expect(sent, {
        'max_active_downloads': 8,
        'queueing_enabled': false,
        'encryption': 2,
      });
      // Unquoted in the JSON itself, as the wiki's third note requires.
      expect(
        adapter.requestBodies.last['json'],
        contains('"queueing_enabled":false'),
      );
      expect(adapter.requestBodies.last['json'], isNot(contains('"8"')));
    });

    test('an empty preference write sends nothing at all', () async {
      final adapter = _StubAdapter()..setText('/api/v2/app/setPreferences', '');
      final service = _service(adapter);

      await service.setPreferences(const {});

      expect(adapter.requests, isEmpty);
    });

    test('the four queue moves post to the endpoints the wiki names', () async {
      // WebUI API 5.0, *Increase/Decrease/Maximal/Minimal torrent priority*:
      // `/api/v2/torrents/<name>` with `hashes`, pipes between them.
      final adapter = _StubAdapter()
        ..setText('/api/v2/torrents/increasePrio', '')
        ..setText('/api/v2/torrents/decreasePrio', '')
        ..setText('/api/v2/torrents/topPrio', '')
        ..setText('/api/v2/torrents/bottomPrio', '');
      final service = _service(adapter);

      for (final move in QbittorrentQueueMove.values) {
        await service.moveInQueue(['h1', 'h2'], move);
        expect(
          adapter.requests.last.path,
          '/api/v2/torrents/${move.endpoint}',
          reason: move.name,
        );
        expect(adapter.requestBodies.last, {'hashes': 'h1|h2'});
      }
    });

    test('reannounce joins hashes with pipe', () async {
      final adapter = _StubAdapter()
        ..setText('/api/v2/torrents/reannounce', '');
      final service = _service(adapter);

      await service.reannounce(['a', 'b']);
      expect(adapter.requests.last.path, '/api/v2/torrents/reannounce');
      expect(adapter.requestBodies.last, {'hashes': 'a|b'});
    });

    test(
      'getRssFeeds requests the documented tree with article data',
      () async {
        final adapter = _StubAdapter()
          ..setJson('/api/v2/rss/items', {
            'Linux': {
              'Ubuntu': {
                'url': 'https://example.test/ubuntu.xml',
                'title': 'Ubuntu releases',
                'isLoading': false,
                'hasError': false,
                'articles': {
                  'one': {'isRead': false},
                  'two': {'isRead': true},
                },
              },
            },
          });

        final feeds = await _service(adapter).getRssFeeds();

        expect(adapter.requests.last.path, '/api/v2/rss/items');
        expect(adapter.requests.last.queryParameters['withData'], isTrue);
        expect(feeds, hasLength(1));
        expect(feeds.single.path, r'Linux\Ubuntu');
        expect(feeds.single.displayName, 'Ubuntu releases');
        expect(feeds.single.unreadCount, 1);
      },
    );

    test('getRssRules preserves disabled rules and affected feeds', () async {
      final adapter = _StubAdapter()
        ..setJson('/api/v2/rss/rules', {
          'Linux ISOs': {
            'enabled': false,
            'mustContain': 'ubuntu',
            'affectedFeeds': [r'Linux\Ubuntu'],
            'assignedCategory': 'software',
          },
        });

      final rules = await _service(adapter).getRssRules();

      expect(adapter.requests.last.path, '/api/v2/rss/rules');
      expect(rules.single.name, 'Linux ISOs');
      expect(rules.single.enabled, isFalse);
      expect(rules.single.affectedFeeds, [r'Linux\Ubuntu']);
      expect(rules.single.assignedCategory, 'software');
    });
  });
}
