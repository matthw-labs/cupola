import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/tracearr/domain/models/tracearr_owner_session.dart';

/// A Tracearr-like connection signed in as its owner at [url].
ServiceInstance _tracearr(String url) => ServiceInstance(
  id: 'tracearr',
  service: ServiceKey.tracearr,
  url: url,
  owner: const TracearrOwnerSession(
    kind: TracearrOwnerKind.email,
    login: 'owner@example.test',
    token: 'bearer',
  ),
);

void main() {
  test('an address moved to another host clears the owner session', () {
    final moved = _tracearr(
      'https://tracearr.local',
    ).atAddress('https://192.168.1.40:3000');
    expect(moved.url, 'https://192.168.1.40:3000');
    expect(moved.owner, isNull);
  });

  test('an address on the same host keeps the owner session, whatever the '
      'scheme or port', () {
    final same = _tracearr(
      'https://192.168.1.40:3000',
    ).atAddress('http://192.168.1.40:8080');
    expect(same.url, 'http://192.168.1.40:8080');
    expect(same.owner?.isSignedIn, isTrue);
  });
}
