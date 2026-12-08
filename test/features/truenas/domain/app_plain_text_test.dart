import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/app_plain_text.dart';

void main() {
  group('appPlainText', () {
    test('headings, quotes and list markers lose their symbols', () {
      expect(
        appPlainText('# Release\n> quoted line\n- first\n* second\n3. third'),
        'Release\nquoted line\nfirst\nsecond\nthird',
      );
    });

    test('emphasis and code markers go, the words stay', () {
      expect(
        appPlainText('**Bold** and *soft* and `code` and __strong__'),
        'Bold and soft and code and strong',
      );
    });

    test('underscores inside an identifier are kept', () {
      expect(
        appPlainText('Set my_app_name and _emphasis_ here'),
        'Set my_app_name and emphasis here',
      );
    });

    test('links keep their label, images vanish', () {
      expect(
        appPlainText('See [the docs](https://example.com/x) ![logo](a.png)'),
        'See the docs',
      );
    });

    test('HTML tags go and the common entities decode', () {
      expect(
        appPlainText(
          "<h2>What's new</h2><ul><li>Fix &amp; faster</li></ul>line<br>two",
        ),
        "What's new\nFix & faster\nline\ntwo",
      );
    });

    test('list items and paragraphs each take a line of their own', () {
      expect(
        appPlainText('<p>Alpha.</p><ul><li>One</li><li>Two</li></ul>'),
        'Alpha.\nOne\nTwo',
      );
    });

    test('horizontal rules carry no words', () {
      expect(appPlainText('one\n\n---\n\ntwo'), 'one\ntwo');
    });

    test('fenced code keeps its words and drops the fence', () {
      expect(appPlainText('```yaml\nkey: value\n```'), 'key: value');
    });

    test('empty input stays empty', () {
      expect(appPlainText('   '), '');
    });
  });

  group('appPlainFirstLine', () {
    test('the first line with words', () {
      expect(appPlainFirstLine('\n  \nHardware\nmore'), 'Hardware');
    });

    test('no words, no line', () {
      expect(appPlainFirstLine(''), isNull);
    });
  });
}
