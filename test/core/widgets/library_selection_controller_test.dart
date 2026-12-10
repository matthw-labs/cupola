import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/widgets/library_selection.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('LibrarySelectionController.claim', () {
    test('a same-owner re-claim without a callback keeps the cancel', () {
      final controller = LibrarySelectionController();
      final owner = Object();
      var cancelled = 0;

      controller.claim(owner, onCancel: () => cancelled++);
      controller.claim(owner);
      controller.cancel();

      expect(cancelled, 1);
      controller.dispose();
    });

    test('a same-owner re-claim with a callback replaces it', () {
      final controller = LibrarySelectionController();
      final owner = Object();
      var cancelled = 0;

      controller.claim(owner, onCancel: () => cancelled += 1);
      controller.claim(owner, onCancel: () => cancelled += 10);
      controller.cancel();

      expect(cancelled, 10);
      controller.dispose();
    });

    test('a new owner does not inherit the last owner cancel', () {
      final controller = LibrarySelectionController();
      var cancelled = 0;

      controller.claim(Object(), onCancel: () => cancelled++);
      controller.claim(Object());
      controller.cancel();

      expect(cancelled, 0);
      controller.dispose();
    });
  });
}
