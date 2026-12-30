/// Whose requests the requester's calendar shows when the app does not hold
/// the id of its own account.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/capability/role_gate_provider.dart';
import 'package:cupola/features/discover/domain/seerr_permission.dart';
import 'package:cupola/features/discover/presentation/library_calendar_provider.dart';

import '../../../test_helpers/profiles/profiles.dart';

void main() {
  final now = DateTime(2026, 9, 29, 20, 53);

  /// Anna, who may see everybody's requests: her Seerr lists the whole
  /// household's, so only her id tells hers apart.
  final account = WorldSeerrUsers.annaLocal.withPermissions(
    SeerrPermission.request.value | SeerrPermission.requestView.value,
  );
  final profile = Profiles.p2.withConnection(
    WorldConnections.seerr.withSeerrAccount(account),
  );

  Future<List<String>> titles({
    Object? id = _saved,
    void Function(ProfileNetwork network)? before,
  }) async {
    final harness = await ProfileHarness.start(
      profile,
      now: now,
      overrides: [
        calendarClockProvider.overrideWithValue(() => now),
        if (id != _saved)
          seerrAccountUserIdProvider.overrideWith((ref, _) => id as int?),
      ],
    );
    before?.call(harness.network);
    final container = harness.container(retry: (_, _) => null);
    final sub = container.listen(requesterCalendarProvider, (_, _) {});
    try {
      final calendar = await container.read(requesterCalendarProvider.future);
      return [for (final event in calendar.events) event.title];
    } finally {
      sub.close();
    }
  }

  test('hers alone, with the id her account was saved with', () async {
    expect(await titles(), isNotEmpty);
  });

  // 0 is what an account saved without its id reads as.
  for (final id in [null, 0]) {
    test('id $id: Seerr is asked who she is, and nobody else\'s '
        'requests are shown', () async {
      final hers = await titles();
      expect(await titles(id: id), hers);
    });

    test('id $id, and Seerr does not say who she is: the calendar '
        'fails rather than claim she has none', () async {
      await expectLater(
        titles(
          id: id,
          before: (network) => network.on(
            WorldIds.seerr,
            'GET',
            '/api/v1/auth/me',
            (_) => NetworkReply.json(const {'displayName': 'Anna'}),
          ),
        ),
        throwsFormatException,
      );
    });
  }
}

const _saved = Object();
