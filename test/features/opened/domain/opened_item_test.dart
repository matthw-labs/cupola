import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/opened/domain/opened_item.dart';

const _hash = '0123456789abcdef0123456789abcdef01234567';

/// The smallest `.torrent` there is: a dictionary with an `info` key.
final _torrent = ascii.encode('d8:announce3:udp4:infod4:name1:aee');

final _nzb = utf8.encode(
  '<?xml version="1.0" encoding="UTF-8"?>\n'
  '<!DOCTYPE nzb PUBLIC "-//newzBin//DTD NZB 1.1//EN" '
  '"http://www.newzbin.com/DTD/nzb/nzb-1.1.dtd">\n'
  '<nzb xmlns="http://www.newzbin.com/DTD/2003/nzb"></nzb>',
);

void main() {
  group('what the system opens Cupola with', () {
    test('a magnet link and a file are for this feature', () {
      for (final address in [
        'magnet:?xt=urn:btih:$_hash',
        'MAGNET:?xt=urn:btih:$_hash',
        'file:///private/var/mobile/Inbox/a.torrent',
        'content://media/external/downloads/12',
      ]) {
        expect(isOpenedUri(Uri.parse(address)), isTrue, reason: address);
      }
    });

    test('a place in the app is not', () {
      for (final address in [
        'cupola://invite?url=https://seerr.test',
        'cupola://open?to=/activity',
        '/activity',
        '/',
        '',
        'https://magnet.test/file',
      ]) {
        expect(isOpenedUri(Uri.parse(address)), isFalse, reason: address);
      }
    });
  });

  group('a magnet link', () {
    OpenedItem read(String link) => openedMagnet(Uri.parse(link));

    void isRefused(String link) => expect(
      read(link),
      isA<OpenedRefusal>().having(
        (refusal) => refusal.reason,
        'reason',
        OpenedRefusalReason.notATorrentLink,
      ),
      reason: link,
    );

    test('keeps its trackers and says its name', () {
      const link =
          'magnet:?xt=urn:btih:$_hash&dn=Big+Buck%20Bunny'
          '&tr=udp%3A%2F%2Ftracker.test%3A6969&tr=http%3A%2F%2Fb.test%2Fann';
      final item = read(link) as OpenedMagnet;

      expect(item.link, link);
      expect(item.name, 'Big Buck Bunny');
      expect(item.kind, DownloadKind.torrent);
    });

    test('is read whatever the case, the version of its hash, or the place '
        'of the hash in it', () {
      for (final link in [
        'MAGNET:?XT=URN:BTIH:${_hash.toUpperCase()}',
        'magnet:?xt=urn:btmh:1220${_hash}00112233445566778899aabb',
        'magnet:?dn=a&xt=urn:btih:$_hash',
        'magnet:?xt.1=urn:btih:$_hash&xt.2=urn:btih:$_hash',
        'magnet:?xt=urn%3Abtih%3A$_hash',
        'magnet:?xt=urn:ed2k:31D6CFE0&xt=urn:btih:$_hash',
      ]) {
        expect(read(link), isA<OpenedMagnet>(), reason: link);
      }
    });

    test('without a name has none', () {
      for (final link in [
        'magnet:?xt=urn:btih:$_hash',
        'magnet:?xt=urn:btih:$_hash&dn=',
        'magnet:?xt=urn:btih:$_hash&dn',
        'magnet:?xt=urn:btih:$_hash&dn=%20%0A',
      ]) {
        expect((read(link) as OpenedMagnet).name, isNull, reason: link);
      }
    });

    test('with a name that is not text is still a link', () {
      // Latin-1 percent-encoding, which some old indexers write.
      final item = read('magnet:?dn=Am%E9lie&xt=urn:btih:$_hash');
      expect((item as OpenedMagnet).name, isNull);
    });

    test('cannot make its name read as something else', () {
      final name = Uri.encodeQueryComponent('a\n\nb\u202egpj.exe\u200f\u0007');
      final item = read('magnet:?xt=urn:btih:$_hash&dn=$name');
      expect((item as OpenedMagnet).name, 'a b gpj.exe');
    });

    test('for something else is refused', () {
      isRefused('magnet:?xt=urn:ed2k:31D6CFE0D16AE931B73C59D7E0C089C0');
      isRefused('magnet:?xt=urn:btih:');
      isRefused('magnet:?dn=urn:btih:$_hash');
      isRefused('magnet:?');
      isRefused('magnet:');
    });
  });

  group('a file', () {
    test('is told by its bytes, whatever its name says', () {
      final torrent =
          openedFile(name: 'debian.iso.torrent', bytes: _torrent) as OpenedFile;
      expect(torrent.kind, DownloadKind.torrent);
      expect(torrent.name, 'debian.iso.torrent');
      expect(torrent.bytes, _torrent);

      final nzb = openedFile(name: '1000012', bytes: _nzb) as OpenedFile;
      expect(nzb.kind, DownloadKind.nzb);
      // The extension SABnzbd reads it by.
      expect(nzb.name, '1000012.nzb');
    });

    test('keeps the name it came with, and only that', () {
      String nameOf(String name) =>
          (openedFile(name: name, bytes: _nzb) as OpenedFile).name;

      expect(nameOf('A.Release.NZB'), 'A.Release.NZB');
      expect(nameOf('../../etc/a.nzb'), 'a.nzb');
      expect(nameOf(r'C:\Users\a.nzb'), 'a.nzb');
      expect(nameOf('a\u202ebzn.nzb'), 'a bzn.nzb');
      expect(nameOf(''), 'download.nzb');
      expect(nameOf('folder/'), 'download.nzb');
    });

    test('that is neither is refused', () {
      for (final content in [
        '',
        'd',
        'd3:foo3:bare',
        '<!DOCTYPE html><html><body>Sign in to download</body></html>',
        '{"error":"no such nzb"}',
        'download 4:info',
      ]) {
        expect(
          openedFile(name: 'a.torrent', bytes: utf8.encode(content)),
          isA<OpenedRefusal>().having(
            (refusal) => refusal.reason,
            'reason',
            OpenedRefusalReason.notADownload,
          ),
          reason: content,
        );
      }
    });

    test('is looked at in place', () {
      // Bytes that are a view into a larger buffer, as a channel hands them.
      final padded = Uint8List.fromList([...List.filled(9, 0), ..._nzb]);
      final item = openedFile(
        name: 'a.nzb',
        bytes: Uint8List.sublistView(padded, 9),
      );
      expect(item, isA<OpenedFile>());
    });
  });
}
