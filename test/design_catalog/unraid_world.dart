import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:cupola/features/services/domain/service_summary.dart';
import 'package:cupola/features/services/presentation/services_provider.dart';
import 'package:cupola/features/unraid/data/unraid_client.dart';
import 'package:cupola/features/unraid/presentation/unraid_overview_provider.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';

import 'catalog.dart';

/// What the Unraid API answers about one of its documents, in a scene.
enum UnraidCatalogAnswer {
  /// The document answers.
  answers,

  /// The resolver failed on the server: 200 with an `errors` entry, as a
  /// stopped Docker service or a failed CPU read answers.
  fails,

  /// The API does not know the field: 400 `GRAPHQL_VALIDATION_FAILED`, as an
  /// API older than the field answers.
  unknown,

  /// Still on its way: the request never completes while the sheet is drawn.
  pending,
}

/// An Unraid server as its GraphQL API answers, at the HTTP level.
///
/// The client the app ships talks to it through Dio, so a scene draws what the
/// app draws against that server, failures included: Apollo answers a field
/// the schema does not have with **400** and `GRAPHQL_VALIDATION_FAILED`, and
/// a resolver that throws with 200 and an `errors` entry. The schema is the
/// one Unraid 7.3.5 serves (API 4.37.11): `docker { containers }` and
/// `metrics`, no `dockerContainers`.
class UnraidCatalogApi implements HttpClientAdapter {
  UnraidCatalogApi({
    this.docker = UnraidCatalogAnswer.answers,
    this.metrics = UnraidCatalogAnswer.answers,
    Map<String, Object?> extra = const {},
  }) : _extra = extra;

  final UnraidCatalogAnswer docker;
  final UnraidCatalogAnswer metrics;

  /// Documents this one scene answers differently from [world]: a flagged disk,
  /// a running check, a notification. Keyed by the document's first field.
  final Map<String, Object?> _extra;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final body = options.data;
    final document = body is Map ? '${body['query']}' : '';
    final root = _rootField(document);
    final answer = switch (root) {
      'docker' => docker,
      'metrics' => metrics,
      'info' ||
      'array' ||
      'disk' ||
      'vms' ||
      'shares' ||
      'services' ||
      'vars' ||
      'notifications' ||
      'me' => UnraidCatalogAnswer.answers,
      _ => UnraidCatalogAnswer.unknown,
    };
    return switch (answer) {
      UnraidCatalogAnswer.pending => Completer<ResponseBody>().future,
      UnraidCatalogAnswer.unknown => Future.value(
        _json(400, {
          'errors': [
            {
              'message': 'Cannot query field "$root" on type "Query".',
              'extensions': {'code': 'GRAPHQL_VALIDATION_FAILED'},
            },
          ],
        }),
      ),
      UnraidCatalogAnswer.fails => Future.value(
        _json(200, {
          'data': {root: null},
          'errors': [
            {
              'message': root == 'docker'
                  ? 'connect ENOENT /var/run/docker.sock'
                  : 'Failed to read system metrics',
              'path': [root],
              'extensions': {'code': 'INTERNAL_SERVER_ERROR'},
            },
          ],
        }),
      ),
      UnraidCatalogAnswer.answers => Future.value(
        _json(200, {
          'data': {root: _answerFor(root, body)},
        }),
      ),
    };
  }

  /// What [root] answers, for the scene's own world if it named one.
  Object? _answerFor(String root, Object? body) {
    // The notifications document is the one whose answer depends on its
    // variables: the Archived pill asks the same query with another filter. A
    // scene that names a `notifications` world gives it both lists.
    if (root == 'notifications') {
      final override = _extra['notifications'];
      if (override is Map) {
        return {
          'overview': override['overview'],
          'list': _archived(body) ? override['archive'] : override['unread'],
        };
      }
      return _notificationsFor(body);
    }
    if (_extra.containsKey(root)) return _extra[root];
    return _world[root];
  }

  @override
  void close({bool force = false}) {}
}

/// Whether [body] asks for the archived list.
bool _archived(Object? body) {
  final variables = body is Map ? body['variables'] : null;
  final filter = variables is Map ? variables['filter'] : null;
  return filter is Map && '${filter['type']}' == 'ARCHIVE';
}

/// The default notifications world: nothing unread, nothing archived. A scene
/// that wants a row names its own under `extra:`.
Map<String, Object?> _notificationsFor(Object? body) {
  return {
    'overview': {
      'unread': {'info': 0, 'warning': 0, 'alert': 0, 'total': 0},
      'archive': {'info': 0, 'warning': 0, 'alert': 0, 'total': 0},
    },
    'list': _archived(body) ? archivedNotifications : const <Object?>[],
  };
}

