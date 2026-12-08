import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/truenas/data/truenas_ws_client.dart';

// The `error` object of a JSON-RPC reply, as the middleware writes it when a
// `*.update` is refused for its attributes (`ws_handler/rpc.py`): `extra` is a
// list of `[attribute, message, errno]`.
Map<String, Object?> _envelope({
  required String reason,
  required Object? extra,
  int errno = 22,
  String errname = 'EINVAL',
}) => {
  'code': -32602,
  'message': 'Invalid params',
  'data': {
    'error': errno,
    'errname': errname,
    'reason': reason,
    if (extra != 'absent') 'extra': extra,
  },
};

void main() {
  group('field errors from data.extra', () {
    test('a 25.10 pydantic error keeps the wrapper in attribute and '
        'the last segment as field', () {
      final error = trueNasRpcError(
        _envelope(
          reason:
              '[EINVAL] general_settings.ui_httpsport: Input should be a '
              'valid integer\n',
          extra: [
            [
              'general_settings.ui_httpsport',
              'Input should be a valid integer',
              22,
            ],
          ],
        ),
        method: 'system.general.update',
      );

      expect(error.fieldErrors, hasLength(1));
      final field = error.fieldErrors.single;
      expect(field.attribute, 'general_settings.ui_httpsport');
      expect(field.field, 'ui_httpsport');
      expect(field.message, 'Input should be a valid integer');
      expect(field.errno, 22);
      // The sentence the app already shows is unchanged.
      expect(
        error.message,
        startsWith('[EINVAL] general_settings.ui_httpsport'),
      );
    });

    test('a 25.04 plugin error keeps the schema prefix from dict_schema', () {
      final error = trueNasRpcError(
        _envelope(
          reason: '[EINVAL] ssh_update.tcpport: Port out of range\n',
          extra: [
            ['ssh_update.tcpport', 'Port out of range', 22],
          ],
        ),
        method: 'ssh.update',
      );

      final field = error.fieldErrors.single;
      expect(field.attribute, 'ssh_update.tcpport');
      expect(field.field, 'tcpport');
      expect(field.message, 'Port out of range');
    });

    test('a bare 25.10 plugin attribute is its own field', () {
      final error = trueNasRpcError(
        _envelope(
          reason: '[EINVAL] ui_port: Port is already in use\n',
          extra: [
            ['ui_port', 'Port is already in use', 22],
          ],
        ),
        method: 'system.general.update',
      );

      expect(error.fieldErrors.single.attribute, 'ui_port');
      expect(error.fieldErrors.single.field, 'ui_port');
    });

    test('several errors in one reply all come through, in order', () {
      final error = trueNasRpcError(
        _envelope(
          reason: 'two lines',
          extra: [
            ['general_settings.ui_httpsport', 'Input should be valid', 22],
            ['data.tcpport', 'Port out of range', 22],
            ['general_settings.ui_port', 'Port is already in use', 22],
          ],
        ),
        method: 'system.general.update',
      );

      expect(error.fieldErrors.map((f) => f.field), [
        'ui_httpsport',
        'tcpport',
        'ui_port',
      ]);
    });

    test('malformed entries are skipped and never throw', () {
      late TrueNasRpcException error;
      expect(
        () => error = trueNasRpcError(
          _envelope(
            reason: '[EINVAL] ...',
            extra: [
              ['lonely'], // too short
              'not a list', // not a list
              [1, 'number attribute'], // non-string attribute
              ['a.b', 7], // non-string message
              ['trailing.', 'no field'], // names no field
              ['ok.field', 'kept, errno a string', '22'], // errno dropped
              ['ok.two', 'kept with errno', 5],
              null,
            ],
          ),
          method: 'mail.update',
        ),
        returnsNormally,
      );

      expect(error.fieldErrors, hasLength(2));
      expect(error.fieldErrors[0].field, 'field');
      expect(error.fieldErrors[0].errno, isNull);
      expect(error.fieldErrors[1].field, 'two');
      expect(error.fieldErrors[1].errno, 5);
    });

    test('extra that is not a list is ignored', () {
      for (final extra in <Object?>[
        'oops',
        {'a': 'b'},
        3,
        null,
      ]) {
        final error = trueNasRpcError(
          _envelope(reason: 'r', extra: extra),
          method: 'mail.update',
        );
        expect(error.fieldErrors, isEmpty, reason: 'extra: $extra');
      }
    });

    test('an error without extra has no field errors and is unchanged', () {
      final error = trueNasRpcError(
        _envelope(
          reason: '[EACCES] Not authorized',
          extra: 'absent',
          errno: 13,
          errname: 'EACCES',
        ),
        method: 'pool.dataset.delete',
      );

      expect(error.fieldErrors, isEmpty);
      expect(error.forbidden, isTrue);
      expect(error.message, '[EACCES] Not authorized');
    });

    test('an error with no data object has no field errors', () {
      final error = trueNasRpcError({
        'code': -32600,
        'message': 'Invalid Request',
      }, method: 'pool.query');

      expect(error.fieldErrors, isEmpty);
      expect(error.message, 'Invalid Request');
    });

    test('toString names only the attribute and the server message', () {
      const field = TrueNasFieldError(
        attribute: 'general_settings.ui_httpsport',
        field: 'ui_httpsport',
        message: 'Input should be a valid integer',
        errno: 22,
      );

      expect(
        field.toString(),
        'TrueNasFieldError: general_settings.ui_httpsport: '
        'Input should be a valid integer',
      );
      final rpc = trueNasRpcError(
        _envelope(
          reason: '[EINVAL] ssh_update.tcpport: Port out of range\n',
          extra: [
            ['ssh_update.tcpport', 'Port out of range', 22],
          ],
        ),
        method: 'ssh.update',
      );
      expect(
        rpc.toString(),
        'TrueNasException: [EINVAL] ssh_update.tcpport: Port out of range\n',
      );
    });
  });
}
