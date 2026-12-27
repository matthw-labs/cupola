import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/features/services/domain/services_semantics.dart';

/// Flutter's binding, with the app's words made for the ear on their way to the
/// screen reader ([SpokenSemantics]).
///
/// The one place every name passes: a row that composes its own sentence, a
/// plain `Text` with a `·` in it, a widget of Flutter's. Said at each of them
/// the rule held where somebody had remembered it.
class CupolaBinding extends WidgetsFlutterBinding {
  static WidgetsBinding? _started;

  /// What `WidgetsFlutterBinding.ensureInitialized` is, for this binding. Only
  /// `main` calls it: a test has a binding of its own.
  static WidgetsBinding ensureInitialized() => _started ??= CupolaBinding();

  @override
  ui.SemanticsUpdateBuilder createSemanticsUpdateBuilder() => SpokenSemantics(
    super.createSemanticsUpdateBuilder(),
    nameFirst: defaultTargetPlatform == TargetPlatform.android,
  );
}

/// [text] as the phone should say it: the facts a line sets apart with `·` with
/// a pause between them, and its figures as [spokenLine] has them.
///
/// A reader says the dot as "middle dot" or drops it, by the punctuation the
/// person chose, and the line runs together. A word joiner, which keeps `MB/s`
/// on one line, is for the eye alone and splits the unit for a voice.
String spokenByPhone(String text) => _forTheEye.hasMatch(text)
    ? [
        for (final line in text.replaceAll('\u2060', '').split('\n'))
          line.contains('·') ? spokenFromDotted(line) : spokenLine(line),
      ].join('\n')
    : text;

final _forTheEye = RegExp('[%—·\u2060]');

/// Passes the semantics tree on with its words made for the ear.
///
/// With [nameFirst], a node's value goes after its name. Flutter hands Android
/// the two as one text with the value in front, so a list read `1957, Missing,
/// 12 Angry Men`: the state of a thing, then which. VoiceOver takes them apart
/// and says the name first, and so does TalkBack now. A text field and a slider
/// keep theirs, since Android tells those apart itself.
class SpokenSemantics implements ui.SemanticsUpdateBuilder {
  SpokenSemantics(this._to, {required this.nameFirst});

  final ui.SemanticsUpdateBuilder _to;
  final bool nameFirst;

  static final int _adjusts =
      ui.SemanticsAction.increase.index | ui.SemanticsAction.decrease.index;

  /// Attributes point at places in the text, so a text that has them stays.
  static String _spoken(String text, List<ui.StringAttribute> attributes) =>
      attributes.isEmpty ? spokenByPhone(text) : text;

  @override
  void updateNode({
    required int id,
    required ui.SemanticsFlags flags,
    required int actions,
    required int maxValueLength,
    required int currentValueLength,
    required int textSelectionBase,
    required int textSelectionExtent,
    required int platformViewId,
    required int scrollChildren,
    required int scrollIndex,
    required int traversalParent,
    required double scrollPosition,
    required double scrollExtentMax,
    required double scrollExtentMin,
    required Rect rect,
    required String identifier,
    required String label,
    required List<ui.StringAttribute> labelAttributes,
    required String value,
    required List<ui.StringAttribute> valueAttributes,
    required String increasedValue,
    required List<ui.StringAttribute> increasedValueAttributes,
    required String decreasedValue,
    required List<ui.StringAttribute> decreasedValueAttributes,
    required String hint,
    required List<ui.StringAttribute> hintAttributes,
    required String tooltip,
    required TextDirection? textDirection,
    required Float64List transform,
    required Float64List hitTestTransform,
    required Int32List childrenInTraversalOrder,
    required Int32List childrenInHitTestOrder,
    required Int32List additionalActions,
    int headingLevel = 0,
    String linkUrl = '',
    ui.SemanticsRole role = ui.SemanticsRole.none,
    required List<String>? controlsNodes,
    ui.SemanticsValidationResult validationResult =
        ui.SemanticsValidationResult.none,
    ui.SemanticsHitTestBehavior hitTestBehavior =
        ui.SemanticsHitTestBehavior.defer,
    required ui.SemanticsInputType inputType,
    required ui.Locale? locale,
    required String minValue,
    required String maxValue,
  }) {
    var name = _spoken(label, labelAttributes);
    var state = value;
    var stateAttributes = valueAttributes;
    if (!flags.isTextField) {
      state = _spoken(value, valueAttributes);
      final joins =
          nameFirst &&
          actions & _adjusts == 0 &&
          name.isNotEmpty &&
          state.isNotEmpty;
      if (joins) {
        name = '$name, $state';
        state = '';
        stateAttributes = const [];
      }
    }
    _to.updateNode(
      id: id,
      flags: flags,
      actions: actions,
      maxValueLength: maxValueLength,
      currentValueLength: currentValueLength,
      textSelectionBase: textSelectionBase,
      textSelectionExtent: textSelectionExtent,
      platformViewId: platformViewId,
      scrollChildren: scrollChildren,
      scrollIndex: scrollIndex,
      traversalParent: traversalParent,
      scrollPosition: scrollPosition,
      scrollExtentMax: scrollExtentMax,
      scrollExtentMin: scrollExtentMin,
      rect: rect,
      identifier: identifier,
      label: name,
      labelAttributes: labelAttributes,
      value: state,
      valueAttributes: stateAttributes,
      increasedValue: increasedValue,
      increasedValueAttributes: increasedValueAttributes,
      decreasedValue: decreasedValue,
      decreasedValueAttributes: decreasedValueAttributes,
      hint: _spoken(hint, hintAttributes),
      hintAttributes: hintAttributes,
      tooltip: spokenByPhone(tooltip),
      textDirection: textDirection,
      transform: transform,
      hitTestTransform: hitTestTransform,
      childrenInTraversalOrder: childrenInTraversalOrder,
      childrenInHitTestOrder: childrenInHitTestOrder,
      additionalActions: additionalActions,
      headingLevel: headingLevel,
      linkUrl: linkUrl,
      role: role,
      controlsNodes: controlsNodes,
      validationResult: validationResult,
      hitTestBehavior: hitTestBehavior,
      inputType: inputType,
      locale: locale,
      minValue: minValue,
      maxValue: maxValue,
    );
  }

  @override
  void updateCustomAction({
    required int id,
    String? label,
    String? hint,
    int overrideId = -1,
  }) => _to.updateCustomAction(
    id: id,
    label: label,
    hint: hint,
    overrideId: overrideId,
  );

  @override
  ui.SemanticsUpdate build() => _to.build();
}