/// The archived notices the default world keeps: one, so the Archived pill has
/// a row in a scene that names no world of its own.
List<Map<String, Object?>> get archivedNotifications => [
  {
    'id': 'notification:archived',
    'title': 'Parity check finished',
    'subject': 'Parity check finished',
    'description': 'No errors found.',
    'importance': 'INFO',
    'type': 'ARCHIVE',
    'timestamp': catalogNow
        .subtract(const Duration(days: 3))
        .toUtc()
        .toIso8601String(),
  },
];

/// The first field under the operation: `info` in `query { info { … } }`.
String _rootField(String document) {
  final open = document.indexOf('{');
  if (open < 0) return '';
  final match = RegExp(r'[A-Za-z_]\w*').firstMatch(document.substring(open));
  return match?.group(0) ?? '';
}

ResponseBody _json(int status, Map<String, Object?> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

/// A tower with fifteen drives, up for thirteen days: the server in the issue
/// that asked for this page.
Map<String, Object?> get _world => {
  // The key the catalog's tower was issued: an admin's, so the tabs draw their
  // controls live and no capability banner stands over the page.
  'me': {
    'roles': ['ADMIN'],
    'permissions': <Object?>[],
  },
  'info': {
    'os': {
      'distro': 'Unraid',
      'release': '7.3.5',
      'uptime': catalogNow
          .subtract(const Duration(days: 13, hours: 4))
          .toUtc()
          .toIso8601String(),
    },
  },
  'array': {
    'state': 'STARTED',
    'capacity': {
      'kilobytes': {
        'free': '61000000000',
        'used': '115000000000',
        'total': '176000000000',
      },
    },
    'parities': [
      _slot('parity', 34, 0, device: 'sda'),
      _slot('parity2', 35, 1, device: 'sdb'),
    ],
    'disks': [
      for (final (index, temp) in const [
        33, 36, 35, null, 37, 34, 38, 36, 35, 39, 34, 33, //
      ].indexed)
        _slot(
          'disk${index + 1}',
          temp,
          index,
          device: 'sd${String.fromCharCode(99 + index)}',
          // One drive has logged unrecoverable errors: the clause the row
          // gained, in the tone it takes.
          errors: index == 3 ? 3 : 0,
        ),
    ],
    'caches': [_slot('cache', 41, 0, device: 'nvme0n1', size: 500107862016)],
  },
  'docker': {
    'containers': [
      _container('plex', 'RUNNING', 'Up 13 days'),
      _container('sonarr', 'RUNNING', 'Up 13 days'),
      _container('radarr', 'RUNNING', 'Up 13 days', update: true),
      _container('qbittorrent', 'RUNNING', 'Up 13 days (healthy)'),
      _container('seerr', 'RUNNING', 'Up 6 days'),
      _container('immich', 'RUNNING', 'Up 6 days'),
      _container('homeassistant', 'RUNNING', 'Up 2 days'),
      _container('tdarr', 'EXITED', 'Exited (0) 2 days ago', autoStart: false),
    ],
  },
  'vms': {
    'domains': [
      {'id': 'vm:home', 'name': 'Home Assistant', 'state': 'RUNNING'},
      {'id': 'vm:media', 'name': 'Media desktop', 'state': 'PAUSED'},
      {'id': 'vm:test', 'name': 'Windows 11', 'state': 'SHUTOFF'},
    ],
  },
  'shares': [
    {
      'id': 'share:media',
      'name': 'media',
      'used': '8000000000',
      'size': '12000000000',
      'free': '4000000000',
      'include': ['disk1', 'disk2', 'disk3'],
      'exclude': <Object?>[],
      'cache': false,
      'comment': 'Movies, series and music',
      'allocator': 'highwater',
      'splitLevel': 'auto',
      'floor': '0',
    },
    {
      'id': 'share:backups',
      'name': 'backups',
      'used': '200000000',
      'size': '1000000000',
      'free': '800000000',
      'include': <Object?>[],
      'exclude': ['disk2'],
      'cache': true,
      'comment': 'Nightly backups',
      'allocator': 'fill-up',
      'splitLevel': '2',
      'floor': '50GB',
    },
  ],
  'disk': {
    'id': 'disk:disk4',
    'device': '/dev/sdf',
    'type': 'HDD',
    'name': 'WDC WD40EFRX-68N32N0',
    'vendor': 'Western Digital',
    'size': 4000787030016,
    'serialNum': 'WD-WCC7K1234567',
    'interfaceType': 'SATA',
    'smartStatus': 'OK',
    'temperature': 39.0,
    'isSpinning': true,
  },
  'services': [
    {
      'id': 'service:smb',
      'name': 'SMB',
      'online': true,
      'uptime': {
        'timestamp': catalogNow
            .subtract(const Duration(days: 13))
            .toUtc()
            .toIso8601String(),
      },
      'version': '1.0',
    },
    {
      'id': 'service:nginx',
      'name': 'NGINX',
      'online': true,
      'uptime': {
        'timestamp': catalogNow
            .subtract(const Duration(days: 2))
            .toUtc()
            .toIso8601String(),
      },
      'version': '1.24.0',
    },
    {
      'id': 'service:docker',
      'name': 'Docker',
      'online': false,
      'uptime': null,
      'version': '27.0',
    },
  ],
  'vars': {
    'id': 'vars',
    'name': 'tower',
    'timeZone': 'Europe/Rome',
    'useNtp': true,
    'ntpServer1': 'pool.ntp.org',
    'ntpServer2': 'time.cloudflare.com',
    'port': 80,
    'portssl': 443,
    'useSsl': true,
    'useSsh': true,
    'portssh': 22,
    'useTelnet': false,
    'porttelnet': 23,
    'startArray': true,
  },
  'metrics': {
    'cpu': {'percentTotal': 12.4},
    'memory': {
      // `BigInt` crosses the wire as a number or a string, by server.
      'total': 68719476736,
      'available': '40407810048',
      'percentTotal': 41.2,
    },
  },
};

/// One array slot as the API answers it. [size] is in bytes for readability
/// and converted to the kilobytes the SDL types, because a fixture that puts
/// the wrong unit in is a fixture that hides a wrong conversion.
Map<String, Object?> _slot(
  String name,
  int? temp,
  int index, {
  required String device,
  int? errors,
  int size = 18 * 1024 * 1024 * 1024 * 1024,
}) => {
  'id': 'disk:$name',
  'name': name,
  'status': 'DISK_OK',
  'temp': temp,
  'device': device,
  'size': '${size ~/ 1024}',
  'fsSize': '${size ~/ 1024}',
  // Two thirds used, so the slot's page has a fraction to print.
  'fsUsed': '${size ~/ 1024 ~/ 3 * 2}',
  'fsFree': '${size ~/ 1024 ~/ 3}',
  'numErrors': ?errors,
  'type': 'DATA',
  'idx': index + 1,
};

Map<String, Object?> _container(
  String name,
  String state,
  String status, {
  bool autoStart = true,
  bool update = false,
}) => {
  'id': 'c0ffee:${name.hashCode.toUnsigned(32).toRadixString(16)}',
  'names': ['/$name'],
  'state': state,
  'status': status,
  'autoStart': autoStart,
  'isUpdateAvailable': update,
  'image': 'lscr.io/linuxserver/$name:latest',
  'sizeRootFs': 2147483648,
  'ports': [
    {'ip': '0.0.0.0', 'privatePort': 8080, 'publicPort': 8080, 'type': 'TCP'},
    {'ip': '0.0.0.0', 'privatePort': 8443, 'publicPort': 8443, 'type': 'TCP'},
  ],
};

/// The overrides an Unraid scene adds to a configured connection at
/// `tower.lan`: the app's own client over [api], a reachability probe that
/// has answered (the probe builds a client of its own, which would dial), and
/// no metrics poll.
List<Override> unraidCatalogOverrides(UnraidCatalogApi api) {
  final client = UnraidClient(
    url: 'http://tower.lan',
    apiKey: 'catalog',
    dio: Dio(BaseOptions(baseUrl: 'http://tower.lan'))..httpClientAdapter = api,
  );
  return [
    unraidClientProvider.overrideWithValue(client),
    unraidClientForProvider.overrideWith((ref, instanceId) => client),
    // The page reads the metrics again on a timer; a sheet draws one read.
    unraidMetricsPollProvider.overrideWith((ref) {}),
    // A running parity check would arm its own five-second poll; a sheet draws
    // one read of it too.
    unraidParityPollProvider.overrideWith((ref) {}),
    serviceSummaryProvider.overrideWith(
      (ref, service) async => ServiceSummary(
        service: service,
        status: ServiceSummaryStatus.online,
        host: 'tower.lan',
        version: '7.3.5',
      ),
    ),
  ];
}
