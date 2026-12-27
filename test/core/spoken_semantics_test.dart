import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/spoken_semantics.dart';

/// What the phone was handed for each node, by its name.
class _Phone implements ui.SemanticsUpdateBuilder {
  final List<({String name, String value, String hint})> nodes = [];

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #updateNode) {
      String said(Symbol part) => call.namedArguments[part] as String;
      nodes.add((name: said(#label), value: said(#value), hint: said(#hint)));
    }
    return null;
  }
}

void main() {
  test('a line for the eye is said with pauses and words', () {
    expect(spokenByPhone('2 torrents · 62%'), '2 torrents, 62 percent');
    expect(spokenByPhone('Ratio \u2014'), 'Ratio unavailable');
    expect(spokenByPhone('next 7 days\u00A0· \u2014'), 'next 7 days');
    expect(spokenByPhone('0 B/\u2060s'), '0 B/s');
    expect(spokenByPhone('Sort\nName · A to Z'), 'Sort\nName, A to Z');
    // Nothing for the eye alone in it: the very same text.
    expect(spokenByPhone('Alien, 1979. '), 'Alien, 1979. ');
  });

  /// What a phone that reads the [nameFirst] way hears of [child].
  Future<List<({String name, String value, String hint})>> heard(
    WidgetTester tester,
    Widget child, {
    required bool nameFirst,
  }) async {
    final phone = _Phone();
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      Directionality(textDirection: TextDirection.ltr, child: child),
    );
    final to = SpokenSemantics(phone, nameFirst: nameFirst);
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      to.updateNode(
        id: node.id,
        flags: data.flagsCollection,
        actions: data.actions,
        maxValueLength: 0,
        currentValueLength: 0,
        textSelectionBase: 0,
        textSelectionExtent: 0,
        platformViewId: -1,
        scrollChildren: 0,
        scrollIndex: 0,
        traversalParent: -1,
        scrollPosition: 0,
        scrollExtentMax: 0,
        scrollExtentMin: 0,
        rect: node.rect,
        identifier: '',
        label: data.label,
        labelAttributes: data.attributedLabel.attributes,
        value: data.value,
        valueAttributes: data.attributedValue.attributes,
        increasedValue: '',
        increasedValueAttributes: const [],
        decreasedValue: '',
        decreasedValueAttributes: const [],
        hint: data.hint,
        hintAttributes: data.attributedHint.attributes,
        tooltip: '',
        textDirection: TextDirection.ltr,
        transform: Matrix4.identity().storage,
        hitTestTransform: Matrix4.identity().storage,
        childrenInTraversalOrder: Int32List(0),
        childrenInHitTestOrder: Int32List(0),
        additionalActions: Int32List(0),
        controlsNodes: null,
        inputType: ui.SemanticsInputType.none,
        locale: null,
        minValue: '',
        maxValue: '',
      );
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(
      tester
          .binding
          .renderViews
          .first
          .owner!
          .semanticsOwner!
          .rootSemanticsNode!,
    );
    semantics.dispose();
    return [
      for (final node in phone.nodes)
        if (node.name.isNotEmpty) node,
    ];
  }

  Widget row({bool field = false, VoidCallback? onIncrease}) => Semantics(
    container: true,
    label: '12 Angry Men',
    value: '1957 · Missing',
    hint: 'opens the movie',
    textField: field,
    onIncrease: onIncrease,
    increasedValue: onIncrease == null ? null : '1958',
    child: const SizedBox.square(dimension: 48),
  );

  testWidgets('Android hears the name, then what there is to say of it', (
    tester,
  ) async {
    expect(await heard(tester, row(), nameFirst: true), [
      (name: '12 Angry Men, 1957, Missing', value: '', hint: 'opens the movie'),
    ]);
  });

  testWidgets('the others are handed the two apart', (tester) async {
    expect(await heard(tester, row(), nameFirst: false), [
      (name: '12 Angry Men', value: '1957, Missing', hint: 'opens the movie'),
    ]);
  });

  testWidgets('what is typed, or slid, stays a value of its own', (
    tester,
  ) async {
    final field = await heard(tester, row(field: true), nameFirst: true);
    // As it was typed, dot and all.
    expect(field.single.value, '1957 · Missing');
    final slider = await heard(tester, row(onIncrease: () {}), nameFirst: true);
    expect(slider.single.name, '12 Angry Men');
    expect(slider.single.value, '1957, Missing');
  });

  test('the app starts on this binding', () {
    expect(
      File('lib/main.dart').readAsStringSync(),
      contains('  CupolaBinding.ensureInitialized();\n'),
    );
  });
}
