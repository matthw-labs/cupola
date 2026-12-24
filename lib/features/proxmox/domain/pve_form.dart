/// The model of a Proxmox form: what each field is, what the server holds for
/// it, which of them changed and what a save sends. Pure: no widget, no client.
///
/// Proxmox has some seventy things one can create and edit, and they differ in
/// their fields, not in how they are edited. So each is a declaration
/// ([PveForm]), one page draws them all, and one test holds every declaration
/// against Proxmox's own description of its API.
///
/// Every value is text, as Proxmox itself keeps them, a flag being `1` or `0`.
/// A null is a setting that is not set, where the server's default stands.
library;

import 'package:flutter/foundation.dart' show immutable;

import 'package:cupola/core/utils/date_format.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/features/proxmox/domain/pve_property.dart';

/// A form's values, by [PveField.id].
typedef PveValues = Map<String, String?>;

/// When a field is there: always, or only while creating or editing.
enum PveOn { both, create, edit }

/// A field that is shown while another one holds one of [values].
@immutable
class PveWhen {
  const PveWhen(this.id, this.values);

  final String id;
  final List<String?> values;

  bool holds(PveValues all) => values.contains(all[id]);
}

/// One setting of a form.
@immutable
sealed class PveField {
  const PveField(
    this.key,
    this.label, {
    this.part,
    this.help,
    this.required = false,
    this.on = PveOn.both,
    this.types = const [],
    this.when,
    this.advanced = false,
    this.initial,
    this.consequence,
  });

  /// Proxmox's name for the parameter. One that starts with `:` is a question
  /// of the form alone, which [PveForm.compose] turns into something Proxmox
  /// takes.
  final String key;

  /// The part of it, for a setting that is a property string (`bridge` of
  /// `net0`).
  final String? part;
  final String label;

  /// One line under the field, for what the label cannot say.
  final String? help;
  final bool required;
  final PveOn on;

  /// The types of the thing that have this field. Empty for all of them.
  final List<String> types;
  final PveWhen? when;

  /// Whether it waits under `Advanced`.
  final bool advanced;

  /// What a new thing starts with.
  final String? initial;

  /// What changing it does beyond the setting itself, said in the review.
  final String? consequence;

  String get id => part == null ? key : '$key.$part';

  /// Whether it belongs to the form alone.
  bool get isLocal => key.startsWith(':');

  /// Whether the form asks for it now.
  bool shownFor(PveValues values, {required bool creating, String? type}) =>
      switch (on) {
        PveOn.both => true,
        PveOn.create => creating,
        PveOn.edit => !creating,
      } &&
      (types.isEmpty || types.contains(type)) &&
      (when?.holds(values) ?? true);

  /// [value] as it is compared: an empty text is one that is not set.
  String? settled(String? value) =>
      value == null || value.isEmpty ? null : value;

  /// Why [value] cannot be sent, or null when it can.
  String? problem(String? value) =>
      required && settled(value) == null ? 'Required' : null;

  /// What a review and a row say of [value].
  String shown(String? value) => settled(value) ?? 'Not set';
}

/// What a text field takes, which sets its keyboard and its typing aids.
enum PveTextKind {
  /// A name or a word of Proxmox's own: no correction, no capitals.
  plain,

  /// An address or a host name.
  address,
  email,

  /// Prose, on several lines.
  notes,

  /// A key, a certificate, a list with one entry on each line.
  block,

  /// Never shown back: Proxmox does not give it, and neither does the page.
  secret,
}

final class PveText extends PveField {
  const PveText(
    super.key,
    super.label, {
    super.part,
    super.help,
    super.required,
    super.on,
    super.types,
    super.when,
    super.advanced,
    super.initial,
    super.consequence,
    this.kind = PveTextKind.plain,
    this.list = false,
    this.hint,
    this.pattern,
    this.patternWords,
    this.unsetWords,
    this.readsBack = true,
  });

  final PveTextKind kind;

  /// Whether Proxmox takes a list here, which the field shows one to a line.
  final bool list;

