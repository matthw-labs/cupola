@Tags(['e2e'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../test_helpers/testlab_host.dart';

/// The release search through Prowlarr, and a grab that really downloads.
///
/// The app's search sheet is exercised by the journey; this test proves the
/// chain underneath it: Radarr asks its Prowlarr-synced Torznab indexer, the
/// catalogue comes back with the rejections, the accepted row is grabbed, the
/// app's qBittorrent fetches it from the local seeder, and Radarr's history
/// carries the result.
///
/// It starts from `golden` by itself: its setup resets the lab to that
/// snapshot through the lab's control API, as the queue journeys reset to
/// `golden`. A grab that an earlier run left in Radarr's history cannot
/// change the result this way, and the suite leaves the lab on `golden`.
/// Run it on its own, not beside the journeys.
///
/// Secrets come from the lab's credentials file and Radarr's own configuration,
/// both in the lab's state directory: `CUPOLA_TESTLAB_CREDENTIALS_FILE` names
/// the file. qBittorrent is read on its direct port with the Host its WebUI
/// expects (see docker-compose.testlab.yml).
void main() {
  final credentials = _credentials();

  setUpAll(() async {
    // The snapshot brings the containers back as they were taken, so the
    // indexer and the client start from a known state.
    await _labCommand(credentials, 'reset', 'golden');
    // The snapshot itself holds two things this test must not start with: the
    // torrent of an earlier grab in qBittorrent (Radarr would read its second
    // add as a failure) and a file for the movie that meets the cutoff (Radarr
    // would reject every release). Both are taken out here, not assumed away.
    await _removeMovieFile(credentials);
    await _dropTorrent(credentials, _torrentName);
    for (var attempt = 0; attempt < 60; attempt++) {
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(_qbitDirect));
        request.headers.set(HttpHeaders.hostHeader, _qbitHost);
        final response = await request.close();
        await response.drain<void>();
        if (response.statusCode == 200) break;
      } on SocketException {
        // still starting
      } on HttpException {
        // still starting
      } finally {
        client.close(force: true);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  });

  // The media servers forgot the movie while its file was away, and with it
  // who watched it: the tests after this one get the snapshot back.
  tearDownAll(() => _labCommand(credentials, 'reset', 'golden'));

  test('the indexer returns the catalogue, and a grab completes', () async {
    final movie = await _radarr(credentials, '/movie?tmdbId=10378');
    final id = movie.first['id'] as int;
    final releases = (await _radarr(
      credentials,
      '/release?movieId=$id',
    )).cast<Map>();
    expect(releases.length, greaterThanOrEqualTo(20));
    final italian = releases.where(
      (release) => release['title'].toString().contains('.ITA.'),
    );
    expect(italian, isNotEmpty);
    // Radarr's own words, which change between its releases.
    expect(
      italian.first['rejections'],
      contains(contains('is wanted, but found Italian')),
    );

    final accepted = releases.firstWhere(
      (release) =>
          release['title'] ==
              'Big.Buck.Bunny.2008.1080p.WEB-DL.DDP5.1.H.264-CUPOLA' &&
          release['rejected'] == false,
    );
    await _radarr(
      credentials,
      '/release',
      method: 'POST',
      payload: {'guid': accepted['guid'], 'indexerId': accepted['indexerId']},
    );
    // The tracker keeps peers in memory: the seeder announces first, then
    // the app's client asks again and receives it.
    await _reannounce(credentials, _seederDirect, _seederHost);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _reannounce(credentials, _qbitDirect, _qbitHost);

    final deadline = DateTime.now().add(const Duration(minutes: 3));
    var completed = false;
    while (DateTime.now().isBefore(deadline)) {
      final torrents = await _torrents(credentials);
      final torrent = torrents.where(
        (item) =>
            item['name'] ==
            'The.Great.Bunny.2008.1080p.WEB-DL.DDP5.1.H.264-CUPOLA',
      );
      if (torrent.isNotEmpty && (torrent.first['progress'] as num) >= 1) {
        completed = true;
      }
      if (completed) break;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    expect(
      completed,
      isTrue,
      reason: 'qBittorrent never finished the download',
    );

    // This grab's own record: the snapshot holds one of the same torrent, for
    // another release. What Radarr does with the file is not asked, because the
    // torrent's name is not the movie's and Radarr already knows its hash.
    final historyPage = await _radarr(
      credentials,
      '/history?page=1&pageSize=20',
    );
    final history = ((historyPage.first as Map)['records'] as List).cast<Map>();
    expect(
      history.any(
        (item) =>
            item['eventType'] == 'grabbed' &&
            item['sourceTitle'] == accepted['title'],
      ),
      isTrue,
      reason: 'Radarr recorded no grab of ${accepted['title']}',
    );
  }, timeout: const Timeout(Duration(minutes: 6)));
}

/// The app's qBittorrent, read directly: the WebUI's own port is 8080, the
/// lab publishes the container on 18080, and the Host must say 8080.
const _qbitDirect = 'http://$labHost:18080';
const _qbitHost = '$labHost:8080';

/// The seeder's WebUI, on its published port.
const _seederDirect = 'http://$labHost:8081';
const _seederHost = '$labHost:8081';

/// The lab's credentials file, named by `CUPOLA_TESTLAB_CREDENTIALS_FILE`.
Map<String, String> _credentials() {
  final path = Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE'];
  if (path == null || path.isEmpty) {
    fail(
      'CUPOLA_TESTLAB_CREDENTIALS_FILE is not set: point it at the lab state',
    );
  }
  final file = File(path);
  if (!file.existsSync()) fail('the lab credentials file is missing: $path');
  final values = <String, String>{};
  for (final line in file.readAsLinesSync()) {
    if (line.isEmpty || line.startsWith('#') || !line.contains('=')) {
      continue;
    }
    final separator = line.indexOf('=');
    values[line.substring(0, separator)] = line.substring(separator + 1);
  }
  return values;
}

/// Radarr's API key, from the configuration the lab keeps in its state.
String _radarrKey(Map<String, String> credentials) {
  final path =
      credentials['CUPOLA_TESTLAB_CREDENTIALS_FILE'] ??
      Platform.environment['CUPOLA_TESTLAB_CREDENTIALS_FILE']!;
  final config = File('${File(path).parent.path}/radarr/config.xml');
  final match = RegExp(
    r'<ApiKey>([^<]+)</ApiKey>',
  ).firstMatch(config.readAsStringSync());
  if (match == null) fail('Radarr keeps no API key in ${config.path}');
  return match.group(1)!;
}

Future<List<dynamic>> _radarr(
  Map<String, String> credentials,
  String path, {
  String method = 'GET',
  Object? payload,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(
      method,
      Uri.parse('http://$labHost:7878/api/v3$path'),
    );
    request.headers.set('X-Api-Key', _radarrKey(credentials));
    request.headers.contentType = ContentType.json;
    if (payload != null) {
      final bytes = utf8.encode(jsonEncode(payload));
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      fail('Radarr $method $path answered ${response.statusCode}: $body');
    }
    if (body.isEmpty) return const [];
    final value = jsonDecode(body);
    return value is List ? value : [value];
  } finally {
    client.close(force: true);
  }
}

/// Signs in to the WebUI at [base] (answering to [host]) and returns the SID
/// cookie, or fails with the status the sign-in got.
Future<String> _signIn(
  HttpClient client,
  Map<String, String> credentials,
  String base,
  String host,
) async {
  final login = await client.postUrl(Uri.parse('$base/api/v2/auth/login'));
  login.headers.set(HttpHeaders.hostHeader, host);
  login.headers.set('Referer', 'http://$host');
  login.headers.set('Origin', 'http://$host');
  login.headers.contentType = ContentType(
    'application',
    'x-www-form-urlencoded',
  );
  final bytes = utf8.encode(
    Uri(
      queryParameters: {
        'username': credentials['CUPOLA_TESTLAB_QBITTORRENT_USERNAME'] ?? '',
        'password': credentials['CUPOLA_TESTLAB_QBITTORRENT_PASSWORD'] ?? '',
      },
    ).query,
  );
  login.contentLength = bytes.length;
  login.add(bytes);
  final response = await login.close();
  final answer = await response.transform(utf8.decoder).join();
  // `200 Ok.` until 5.1, and a 204 with no words after it.
  final signedIn =
      response.statusCode == HttpStatus.noContent ||
      (response.statusCode == HttpStatus.ok && answer.trim() == 'Ok.');
  if (!signedIn) {
    fail('qBittorrent at $base refused the sign-in: ${response.statusCode}');
  }
  return response.cookies
      .map((cookie) => '${cookie.name}=${cookie.value}')
      .join('; ');
}

Future<void> _reannounce(
  Map<String, String> credentials,
  String base,
  String host,
) async {
  final client = HttpClient();
  try {
    final cookie = await _signIn(client, credentials, base, host);
    final info = await client.getUrl(Uri.parse('$base/api/v2/torrents/info'));
    info.headers.set(HttpHeaders.hostHeader, host);
    info.headers.set('Cookie', cookie);
    final infoResponse = await info.close();
    final torrents =
        jsonDecode(await infoResponse.transform(utf8.decoder).join()) as List;
    final hashes = torrents
        .whereType<Map>()
        .map((torrent) => torrent['hash'])
        .whereType<String>()
        .join('|');
    if (hashes.isEmpty) return;
    final call = await client.postUrl(
      Uri.parse('$base/api/v2/torrents/reannounce'),
    );
    call.headers.set(HttpHeaders.hostHeader, host);
    call.headers.contentType = ContentType(
      'application',
      'x-www-form-urlencoded',
    );
    call.headers.set('Cookie', cookie);
    final form = utf8.encode('hashes=$hashes');
    call.contentLength = form.length;
    call.add(form);
    final answer = await call.close();
    await answer.drain<void>();
  } finally {
    client.close(force: true);
  }
}

Future<List<Map>> _torrents(Map<String, String> credentials) async {
  final client = HttpClient();
  try {
    final cookie = await _signIn(client, credentials, _qbitDirect, _qbitHost);
    final request = await client.getUrl(
      Uri.parse('$_qbitDirect/api/v2/torrents/info'),
    );
    request.headers.set(HttpHeaders.hostHeader, _qbitHost);
    request.headers.set('Cookie', cookie);
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    final value = jsonDecode(body);
    return (value as List).cast<Map>();
  } finally {
    client.close(force: true);
  }
}

/// One command of the lab's control API, as the journeys send it: the lab's
/// own `testlab.py` runs it, on the lab's checkout.
Future<void> _labCommand(
  Map<String, String> credentials,
  String command,
  String argument,
) async {
  final url = credentials['CUPOLA_TESTLAB_CONTROL_URL'];
  final token = credentials['CUPOLA_TESTLAB_CONTROL_TOKEN'];
  if (url == null || token == null) {
    fail('the lab control API is missing from the credentials file');
  }
  final client = HttpClient();
  try {
    final request = await client.postUrl(Uri.parse('$url/command'));
    request.headers.set('Authorization', 'Bearer $token');
    // A shared lab asks who is changing it.
    final lease = Platform.environment['CUPOLA_TESTLAB_LEASE'] ?? '';
    if (lease.isNotEmpty) request.headers.set('X-Testlab-Lease', lease);
    request.headers.contentType = ContentType.json;
    final payload = utf8.encode(
      jsonEncode({
        'command': command,
        'arguments': [argument],
      }),
    );
    request.contentLength = payload.length;
    request.add(payload);
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      fail(
        'the lab refused "$command $argument" with ${response.statusCode}: $body',
      );
    }
  } finally {
    client.close(force: true);
  }
}

const _torrentName = 'The.Great.Bunny.2008.1080p.WEB-DL.DDP5.1.H.264-CUPOLA';

/// Takes the movie's file out of Radarr, so its cutoff does not reject the
/// release the test grabs.
Future<void> _removeMovieFile(Map<String, String> credentials) async {
  final movie =
      (await _radarr(credentials, '/movie?tmdbId=10378')).first as Map;
  final file = movie['movieFile'];
  if (file is! Map) return;
  final client = HttpClient();
  try {
    final request = await client.deleteUrl(
      Uri.parse('http://$labHost:7878/api/v3/moviefile/${file['id']}'),
    );
    request.headers.set('X-Api-Key', _radarrKey(credentials));
    final response = await request.close();
    await response.drain<void>();
    if (response.statusCode != 200) {
      fail('Radarr kept the movie file: ${response.statusCode}');
    }
  } finally {
    client.close(force: true);
  }
}

/// Removes the test torrent, with its data, from qBittorrent.
Future<void> _dropTorrent(Map<String, String> credentials, String name) async {
  final client = HttpClient();
  try {
    final cookie = await _signIn(client, credentials, _qbitDirect, _qbitHost);
    final info = await client.getUrl(
      Uri.parse('$_qbitDirect/api/v2/torrents/info'),
    );
    info.headers.set(HttpHeaders.hostHeader, _qbitHost);
    info.headers.set('Cookie', cookie);
    final torrents =
        jsonDecode(await (await info.close()).transform(utf8.decoder).join())
            as List;
    final hashes = torrents
        .whereType<Map>()
        .where((torrent) => torrent['name'] == name)
        .map((torrent) => torrent['hash'])
        .whereType<String>()
        .join('|');
    if (hashes.isEmpty) return;
    final call = await client.postUrl(
      Uri.parse('$_qbitDirect/api/v2/torrents/delete'),
    );
    call.headers.set(HttpHeaders.hostHeader, _qbitHost);
    call.headers.set('Cookie', cookie);
    call.headers.contentType = ContentType(
      'application',
      'x-www-form-urlencoded',
    );
    final form = utf8.encode('hashes=$hashes&deleteFiles=true');
    call.contentLength = form.length;
    call.add(form);
    await (await call.close()).drain<void>();
  } finally {
    client.close(force: true);
  }
}
