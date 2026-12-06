import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/count_format.dart';
import 'package:cupola/features/services/presentation/service_matrix.dart';

void main() {
  group('valueLabelSpace', () {
    test('a count keeps its noun on its line: a no-break space', () {
      expect(valueLabelSpace('3,412'), '\u00A0');
      expect(valueLabelSpace(formatCount(18)), '\u00A0');
      expect(valueLabelSpace('1'), '\u00A0');
    });

    test('a floor is a count too', () {
      expect(valueLabelSpace('50+'), '\u00A0');
      expect(valueLabelSpace('1,000+'), '\u00A0');
    });

    test('a measured speed carries its unit: the label may wrap', () {
      expect(valueLabelSpace('12.4 MB/s'), ' ');
    });

    test('a percentage and a duration carry their unit too', () {
      expect(valueLabelSpace('72%'), ' ');
      expect(valueLabelSpace('3 h'), ' ');
    });
  });
}
