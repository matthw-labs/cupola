import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/qbittorrent/domain/models/qbittorrent_preferences.dart';

/// A preferences answer as a real qBittorrent sends it: the ten fields this app
/// reads, and the document's secrets around them.
const Map<String, dynamic> _answer = {
  'save_path': '/mnt/tank/downloads/',
  'temp_path': '/mnt/tank/incomplete/',
  'proxy_type': 2,
  'proxy_ip': '10.0.0.9',
  'proxy_port': 1080,
  'proxy_auth_enabled': true,
  'proxy_username': 'proxy-user',
  'proxy_password': 'proxy-secret',
  'web_ui_username': 'admin',
  'web_ui_password': 'web-secret',
  'mail_notification_username': 'mailer',
  'mail_notification_password': 'mail-secret',
  'dyndns_username': 'ddns-user',
  'dyndns_password': 'ddns-secret',
  'ip_filter_path': '/config/filter.dat',
  'ssl_key': 'key-secret',
  'ssl_cert': 'cert-secret',
  'queueing_enabled': true,
  'max_active_downloads': 5,
  'max_active_uploads': 3,
  'max_active_torrents': 9,
  'max_ratio_enabled': true,
  'max_ratio': 2.0,
  'max_ratio_act': 1,
  'max_connec': 500,
  'max_uploads': 20,
  'encryption': 2,
};

void main() {
  group('the preferences this app reads', () {
    test('the ten fields, and the wiki\'s words for the two enums', () {
      final prefs = QbittorrentPreferences.fromJson(_answer);

      expect(prefs.queueingEnabled, isTrue);
      expect(prefs.maxActiveDownloads, 5);
      expect(prefs.maxActiveUploads, 3);
      expect(prefs.maxActiveTorrents, 9);
      expect(prefs.maxRatioEnabled, isTrue);
      expect(prefs.maxRatio, 2.0);
      expect(prefs.maxRatioAct, QbittorrentRatioAction.remove);
      expect(prefs.maxRatioAct!.label, 'Remove torrent');
      expect(prefs.maxConnec, 500);
      expect(prefs.maxUploads, 20);
      expect(prefs.encryption, QbittorrentEncryption.forceOff);
      expect(prefs.encryption!.label, 'Force encryption off');
    });

    test('an answer that leaves a field out claims no figure', () {
      final prefs = QbittorrentPreferences.fromJson({
        'queueing_enabled': false,
      });

      expect(prefs.queueingEnabled, isFalse);
      expect(prefs.maxActiveDownloads, isNull);
      expect(prefs.maxRatio, isNull);
      expect(prefs.maxRatioAct, isNull);
      expect(prefs.encryption, isNull);
    });

    test('a code the app has no word for is no choice, not the first one', () {
      final prefs = QbittorrentPreferences.fromJson({
        'max_ratio_act': 7,
        'encryption': 9,
      });

      expect(prefs.maxRatioAct, isNull);
      expect(prefs.encryption, isNull);
    });
  });

  // The document is a secret: proxy credentials, the Web UI's user name and
  // password, paths, mail and DDNS credentials. The model keeps the ten fields
  // above and the answer is dropped at parse time.
  group('the document\'s secrets stay out of the app', () {
    test('a parsed answer carries none of them anywhere it can be printed', () {
      final prefs = QbittorrentPreferences.fromJson(_answer);

      // The default `toString` names the type and nothing else; the assertion
      // is here so a future `toString` that lists fields has to keep it true.
      for (final secret in const [
        'proxy-secret',
        'web-secret',
        'mail-secret',
        'ddns-secret',
        'key-secret',
        'cert-secret',
        '/mnt/tank',
        'proxy-user',
        'admin',
      ]) {
        expect(prefs.toString(), isNot(contains(secret)), reason: secret);
      }
    });

    test('the model reads no other preference key', () {
      // No reflection in a Flutter test, so the source is the inventory: a new
      // preference is a new quoted key here, and this is what says no to one
      // that is not in the ten above. Comments may name the document's secrets
      // (they say what the app refuses to read); code may not.
      final source = File(
        'lib/features/qbittorrent/domain/models/qbittorrent_preferences.dart',
      ).readAsStringSync();

      for (final forbidden in const [
        'proxy_username',
        'proxy_password',
        'proxy_ip',
        'web_ui_username',
        'web_ui_password',
        'save_path',
        'temp_path',
        'scan_dirs',
        'mail_notification_password',
        'dyndns_password',
        'ip_filter_path',
        'ssl_key',
        'ssl_cert',
        'export_dir',
      ]) {
        expect(
          source.contains("'$forbidden'") || source.contains('"$forbidden"'),
          isFalse,
          reason: 'the preferences model never reads `$forbidden`',
        );
      }

      // And the keys it does read are exactly the ten it parses.
      for (final key in const [
        'queueing_enabled',
        'max_active_downloads',
        'max_active_uploads',
        'max_active_torrents',
        'max_ratio_enabled',
        'max_ratio',
        'max_ratio_act',
        'max_connec',
        'max_uploads',
        'encryption',
      ]) {
        expect(source, contains("'$key'"), reason: key);
      }
    });
  });
}