  /// An example of what goes in.
  final String? hint;

  /// What a value has to look like, and the sentence when it does not.
  final String? pattern;
  final String? patternWords;

  /// What stands when nothing is set, such as `Anywhere`.
  final String? unsetWords;

  /// Whether Proxmox gives back what was written: of some it says the name
  /// alone.
  final bool readsBack;

  bool get multiline =>
      list || kind == PveTextKind.notes || kind == PveTextKind.block;

  @override
  String? problem(String? value) {
    final missing = super.problem(value);
    if (missing != null) return missing;
    final text = settled(value);
    if (text == null || pattern == null) return null;
    return RegExp(pattern!).hasMatch(text)
        ? null
        : patternWords ?? 'Proxmox does not take this value';
  }

  @override
  String shown(String? value) =>
      kind == PveTextKind.secret && settled(value) != null
      ? 'A new value'
      : settled(value) ?? unsetWords ?? 'Not set';
}

final class PveNumber extends PveField {
  const PveNumber(
    super.key,
    super.label, {
    super.part,
    super.help,
    super.required,
    super.on,
    super.types,
    super.when,
    super.advanced,
    super.initial,
    super.consequence,
    this.min,
    this.max,
    this.unit,
    this.decimal = false,
    this.hint,
    this.suggest,
  });

  final num? min;
  final num? max;

  /// Said after the figure: `MiB`, `seconds`.
  final String? unit;
  final bool decimal;

  /// What stands when nothing is set, such as `Unlimited`.
  final String? hint;

  /// A read whose answer a new thing starts from: the next free ID.
  final String? suggest;

  /// Whether it goes below zero.
  bool get isSigned => (min ?? 0) < 0;

  @override
  String? problem(String? value) {
    final missing = super.problem(value);
    if (missing != null) return missing;
    final text = settled(value)?.trim();
    if (text == null) return null;
    final number = decimal ? double.tryParse(text) : int.tryParse(text);
    if (number != null &&
        (min == null || number >= min!) &&
        (max == null || number <= max!)) {
      return null;
    }
    final kind = decimal ? 'a number' : 'a whole number';
    return switch ((min, max)) {
      (final low?, final high?) => 'Enter $kind from $low to $high',
      (final low?, null) => 'Enter $kind from $low up',
      (null, final high?) => 'Enter $kind up to $high',
      _ => 'Enter $kind',
    };
  }

  @override
  String shown(String? value) => switch (settled(value)) {
    final text? => unit == null ? text : '$text $unit',
    null => hint ?? 'Not set',
  };
}

final class PveFlag extends PveField {
  const PveFlag(
    super.key,
    super.label, {
    super.part,
    super.help,
    super.on,
    super.types,
    super.when,
    super.advanced,
    super.initial,
    super.consequence,
    this.fallback = false,
    this.inverted = false,
    this.yes = '1',
    this.no = '0',
  });

  /// What Proxmox does when the flag is not set.
  final bool fallback;

  /// Whether the switch says the opposite of the parameter: `Enabled` for
  /// `disable`.
  final bool inverted;

  /// How the two are written, where it is not `1` and `0`.
  final String yes;
  final String no;

  /// Whether the switch is on for [value].
  bool isOn(String? value) {
    final held = value == null
        ? fallback
        : value == yes || const {'1', 'true', 'yes', 'on'}.contains(value);
    return held != inverted;
  }

  /// What the switch writes.
  String textFor({required bool on}) => on != inverted ? yes : no;

  @override
  String? settled(String? value) => isOn(value) ? 'on' : 'off';

  @override
  String? problem(String? value) => null;

  @override
  String shown(String? value) => isOn(value) ? 'On' : 'Off';
}

/// A day something ends, which Proxmox keeps as seconds since 1970 and 0 for
/// never.
final class PveDay extends PveField {
  const PveDay(super.key, super.label, {super.help});

