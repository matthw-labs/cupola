import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/readarr/domain/readarr_server.dart';

void main() {
  group('readarrServerOf', () {
    test('a Bookshelf is known by who packaged it: it still calls itself '
        'Readarr', () {
      expect(
        readarrServerOf({
          'appName': 'Readarr',
          'version': '0.4.21.182',
          'packageAuthor': 'pennydreadful',
        }),
        ReadarrServer.bookshelf,
      );
    });

    test('a Readarr is a Readarr, whoever packaged it', () {
      for (final author in [null, '', '[linuxserver.io](linuxserver.io)', 7]) {
        expect(
          readarrServerOf({
            'appName': 'Readarr',
            'version': '0.4.18.2805',
            'packageAuthor': ?author,
          }),
          ReadarrServer.readarr,
          reason: '$author',
        );
      }
    });

    test('an answer that is no status is not called a Bookshelf', () {
      expect(readarrServerOf(null), ReadarrServer.readarr);
      expect(readarrServerOf('<html>'), ReadarrServer.readarr);
    });
  });
}
