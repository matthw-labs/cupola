import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_config_screens.dart';

TrueNasSettingField _field(List<TrueNasSettingSection> sections, String key) =>
    sections
        .expand((section) => section.fields)
        .singleWhere((field) => field.key == key);

bool _hasKey(List<TrueNasSettingSection> sections, String key) => sections
    .expand((section) => section.fields)
    .any((field) => field.key == key);

void main() {
  group('Advanced syslog server', () {
    test('25.04 string shape is an editable text field', () {
      final sections = trueNasAdvancedSections({'syslogserver': 'log.lan:514'});
      final field = _field(sections, 'syslogserver');
      expect(field, isA<TrueNasTextField>());
      expect(field.valueIn({'syslogserver': 'log.lan:514'}), 'log.lan:514');
      expect(_hasKey(sections, 'syslogservers'), isFalse);
    });

    test('25.10 list shape is read only, hosts joined with transports', () {
      final config = <String, Object?>{
        'syslogservers': [
          {'host': '10.0.0.5', 'transport': 'UDP'},
          {'host': 'log.lan', 'transport': 'TLS'},
        ],
      };
      final sections = trueNasAdvancedSections(config);
      final field = _field(sections, 'syslogservers');
      expect(field, isA<TrueNasReadOnlyField>());
      expect(field.valueIn(config), '10.0.0.5\nlog.lan\u00A0· TLS');
      expect(_hasKey(sections, 'syslogserver'), isFalse);
    });

    test('an empty 25.10 list reads as no value', () {
      final config = <String, Object?>{'syslogservers': <Object?>[]};
      final field = _field(trueNasAdvancedSections(config), 'syslogservers');
      expect(field.valueIn(config), isNull);
    });

    test('neither key gives no syslog row', () {
      final sections = trueNasAdvancedSections(const {});
      expect(_hasKey(sections, 'syslogserver'), isFalse);
      expect(_hasKey(sections, 'syslogservers'), isFalse);
    });
  });

  test('Advanced log level offers the eight levels in order', () async {
    final field = _field(trueNasAdvancedSections(const {}), 'sysloglevel');
    expect(field, isA<TrueNasChoiceField>());
    final choices = await (field as TrueNasChoiceField).loadChoices();
    expect(choices.map((c) => c.value), [
      'F_EMERG',
      'F_ALERT',
      'F_CRIT',
      'F_ERR',
      'F_WARNING',
      'F_NOTICE',
      'F_INFO',
      'F_DEBUG',
    ]);
    expect(choices.last.label, 'Debug');
  });

  test('Advanced message of the day is a message', () {
    final field = _field(trueNasAdvancedSections(const {}), 'motd');
    expect(field, isA<TrueNasTextField>());
    expect((field as TrueNasTextField).kind, TrueNasTextKind.message);
  });

  test('Advanced syslog server and Email server are addresses', () {
    expect(
      (_field(
                trueNasAdvancedSections(const {'syslogserver': ''}),
                'syslogserver',
              )
              as TrueNasTextField)
          .kind,
      TrueNasTextKind.address,
    );
    expect(
      (_field(trueNasEmailSections(), 'outgoingserver') as TrueNasTextField)
          .kind,
      TrueNasTextKind.address,
    );
  });

  test('Email From is an email address', () {
    expect(
      (_field(trueNasEmailSections(), 'fromemail') as TrueNasTextField).kind,
      TrueNasTextKind.email,
    );
  });

  group('Email password', () {
    const secret = 'hunter2';

    test('reads as Set or Not set, never the value', () {
      final field = _field(trueNasEmailSections(), 'pass');
      expect(field, isA<TrueNasReadOnlyField>());
      expect(field.valueIn({'pass': secret}), 'Set');
      expect(field.valueIn({'pass': ''}), 'Not set');
      expect(field.valueIn(const {}), 'Not set');
    });

    test('no editable field writes the password', () {
      final sections = trueNasEmailSections();
      for (final section in sections) {
        for (final field in section.fields) {
          if (field.key == 'pass') {
            expect(field, isA<TrueNasReadOnlyField>());
          }
        }
      }
      final changes = settingChanges(
        fields: sections.expand((s) => s.fields),
        held: {'pass': secret},
        edited: {'pass': 'other'},
      );
      expect(changes, isEmpty);
    });

    test('no field output contains the password except as Set', () {
      final config = {'pass': secret};
      for (final section in trueNasEmailSections()) {
        for (final field in section.fields) {
          final shown = field.valueIn(config);
          expect(shown.toString().contains(secret), isFalse);
        }
      }
    });
  });

  test('Email port is a whole number from 1 to 65535', () {
    final field = _field(trueNasEmailSections(), 'port');
    expect(field, isA<TrueNasIntField>());
    final intField = field as TrueNasIntField;
    expect(intField.min, 1);
    expect(intField.max, 65535);
  });

  test('Email security offers PLAIN, SSL and TLS', () async {
    final field = _field(trueNasEmailSections(), 'security');
    final choices = await (field as TrueNasChoiceField).loadChoices();
    expect(choices.map((c) => c.value), ['PLAIN', 'SSL', 'TLS']);
  });
}