  /// The day [value] names, or null for never.
  DateTime? day(String? value) {
    final seconds = int.tryParse(settled(value) ?? '') ?? 0;
    return seconds <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  }

  /// [day] whole: what ends on it still works that day.
  String textFor(DateTime day) =>
      '${DateTime(day.year, day.month, day.day, 23, 59, 59).millisecondsSinceEpoch ~/ 1000}';

  @override
  String shown(String? value) => switch (day(value)) {
    final day? => formatIsoDay(day),
    null => 'Never',
  };
}

/// One value of a [PveChoice].
@immutable
class PveOption {
  const PveOption(this.value, [String? label, this.detail])
    : label = label ?? value;

  final String value;
  final String label;
  final String? detail;
}

/// Where the values of a choice are read from.
@immutable
class PveSource {
  const PveSource(
    this.path, {
    required this.value,
    this.label,
    this.detail,
    this.where = const {},
    this.except = const [],
    this.parameters = const {},
    this.volumes,
  });

  /// The volumes of one kind of content on every storage of the node: what an
  /// ISO or a template is picked from.
  const PveSource.volumes(String content)
    : path = '/nodes/{node}/storage',
      value = 'volid',
      label = null,
      detail = 'size',
      where = const {},
      except = const [],
      parameters = const {},
      volumes = content;

  /// A path under `/api2/json`, with the form's own values in braces
  /// (`/nodes/{node}/storage`).
  final String path;

  /// The key of a row that is the value, and the ones that say it to a person.
  final String value;
  final String? label;
  final String? detail;

  /// The rows to offer: the ones whose key says one of these. As in
  /// [parameters], a name in braces is one of the form's own values.
  final Map<String, List<String>> where;

  /// The values that are listed and cannot be chosen.
  final List<String> except;
  final Map<String, String> parameters;

  /// The content to list across storages, when that is what this is.
  final String? volumes;

  /// The ids it waits for before it can be asked.
  Iterable<String> get waitsFor =>
      [path, ...parameters.values].expand(pvePathNames);

  /// This source with the names in braces of what it asks and of the rows it
  /// keeps taken from [names].
  PveSource filledFrom(Map<String, String?> names) => PveSource(
    path,
    value: value,
    label: label,
    detail: detail,
    where: {
      for (final MapEntry(:key, value: said) in where.entries)
        key: [for (final one in said) _filled(one, names)],
    },
    except: except,
    parameters: {
      for (final MapEntry(:key, value: said) in parameters.entries)
        key: _filled(said, names),
    },
    volumes: volumes,
  );
}

final class PveChoice extends PveField {
  const PveChoice(
    super.key,
    super.label, {
    super.part,
    super.help,
    super.required,
    super.on,
    super.types,
    super.when,
    super.advanced,
    super.initial,
    super.consequence,
    this.options = const [],
    this.source,
    this.multiple = false,
    this.ordered = false,
    this.separator = ',',
    this.open = false,
    this.fallback,
    this.unset,
  });

  final List<PveOption> options;
  final PveSource? source;

  /// Whether several can be picked, and whether their order says something.
  final bool multiple;
  final bool ordered;
  final String separator;

  /// Whether a value that is not in the list can be typed.
  final bool open;

  /// The value that stands when none is set.
  final String? fallback;

  /// The words for that, when the fallback is not one of the values: `Any
  /// node`.
  final String? unset;

  List<String> split(String? value) => [
    for (final entry in (value ?? '').split(RegExp('[$separator;, ]')))
      if (entry.isNotEmpty) entry,
  ];

  @override
  String? settled(String? value) {
    if (multiple) {
      final picked = split(value);
      if (picked.isEmpty) return null;
      return (ordered ? picked : (picked..sort())).join(separator);
    }
    return super.settled(value) ?? fallback;
  }

  @override
  String? problem(String? value) => required && settled(value) == null
      ? multiple
            ? 'Pick at least one'
            : 'Required'
      : null;

  String wordFor(String value) =>
      options.where((option) => option.value == value).firstOrNull?.label ??
      value;

