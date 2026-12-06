// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/theme.dart';
import 'package:cupola/features/settings/presentation/widgets/whats_new_sheet.dart';

void main() {
  group('WhatsNewBody', () {
    // At twice the reading size, a bullet sits on the middle of its line's
    // letters, not on a box one line tall whose middle falls low.
    testWidgets('at 200%, the bullet centres on the first line of its text', (
      tester,
    ) async {
      const line = 'Add Tracearr Live to Home to see active sessions';
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: WhatsNewBody(lines: [line]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final paragraph = tester.renderObject<RenderParagraph>(find.text(line));
      final first = paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 3),
          )
          .first;
      final lettersCentre = paragraph.localToGlobal(
        Offset((first.left + first.right) / 2, (first.top + first.bottom) / 2),
      );
      final bulletCentre = tester.getCenter(
        find.byKey(WhatsNewBody.bulletKey).first,
      );

      expect(
        (bulletCentre.dy - lettersCentre.dy).abs(),
        lessThan(2),
        reason:
            'bullet ${bulletCentre.dy} against the first letters '
            '${lettersCentre.dy}',
      );
    });
  });
}
