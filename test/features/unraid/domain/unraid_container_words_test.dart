import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/dot_separator.dart';

import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_container_words.dart';

void main() {
  test('a published port reads host, then container and protocol', () {
    const port = UnraidContainerPort(
      publicPort: 8080,
      privatePort: 80,
      protocol: 'TCP',
    );
    expect(unraidPortHostWord(port), '8080');
    expect(unraidPortContainerWord(port), '80${dotSeparator}TCP');
  });

  test('a port with no host side keeps the container side alone', () {
    const port = UnraidContainerPort(privatePort: 80, protocol: 'UDP');
    expect(unraidPortHostWord(port), isNull);
    expect(unraidPortContainerWord(port), '80${dotSeparator}UDP');
  });

  test('a port that names neither side is null on both', () {
    const port = UnraidContainerPort();
    expect(unraidPortHostWord(port), isNull);
    expect(unraidPortContainerWord(port), isNull);
  });

  test(
    'the container size goes through the byte ladder, and null stays null',
    () {
      expect(unraidContainerSizeWord(null), isNull);
      expect(unraidContainerSizeWord(2147483648), contains('GB'));
    },
  );
}