  @override
  String shown(String? value) {
    final held = settled(value);
    if (held == null) return unset ?? 'Not set';
    if (!multiple) return wordFor(held);
    return split(held).map(wordFor).join(ordered ? ', then ' : ', ');
  }
}

/// A titled group of fields.
@immutable
class PveSection {
  const PveSection(this.title, this.fields, {this.note});

  final String title;
  final List<PveField> fields;

  /// A sentence under the title, for what the whole group is about.
  final String? note;
}

/// One type of a thing that comes in several: a storage can be `nfs`.
@immutable
class PveType {
  const PveType(this.value, this.label, [this.detail]);

  final String value;
  final String label;
  final String? detail;
}

/// How a setting that was set goes back to not being set.
enum PveClear {
  /// Its name goes in `delete`.
  named,

  /// Its name goes in `delete`, which here is a list.
  namedInList,

  /// It is sent empty.
  empty,
}

/// The last word on a body before it goes: turns the form's own questions into
/// parameters. The type that was chosen is among the values, as `:type`.
typedef PveCompose =
    Map<String, Object?> Function(
      Map<String, Object?> body,
      PveValues values, {
      required bool creating,
    });

/// What a form edits: the fields and how they are written. Where it is sent is
/// the caller's.
@immutable
class PveForm {
  const PveForm({
    required this.sections,
    this.types = const [],
    this.typeKey = 'type',
    this.sendsType = true,
    this.clear = PveClear.named,
    this.always = const [],
    this.compose,
    this.warning,
  });

  final List<PveSection> sections;

  /// The types to choose from before anything else, empty for a thing that has
  /// only one.
  final List<PveType> types;

  /// The parameter the type is sent as.
  final String typeKey;

  /// Whether creating sends it: some paths say it instead.
  final bool sendsType;
  final PveClear clear;

  /// The parameters Proxmox wants again on every save.
  final List<String> always;

  /// Turns the form's own questions into parameters, once the body is built.
  final PveCompose? compose;

  /// What the review warns of, for a save that cannot be taken back from here.
  final String? warning;

  Iterable<PveField> get fields => sections.expand((section) => section.fields);
}

/// What the server holds for the fields of [form], out of [row].
PveValues pveHeld(PveForm form, Map<String, Object?> row) => {
  for (final field in form.fields) field.id: pveHeldText(field, row),
};

/// What [row] says for [field].
String? pveHeldText(PveField field, Map<String, Object?> row) {
  if (field.isLocal) return stringOrNull(row[field.key]) ?? field.initial;
  final raw = row[field.key];
  if (field.part case final part?) {
    return pvePropertyParts(field.key, pveSettingText(raw))[part];
  }
  if (field is PveText && field.list && raw is Iterable) {
    return raw.isEmpty ? null : raw.map(pveSettingText).nonNulls.join('\n');
  }
  return pveSettingText(raw);
}

/// A value of Proxmox's JSON as the text it is written as. Newer releases give
/// some property strings already taken apart, and they are put back together.
String? pveSettingText(Object? value) => switch (value) {
  null => null,
  bool() => value ? '1' : '0',
  Map() => [
    for (final entry in value.entries)
      '${entry.key}=${pveSettingText(entry.value) ?? ''}',
  ].join(','),
  Iterable() => value.map(pveSettingText).nonNulls.join(','),
  _ => '$value',
};

/// One field whose value differs from the held one.
@immutable
class PveChange {
  const PveChange(this.field, {required this.before, required this.after});

  final PveField field;
  final String? before;
  final String? after;
}

/// The fields of [form] that [values] changes, as the form shows them.
List<PveChange> pveChanges({
  required PveForm form,
  required PveValues held,
  required PveValues values,
  String? type,
}) => [
  for (final field in form.fields)
    if (field.shownFor(values, creating: false, type: type))
      if (field.settled(held[field.id]) != field.settled(values[field.id]))
        PveChange(field, before: held[field.id], after: values[field.id]),
];

