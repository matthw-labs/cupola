import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/npm/domain/models/npm_models.dart';
import 'package:cupola/features/npm/domain/npm_save_verdict.dart';

void main() {
  NpmProxyHost host({required bool enabled, required bool online}) =>
      NpmProxyHost.fromJson({
        'id': 1,
        'enabled': enabled,
        'meta': {'nginx_online': online, 'nginx_err': null},
      });

  test('only the host read again says what nginx did', () {
    expect(NpmSaveVerdict.of(null), NpmSaveVerdict.unknown);
    expect(
      NpmSaveVerdict.of(host(enabled: true, online: true)),
      NpmSaveVerdict.loaded,
    );
    expect(
      NpmSaveVerdict.of(host(enabled: true, online: false)),
      NpmSaveVerdict.refused,
    );
  });

  test('a host that is off was given to nginx neither way', () {
    for (final online in [true, false]) {
      expect(
        NpmSaveVerdict.of(host(enabled: false, online: online)),
        NpmSaveVerdict.hostOff,
      );
    }
  });
}
