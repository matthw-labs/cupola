import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dynamic_map_utils.dart';

void main() {
  group('mapRows', () {
    test('a non-list value yields no rows', () {
      expect(mapRows({'a': 1}), isEmpty);
      expect(mapRows('a row'), isEmpty);
      expect(mapRows(42), isEmpty);
    });

    test('null yields no rows', () {
      expect(mapRows(null), isEmpty);
    });

    test('an empty list yields no rows', () {
      expect(mapRows(const <dynamic>[]), isEmpty);
    });

    test('keeps the maps and skips every other element', () {
      expect(
        mapRows([
          {'a': 1},
          'not a row',
          42,
          null,
          {'b': 2},
        ]),
        [
          {'a': 1},
          {'b': 2},
        ],
      );
    });

    test('a map with non-string keys has its keys stringified', () {
      expect(
        mapRows([
          {1: 'a', true: 'b', 'c': 3},
        ]),
        [
          {'1': 'a', 'true': 'b', 'c': 3},
        ],
      );
    });

    test('a nested list is not a row and its maps stay nested', () {
      expect(
        mapRows([
          [
            {'x': 1},
          ],
          {
            'outer': [
              {'inner': 2},
            ],
          },
        ]),
        [
          {
            'outer': [
              {'inner': 2},
            ],
          },
        ],
      );
    });

    test('the result has a fixed length', () {
      final rows = mapRows([
        {'a': 1},
      ]);
      expect(() => rows.add({'b': 2}), throwsUnsupportedError);
    });
  });
}