/// The problems of [values], by field id, for the fields that are shown.
Map<String, String> pveProblems({
  required PveForm form,
  required PveValues values,
  required bool creating,
  String? type,
}) => {
  for (final field in form.fields)
    if (field.shownFor(values, creating: creating, type: type))
      field.id: ?field.problem(values[field.id]),
};

/// What creating sends: every field that was given a value.
Map<String, Object?> pveCreateBody({
  required PveForm form,
  required PveValues values,
  String? type,
}) {
  final body = <String, Object?>{
    if (type != null && form.sendsType) form.typeKey: type,
  };
  final properties = <String, Map<String, String>>{};
  for (final field in form.fields) {
    if (field.isLocal) continue;
    if (!field.shownFor(values, creating: true, type: type)) continue;
    final value = values[field.id];
    if (value == null || value.isEmpty) continue;
    if (field.part case final part?) {
      (properties[field.key] ??= {})[part] = _part(value);
    } else {
      body[field.key] = _wire(field, value);
    }
  }
  for (final MapEntry(:key, :value) in properties.entries) {
    // A disk that is not there yet has no volume to start with: the form's
    // own last word puts it there.
    if (_stands(key, value) ||
        form.compose != null && _made.contains(pveSettingFamily(key))) {
      body[key] = pvePropertyText(key, value);
    }
  }
  return form.compose?.call(body, {...values, ':type': type}, creating: true) ??
      body;
}

/// What a save sends: the changed settings, and the names of the ones that
/// were cleared. A property string goes whole, with the parts nobody touched
/// as they were in [row].
Map<String, Object?> pveSaveBody({
  required PveForm form,
  required Map<String, Object?> row,
  required PveValues values,
  String? type,
}) {
  final held = pveHeld(form, row);
  final changes = pveChanges(
    form: form,
    held: held,
    values: values,
    type: type,
  );
  if (changes.isEmpty) return const {};
  final body = <String, Object?>{};
  final cleared = <String>[];
  final properties = <String, Map<String, String>>{};
  for (final change in changes) {
    final field = change.field;
    if (field.isLocal) continue;
    final value = change.after;
    final empty = value == null || value.isEmpty;
    if (field.part case final part?) {
      final parts = properties[field.key] ??= pvePropertyParts(
        field.key,
        pveSettingText(row[field.key]),
      );
      if (empty) {
        parts.remove(part);
      } else {
        parts[part] = _part(value);
      }
    } else if (empty) {
      cleared.add(field.key);
    } else {
      body[field.key] = _wire(field, value);
    }
  }
  for (final MapEntry(:key, :value) in properties.entries) {
    if (_stands(key, value)) {
      body[key] = pvePropertyText(key, value);
    } else {
      cleared.add(key);
    }
  }
  for (final key in form.always) {
    if (body.containsKey(key) || cleared.contains(key)) continue;
    final value = pveSettingText(row[key]);
    if (value != null) body[key] = value;
  }
  if (cleared.isNotEmpty) {
    switch (form.clear) {
      case PveClear.named:
        body['delete'] = cleared.join(',');
      case PveClear.namedInList:
        body['delete'] = cleared;
      case PveClear.empty:
        for (final key in cleared) {
          body[key] = '';
        }
    }
  }
  if (row['digest'] case final String digest when digest.isNotEmpty) {
    body['digest'] = digest;
  }
  return form.compose?.call(body, {
        ...values,
        ':type': type,
      }, creating: false) ??
      body;
}

/// Whether a property string says anything: one that has to start with
/// something (a disk's volume, a card's model) is nothing without it.
bool _stands(String key, Map<String, String> parts) {
  if (parts.isEmpty) return false;
  final family = pveSettingFamily(key);
  return !_needsLead.contains(family) ||
      parts.containsKey(kPvePropertyLeads[family]);
}

const _needsLead = {
  'acmedomain',
  'efidisk',
  'ide',
  'machine',
  'mp',
  'rng',
  'rootfs',
  'sata',
  'scsi',
  'tpmstate',
  'virtio',
  'virtiofs',
  'wakeonlan',
};

