/// The model of a TrueNAS settings form: what each field is, which of them
/// changed, the patch a save sends, and what the server read back. Pure: no
/// widget, no client. The page (`truenas_settings_form.dart` under
/// presentation/widgets) draws and drives it.
library;

/// One value a choice field can take, read from TrueNAS's choices methods.
class TrueNasChoice {
  const TrueNasChoice(this.value, this.label);

  /// The value written back: a `String` (timezone, keyboard map) or an `int`
  /// (a certificate id).
  final Object value;

  /// What the picker and the rows say.
  final String label;
}

/// A setting a form shows. Subclasses say what kind of control it is.
sealed class TrueNasSettingField {
  const TrueNasSettingField({
    required this.key,
    required this.label,
    this.consequences = const [],
    this.readFrom,
  });

  /// The middleware's name for the field, which is the key of the patch.
  final String key;
  final String label;

  /// The sentences the review shows under the rows when this field changes:
  /// what the change does beyond the write itself, one line each.
  final List<String> consequences;

  /// Reads the held value out of the config map, for a field the config
  /// nests (`ui_certificate` is an object on read, an id on write). Defaults
  /// to `config[key]`.
  final Object? Function(Map<String, Object?> config)? readFrom;

  /// The value the server holds for this field in [config].
  Object? valueIn(Map<String, Object?> config) =>
      readFrom != null ? readFrom!(config) : config[key];
}

/// What a text field takes, which sets its keyboard and its typing aids.
enum TrueNasTextKind {
  /// Plain text: a name, a user, a label.
  text,

  /// An IP address or a host name: the URL keyboard, with no autocorrect, no
  /// suggestions and no capitalisation.
  address,

  /// An email address: the email keyboard, with no autocorrect and no
  /// suggestions.
  email,

  /// A message of several lines, up to five, on the multiline keyboard.
  /// Suggestions are allowed.
  message,
}

/// Free text. Optional text clears to null (the patch sends `null`); required
/// text cannot be emptied. A field whose schema takes no `null` but takes the
/// empty string sets [emptyWhenCleared]: a cleared value then sends `''`.
final class TrueNasTextField extends TrueNasSettingField {
  const TrueNasTextField({
    required super.key,
    required super.label,
    super.consequences,
    this.requiredValue = false,
    this.emptyWhenCleared = false,
    this.kind = TrueNasTextKind.text,
  });

  final bool requiredValue;

  /// Whether a cleared value is sent as `''` rather than `null`.
  final bool emptyWhenCleared;

  /// The kind of text, which the field's keyboard follows.
  final TrueNasTextKind kind;
}

/// A whole number in `[min, max]`.
final class TrueNasIntField extends TrueNasSettingField {
  const TrueNasIntField({
    required super.key,
    required super.label,
    required this.min,
    required this.max,
    super.consequences,
  });

  final int min;
  final int max;
}

/// A switch. A missing key reads as off.
final class TrueNasToggleField extends TrueNasSettingField {
  const TrueNasToggleField({
    required super.key,
    required super.label,
    super.consequences,
  });

  @override
  Object? valueIn(Map<String, Object?> config) =>
      readFrom != null ? readFrom!(config) == true : config[key] == true;
}

/// A pick from TrueNAS's own list. [loadChoices] runs once per form.
final class TrueNasChoiceField extends TrueNasSettingField {
  const TrueNasChoiceField({
    required super.key,
    required super.label,
    required this.loadChoices,
    super.consequences,
    super.readFrom,
  });

  final Future<List<TrueNasChoice>> Function() loadChoices;
}

/// A value the app reads and does not write. Its row sends the user to
/// TrueNAS's own page at [webPath].
final class TrueNasReadOnlyField extends TrueNasSettingField {
  const TrueNasReadOnlyField({
    required super.key,
    required super.label,
    required this.webPath,
    super.readFrom,
  });

  final String webPath;
}

/// A titled group of fields.
class TrueNasSettingSection {
  const TrueNasSettingSection(this.title, this.fields);

  final String title;
  final List<TrueNasSettingField> fields;
}

/// One field whose edited value differs from the held one.
class TrueNasSettingChange {
  const TrueNasSettingChange({
    required this.field,
    required this.before,
    required this.after,
  });

  final TrueNasSettingField field;

  /// What the server held when the form opened (or after the last read).
  final Object? before;

  /// What the patch sends. `null` for a cleared optional text.
  final Object? after;
}

/// The text a value compares and reads as: `null` and the empty string are
/// the same thing, everything else is its `toString`.
String? settingText(Object? value) {
  if (value == null) return null;
  final text = value.toString();
  return text.isEmpty ? null : text;
}

/// Whether two held or edited values name the same setting.
bool sameSetting(Object? a, Object? b) => settingText(a) == settingText(b);

/// Every field of [fields] whose [edited] value differs from [held]. Read-only
/// fields and fields the form did not edit never count.
List<TrueNasSettingChange> settingChanges({
  required Iterable<TrueNasSettingField> fields,
  required Map<String, Object?> held,
  required Map<String, Object?> edited,
}) => [
  for (final field in fields)
    if (field is! TrueNasReadOnlyField && edited.containsKey(field.key))
      if (!sameSetting(field.valueIn(held), edited[field.key]))
        TrueNasSettingChange(
          field: field,
          before: field.valueIn(held),
          after: edited[field.key],
        ),
];

/// The patch a save sends: the changed keys only, in the method's argument
/// shape. A cleared optional text is `null`, never an absent key.
Map<String, Object?> settingPatch(List<TrueNasSettingChange> changes) => {
  for (final change in changes) change.field.key: change.after,
};

/// The changes the server did not keep: each field that reads back different
/// from what was sent, mapped to what it holds now.
Map<String, Object?> keptSettings({
  required List<TrueNasSettingChange> sent,
  required Map<String, Object?> readBack,
}) => {
  for (final change in sent)
    if (!sameSetting(change.field.valueIn(readBack), change.after))
      change.field.key: change.field.valueIn(readBack),
};

/// The consequence sentences of the changed fields, each once, in the order
/// the fields appear. Two fields that share a restart name it once.
List<String> settingConsequences(List<TrueNasSettingChange> changes) {
  final out = <String>[];
  for (final change in changes) {
    for (final sentence in change.field.consequences) {
      if (!out.contains(sentence)) out.add(sentence);
    }
  }
  return out;
}

/// What a value reads as in a row or a review, given the loaded choices. A
/// choice reads as its label; a switch as On or Off; an empty value as Not set.
String settingDisplay(
  TrueNasSettingField field,
  Object? value, {
  Iterable<TrueNasChoice> choices = const [],
}) {
  if (field is TrueNasToggleField) return value == true ? 'On' : 'Off';
  if (field is TrueNasChoiceField) {
    for (final choice in choices) {
      if (sameSetting(choice.value, value)) return choice.label;
    }
  }
  return settingText(value) ?? 'Not set';
}

/// Why an edited value cannot be saved, or `null` when it can. Required text
/// empty, or an integer that is not a whole number in its range.
String? settingProblem(TrueNasSettingField field, String? text) {
  if (field is TrueNasTextField) {
    if (field.requiredValue && (text == null || text.trim().isEmpty)) {
      return 'Required';
    }
    return null;
  }
  if (field is TrueNasIntField) {
    final number = int.tryParse(text?.trim() ?? '');
    if (number == null || number < field.min || number > field.max) {
      return 'Enter a whole number from ${field.min} to ${field.max}';
    }
  }
  return null;
}
