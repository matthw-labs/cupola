/// The form of a connection that signs in with a password and no username,
/// which is Deluge's Web UI: the fields it asks for, what a test of it says,
/// and what a save keeps.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/platform/local_network_access.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/presentation/service_settings_screen.dart';

import '../../../test_helpers/profiles/profiles.dart';

Future<(ProfileHarness, ProviderContainer)> _open(WidgetTester tester) async {
  final profile = Profiles.p1.withConnection(WorldConnections.deluge);
  final harness = await ProfileHarness.start(profile);
  final container = harness.container();
  await tester.binding.setSurfaceSize(const Size(430, 2600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.darkTheme(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ServiceSettingsScreen(
                  service: ServiceKey.deluge,
                  instanceId: WorldIds.deluge,
                  certificateProber: (_, {pinnedFingerprint = ''}) async =>
                      null,
                  localNetworkProbe: (_, {timeout = Duration.zero}) async =>
                      LocalNetworkAccess.unrestricted,
                ),
              ),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await harness.settle(tester);
  return (harness, container);
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _test(WidgetTester tester, ProfileHarness harness) async {
  await tester.ensureVisible(find.text('Test connection'));
  await tester.tap(find.text('Test connection'));
  await harness.settle(tester);
}

void main() {
  testWidgets('asks for the password alone, and says whose', (tester) async {
    final (harness, _) = await _open(tester);

    expect(_field('Password'), findsOneWidget);
    expect(_field('Username'), findsNothing);
    expect(_field('API Key'), findsNothing);
    expect(tester.widget<TextField>(_field('Password')).obscureText, isTrue);

    await harness.unmount(tester);
  });

  testWidgets('the password it is refused is named as a password', (
    tester,
  ) async {
    final (harness, _) = await _open(tester);
    harness.network.behave(WorldIds.deluge, ConnectionBehaviour.refusesKey);

    await _test(tester, harness);

    expect(
      find.textContaining(
        'Deluge answered, and does not accept this password.',
      ),
      findsOneWidget,
    );
    await harness.unmount(tester);
  });

  testWidgets('a new password is saved, and the client that held the old one '
      'goes', (tester) async {
    final (harness, container) = await _open(tester);
    final before = container.read(delugeClientProvider);

    await tester.enterText(_field('Password'), 'another');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await harness.settle(tester);

    final saved = container
        .read(currentSettingsProvider)
        .primaryOf(ServiceKey.deluge)!;
    expect(saved.credential, 'another');
    expect(saved.username, isEmpty);
    expect(container.read(delugeClientProvider), isNot(same(before)));
    await harness.unmount(tester);
  });
}