/// The disks a form can ask for, whose volume Proxmox makes.
const _made = {
  'efidisk',
  'ide',
  'mp',
  'rootfs',
  'sata',
  'scsi',
  'tpmstate',
  'virtio',
};

Object _wire(PveField field, String value) => field is PveText && field.list
    ? [
        for (final line in value.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ]
    : field is PveText && field.kind != PveTextKind.notes
    ? value.trim()
    : value;

/// A comma would end the part it is in.
String _part(String value) => value.trim().replaceAll(',', ';');

/// The changes the server did not keep, by field id: the ones that read back
/// different from what was sent.
Map<String, String?> pveKept({
  required List<PveChange> sent,
  required PveValues readBack,
}) => {
  for (final change in sent)
    if (!_unreadable(change.field) &&
        change.field.settled(readBack[change.field.id]) !=
            change.field.settled(_asSent(change.field, change.after)))
      change.field.id: readBack[change.field.id],
};

/// [value] as it was sent, which is what comes back: without the spaces around
/// it, without the empty lines of a list.
String? _asSent(PveField field, String? value) => value == null
    ? null
    : field.part != null
    ? _part(value)
    : switch (_wire(field, value)) {
        final List<String> lines => lines.join('\n'),
        final other => '$other',
      };

/// What is never read back as it was written, so what it says then is no
/// answer.
bool _unreadable(PveField field) =>
    field.isLocal ||
    field is PveText && (field.kind == PveTextKind.secret || !field.readsBack);

/// What the review says under the changes, each sentence once.
List<String> pveConsequences(List<PveChange> changes) => [
  ...{for (final change in changes) ?change.field.consequence},
];

// ─── Paths ──────────────────────────────────────────────────────────────────

final RegExp _pathName = RegExp(r'\{([^}]+)\}');

/// The names in braces of a path template.
Iterable<String> pvePathNames(String template) =>
    _pathName.allMatches(template).map((match) => match.group(1)!);

/// [template] with each name in braces taken from [values], or null while one
/// of them is missing.
String? pvePath(String template, Map<String, String?> values) {
  for (final name in pvePathNames(template)) {
    if ((values[name] ?? '').isEmpty) return null;
  }
  return template.replaceAllMapped(
    _pathName,
    (match) => Uri.encodeComponent(values[match.group(1)!]!),
  );
}

/// [body] without what the path [template] already says: Proxmox refuses a
/// parameter it is given twice.
Map<String, Object?> pveBodyFor(String template, Map<String, Object?> body) {
  final said = pvePathNames(template).toSet();
  return {
    for (final MapEntry(:key, :value) in body.entries)
      if (!said.contains(key)) key: value,
  };
}

/// [body] with the values in braces of its keys and texts filled in. A
/// parameter that is only a name nobody gave is left out: a comment that is
/// not there, never the braces.
Map<String, Object?> pveFilled(
  Map<String, Object?> body,
  Map<String, String?> values,
) => {
  for (final MapEntry(:key, :value) in body.entries)
    if (value is! String || !_isMissing(value, values))
      _filled(key, values): value is String ? _filled(value, values) : value,
};

String _filled(String text, Map<String, String?> values) =>
    text.replaceAllMapped(
      _pathName,
      (match) => values[match.group(1)!] ?? match.group(0)!,
    );

/// Whether [text] is one name in braces and [values] has nothing for it.
bool _isMissing(String text, Map<String, String?> values) {
  final match = _pathName.matchAsPrefix(text);
  return match != null &&
      match.end == text.length &&
      values[match.group(1)!] == null;
}

/// The rows of a read, whatever shape it came in: a list of maps, a list of
/// words, or a map of maps.
List<Map<String, dynamic>> pveRows(Object? body) => switch (body) {
  final List<dynamic> list => [
    for (final entry in list)
      if (mapOrNull(entry) case final row?) row else {'value': '$entry'},
  ],
  _ => const [],
};
