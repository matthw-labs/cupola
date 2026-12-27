import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/field_border.dart';

void main() {
  const field = Rect.fromLTWH(0, 4, 200, 48);
  const shape = RoundedSuperellipseBorder(
    borderRadius: BorderRadius.all(Radius.circular(12)),
  );
  const side = BorderSide(color: Colors.black, width: 1.5);

  /// How dark [border]'s top edge is at each point of its width, with a label
  /// 60 wide from 20.
  Future<List<int>> topEdge(InputBorder border) async {
    final recorder = ui.PictureRecorder();
    border.paint(
      Canvas(recorder),
      field,
      gapStart: 20,
      gapExtent: 60,
      gapPercentage: 1,
      textDirection: TextDirection.ltr,
    );
    final image = await recorder.endRecording().toImage(200, 60);
    final bytes = (await image.toByteData())!;
    return [
      for (var x = 0; x < 200; x++)
        [
          for (var y = 0; y < 12; y++) bytes.getUint8((y * 200 + x) * 4 + 3),
        ].reduce((a, b) => a > b ? a : b),
    ];
  }

  Future<void> hasAGap(WidgetTester tester, InputBorder border) async {
    final edge = (await tester.runAsync(() => topEdge(border)))!;
    // The label and the padding around it: nothing goes through them.
    expect(edge.sublist(18, 82), everyElement(0));
    // And the edge is whole on the rest.
    expect(edge.sublist(90, 180), everyElement(greaterThan(200)));
  }

  testWidgets('no line goes through the label', (tester) async {
    await hasAGap(tester, const FieldBorder(shape: shape, borderSide: side));
  });

  testWidgets('nor once the field has taken focus', (tester) async {
    // The decorator draws what comes out of the way from one state to the next,
    // and goes on drawing its last step.
    final focused = ShapeBorder.lerp(
      const FieldBorder(shape: shape),
      const FieldBorder(shape: shape, borderSide: side),
      1,
    )!;
    expect(focused, isA<FieldBorder>());
    await hasAGap(tester, focused as InputBorder);
  });

  test('no field draws the border this one mends', () {
    expect([
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.path != 'lib/core/field_border.dart' &&
            file.readAsStringSync().contains('ShapedInputBorder('))
          file.path,
    ], isEmpty);
  });
}
