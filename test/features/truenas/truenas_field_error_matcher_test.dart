import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/data/truenas_ws_client.dart';

// The `error` object of a JSON-RPC reply to a refused `*.update`, as the
// middleware writes it (`ws_handler/rpc.py`): `extra` holds
// `[attribute, message, errno]` triples. The attributes below are the shapes
// the source produces: pydantic's `general_settings.<field>` on 25.10, the
// plugin check's bare `ui_port`, and 25.04's `ssh_update.<field>`.
Map<String, Object?> _refusal(List<List<Object?>> extra) => {
  'code': -32602,
  'message': 'Invalid params',
  'data': {
    'error': 22,
    'errname': 'EINVAL',
    'reason': '[EINVAL] ${extra.map((e) => e[0]).join(', ')}\n',
    'extra': extra,
  },
};

TrueNasFieldError _error(String attribute) => TrueNasFieldError(
  attribute: attribute,
  field: attribute.split('.').last,
  message: 'refused',
);

void main() {
  group('fieldErrorFor', () {
    test('matches a field behind the 25.10 general_settings wrapper', () {
      final errors = [_error('general_settings.ui_httpsport')];
      expect(
        fieldErrorFor(errors, 'ui_httpsport')?.attribute,
        'general_settings.ui_httpsport',
      );
    });

    test('matches a field behind the 25.04 plugin schema prefix', () {
      final errors = [_error('ssh_update.tcpport')];
      expect(fieldErrorFor(errors, 'tcpport'), isNotNull);
    });

    test('matches a field behind a data wrapper', () {
      expect(fieldErrorFor([_error('data.kbdmap')], 'kbdmap'), isNotNull);
    });

    test('matches a bare attribute, as a 25.10 plugin check sends it', () {
      final errors = [_error('ui_port')];
      expect(fieldErrorFor(errors, 'ui_port')?.attribute, 'ui_port');
    });

    test('drops only one leading segment, so a nested path never matches '
        'a bare field of the same last name', () {
      final nested = [_error('general_settings.syslogservers.0.host')];
      expect(fieldErrorFor(nested, 'host'), isNull);
      expect(fieldErrorFor(nested, 'syslogservers.0.host'), isNotNull);
    });

    test('does not match a different field, or a prefix of one', () {
      final errors = [_error('general_settings.ui_httpsport')];
      expect(fieldErrorFor(errors, 'ui_port'), isNull);
      expect(fieldErrorFor(errors, 'httpsport'), isNull);
    });

    test('an empty list maps nothing', () {
      expect(fieldErrorFor(const [], 'ui_port'), isNull);
    });
  });

  group('unmappedFieldErrors', () {
    test('keeps the refusals no form field claims, in the order sent', () {
      final errors = [
        _error('general_settings.ui_httpsport'),
        _error('general_settings.unknown_option'),
        _error('ui_port'),
        _error('general_settings.another_unknown'),
      ];
      final unmapped = unmappedFieldErrors(errors, const [
        'ui_httpsport',
        'ui_port',
      ]);
      expect(unmapped.map((e) => e.attribute), [
        'general_settings.unknown_option',
        'general_settings.another_unknown',
      ]);
    });

    test('nothing is unmapped when every refusal has a field', () {
      expect(
        unmappedFieldErrors([_error('ui_port')], const ['ui_port']),
        isEmpty,
      );
    });
  });

  group('from a JSON-RPC frame', () {
    test('a 25.10 general refusal reaches its field and nothing else', () {
      final rpc = trueNasRpcError(
        _refusal([
          [
            'general_settings.ui_httpsport',
            'Input should be a valid integer',
            22,
          ],
          ['ui_port', 'Must be different from "ui_httpsport"', 22],
        ]),
        method: 'system.general.update',
      );

      expect(rpc.fieldErrors, hasLength(2));
      expect(
        fieldErrorFor(rpc.fieldErrors, 'ui_httpsport')?.message,
        'Input should be a valid integer',
      );
      expect(
        fieldErrorFor(rpc.fieldErrors, 'ui_port')?.message,
        'Must be different from "ui_httpsport"',
      );
      expect(fieldErrorFor(rpc.fieldErrors, 'timezone'), isNull);
    });

    test('a frame whose extra is not a triple list yields no field errors', () {
      final rpc = trueNasRpcError({
        'code': -32602,
        'message': 'Invalid params',
        'data': {'reason': '[EINVAL] x: y\n', 'extra': 'oops'},
      }, method: 'system.general.update');
      expect(rpc.fieldErrors, isEmpty);
    });
  });
}
