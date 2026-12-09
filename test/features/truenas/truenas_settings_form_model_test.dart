import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';

Future<List<TrueNasChoice>> _none() async => const [];

final _fields = <TrueNasSettingField>[
  const TrueNasTextField(key: 'description', label: 'Description'),
  const TrueNasTextField(key: 'name', label: 'Name', requiredValue: true),
  const TrueNasIntField(key: 'port', label: 'Port', min: 1, max: 65535),
  TrueNasChoiceField(key: 'timezone', label: 'Time zone', loadChoices: _none),
  const TrueNasToggleField(key: 'ui_httpsredirect', label: 'Redirect'),
  TrueNasChoiceField(
    key: 'ui_certificate',
    label: 'Certificate',
    loadChoices: _none,
    readFrom: (c) {
      final value = c['ui_certificate'];
      return value is Map ? value['id'] : value;
    },
    consequences: const ['Restart.'],
  ),
  const TrueNasReadOnlyField(
    key: 'ui_httpsport',
    label: 'HTTPS port',
    webPath: '/ui/system/general',
  ),
];

final _held = <String, Object?>{
  'description': 'Home',
  'name': 'nas',
  'port': 80,
  'timezone': 'Europe/Rome',
  'ui_httpsredirect': false,
  'ui_certificate': {'id': 3, 'name': 'old'},
  'ui_httpsport': 443,
};

void main() {
  group('settingChanges and the patch', () {
    test('a patch holds only the changed keys', () {
      final changes = settingChanges(
        fields: _fields,
        held: _held,
        edited: {
          'description': 'Home',
          'name': 'nas',
          'port': 8080,
          'timezone': 'UTC',
          'ui_httpsredirect': false,
          'ui_certificate': 3,
        },
      );

      expect(settingPatch(changes), {'port': 8080, 'timezone': 'UTC'});
    });

    test('a cleared optional text is sent as null, not left out', () {
      final changes = settingChanges(
        fields: _fields,
        held: _held,
        edited: {'description': null},
      );

      expect(settingPatch(changes), {'description': null});
      expect(settingPatch(changes).containsKey('description'), isTrue);
    });

    test('an empty held text and a null edit are no change', () {
      final changes = settingChanges(
        fields: _fields,
        held: {..._held, 'description': ''},
        edited: {'description': null},
      );
      expect(changes, isEmpty);
    });

    test('the certificate compares by id, read from the nested object', () {
      final changes = settingChanges(
        fields: _fields,
        held: _held,
        edited: {'ui_certificate': 5},
      );

      expect(changes.single.before, 3);
      expect(settingPatch(changes), {'ui_certificate': 5});
    });

    test('a missing switch reads as off, so an off edit is no change', () {
      final changes = settingChanges(
        fields: _fields,
        held: {..._held}..remove('ui_httpsredirect'),
        edited: {'ui_httpsredirect': false},
      );
      expect(changes, isEmpty);
    });

    test('a read-only field never produces a change', () {
      final changes = settingChanges(
        fields: _fields,
        held: _held,
        edited: {'ui_httpsport': 8443},
      );
      expect(changes, isEmpty);
    });

    test('a field the form did not edit is not a change', () {
      final changes = settingChanges(
        fields: _fields,
        held: _held,
        edited: const {},
      );
      expect(changes, isEmpty);
    });
  });

  group('keptSettings', () {
    test(
      'a value that reads back different is reported with what it holds',
      () {
        final changes = settingChanges(
          fields: _fields,
          held: _held,
          edited: {'timezone': 'UTC', 'port': 8080},
        );
        final kept = keptSettings(
          sent: changes,
          readBack: {..._held, 'port': 8080, 'timezone': 'Europe/Rome'},
        );
        expect(kept, {'timezone': 'Europe/Rome'});
      },
    );

    test('a value that reads back as sent is not kept', () {
      final changes = settingChanges(
        fields: _fields,
        held: _held,
        edited: {'port': 8080},
      );
      expect(
        keptSettings(sent: changes, readBack: {..._held, 'port': 8080}),
        isEmpty,
      );
    });
  });

  test('consequences are each named once, in field order', () {
    final changes = settingChanges(
      fields: [
        const TrueNasToggleField(
          key: 'a',
          label: 'A',
          consequences: ['Restart.', 'Trust it.'],
        ),
        const TrueNasToggleField(
          key: 'b',
          label: 'B',
          consequences: ['Restart.'],
        ),
      ],
      held: const {'a': false, 'b': false},
      edited: const {'a': true, 'b': true},
    );
    expect(settingConsequences(changes), ['Restart.', 'Trust it.']);
  });

  group('settingDisplay', () {
    test('reads a switch as On or Off, a choice as its label', () {
      const toggle = TrueNasToggleField(key: 't', label: 'T');
      expect(settingDisplay(toggle, true), 'On');
      expect(settingDisplay(toggle, null), 'Off');

      final choice = TrueNasChoiceField(
        key: 'tz',
        label: 'Time zone',
        loadChoices: _none,
      );
      expect(
        settingDisplay(
          choice,
          'Europe/Rome',
          choices: const [TrueNasChoice('Europe/Rome', 'Rome')],
        ),
        'Rome',
      );
      expect(settingDisplay(choice, 'Unknown/Zone'), 'Unknown/Zone');
    });

    test('a cleared text reads as Cleared', () {
      const text = TrueNasTextField(key: 'd', label: 'D');
      expect(settingDisplay(text, ''), 'Cleared');
      expect(settingDisplay(text, null), 'Cleared');
    });
  });

  group('settingProblem', () {
    const name = TrueNasTextField(
      key: 'name',
      label: 'Name',
      requiredValue: true,
    );
    const port = TrueNasIntField(
      key: 'port',
      label: 'Port',
      min: 1,
      max: 65535,
    );

    test('a required text cannot be empty', () {
      expect(settingProblem(name, '   '), 'Required');
      expect(settingProblem(name, 'nas'), isNull);
    });

    test('an optional text may be empty', () {
      const optional = TrueNasTextField(key: 'd', label: 'D');
      expect(settingProblem(optional, ''), isNull);
    });

    test('an integer must be a whole number in its range', () {
      const message = 'Enter a whole number from 1 to 65535';
      expect(settingProblem(port, '0'), message);
      expect(settingProblem(port, '65536'), message);
      expect(settingProblem(port, 'abc'), message);
      expect(settingProblem(port, ''), message);
      expect(settingProblem(port, '443'), isNull);
    });
  });

  test('sameSetting treats null and the empty text as one value', () {
    expect(sameSetting(null, ''), isTrue);
    expect(sameSetting(5, '5'), isTrue);
    expect(sameSetting(null, 'x'), isFalse);
  });
}
