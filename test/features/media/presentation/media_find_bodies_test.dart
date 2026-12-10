/// A find heading's count, as the rest of the app writes figures.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/features/media/presentation/media_find_bodies.dart';

void main() {
  test('a count past a thousand is grouped like every other figure', () {
    expect(
      findCount(1284, one: 'movie', many: 'movies'),
      '1,284${unitSpace}movies',
    );
    expect(findCount(1, one: 'movie', many: 'movies'), '1${unitSpace}movie');
    expect(findCount(34, one: 'movie', many: 'movies'), '34${unitSpace}movies');
  });
}
