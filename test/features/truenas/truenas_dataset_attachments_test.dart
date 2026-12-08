import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/data/dataset_api.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/dataset.dart';

/// Answers each method from a map and records what was asked, so the API's
/// request is checked as well as its reading of the reply.
class _FakeWs extends TrueNasWsClient {
  _FakeWs(this.answers) : super(baseUrl: 'https://nas.test', apiKey: 'test');

  final Map<String, Object?> answers;
  final List<(String, List<dynamic>)> calls = [];

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    calls.add((method, params));
    final answer = answers[method];
    if (answer is Exception) throw answer;
    return answer;
  }
}

Object? _fixture(String name) =>
    jsonDecode(File('test/fixtures/truenas/$name').readAsStringSync());

void main() {
  group('pool.dataset.attachments parsing (same shape on 25.04 and 25.10)', () {
    test('25.04 reply: a share service, a share path, and an app list', () {
      final rows = [
        for (final row in _fixture('dataset_attachments_25_04.json') as List)
          TrueNasDatasetAttachment.fromJson(row as Map<String, dynamic>),
      ];
      expect(rows.map((r) => r.type), ['SMB Share', 'NFS Share', 'Apps']);
      expect(rows[0].service, 'cifs');
      expect(rows[1].names, ['/mnt/tank/media']);
      expect(rows[2].service, isNull);
      expect(rows[2].names, ['jellyfin', 'radarr']);
    });

    test('25.10 reply: a VM is listed under its name', () {
      final rows = [
        for (final row in _fixture('dataset_attachments_25_10.json') as List)
          TrueNasDatasetAttachment.fromJson(row as Map<String, dynamic>),
      ];
      expect(rows.map((r) => r.type), ['SMB Share', 'Apps', 'VM']);
      expect(rows.last.names, ['win11']);
    });

    test('a malformed names list reads as no names, not a failure', () {
      final row = TrueNasDatasetAttachment.fromJson({
        'type': 'Apps',
        'service': null,
        'attachments': 'jellyfin',
      });
      expect(row.names, isEmpty);
    });
  });

  group('TrueNasDatasetApi', () {
    test('getAttachments asks pool.dataset.attachments for the id', () async {
      final ws = _FakeWs({
        'pool.dataset.attachments': _fixture('dataset_attachments_25_10.json'),
      });
      final rows = await TrueNasDatasetApi(ws).getAttachments('tank/media');
      expect(ws.calls.single.$1, 'pool.dataset.attachments');
      expect(ws.calls.single.$2, ['tank/media']);
      expect(rows.length, 3);
    });

    test('an empty reply is no users', () async {
      final ws = _FakeWs({'pool.dataset.attachments': <Object?>[]});
      expect(await TrueNasDatasetApi(ws).getAttachments('tank/x'), isEmpty);
    });

    test('a failed read throws, for the provider to leave the section out', () {
      final ws = _FakeWs({'pool.dataset.attachments': Exception('no reply')});
      expect(
        TrueNasDatasetApi(ws).getAttachments('tank/media'),
        throwsA(isA<Exception>()),
      );
    });

    test('statPath reads owner, mode and the access-list flag', () async {
      final ws = _FakeWs({
        'filesystem.stat': _fixture('filesystem_stat_tank_media.json'),
      });
      final stat = await TrueNasDatasetApi(ws).statPath('/mnt/tank/media');
      expect(ws.calls.single.$1, 'filesystem.stat');
      expect(ws.calls.single.$2, ['/mnt/tank/media']);
      expect(stat.mode, 16888);
      expect(stat.user, 'apps');
      expect(stat.group, 'apps');
      expect(stat.uid, 568);
      expect(stat.acl, isFalse);
    });

    test('statPath without a mode fails rather than reading as no access', () {
      final ws = _FakeWs({
        'filesystem.stat': {'uid': 0, 'gid': 0},
      });
      expect(
        TrueNasDatasetApi(ws).statPath('/mnt/tank'),
        throwsA(isA<FormatException>()),
      );
    });

    test('an access list on the stat is read as acl', () {
      final stat = TrueNasFileStat.fromJson({'mode': 16877, 'acl': true});
      expect(stat.acl, isTrue);
    });
  });

  group('dataset encryption state', () {
    TrueNasDataset ds(Map<String, dynamic> extra) => TrueNasDataset.fromJson({
      'id': 'tank/vault',
      'name': 'tank/vault',
      'pool': 'tank',
      'type': 'FILESYSTEM',
      ...extra,
    });

    test('an encrypted dataset whose key is not loaded is locked', () {
      final dataset = ds({'encrypted': true, 'key_loaded': false});
      expect(dataset.encrypted, isTrue);
      expect(dataset.locked, isTrue);
    });

    test('an explicit locked flag is taken as the server says it', () {
      expect(ds({'encrypted': true, 'locked': false}).locked, isFalse);
    });

    test('a plain dataset has no lock state', () {
      expect(ds({'encrypted': false}).locked, isNull);
    });
  });
}
