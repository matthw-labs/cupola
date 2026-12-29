/// A connection's form with its two addresses: the one at home and the
/// optional one away, each with its own Access; `http://` across the internet
/// refused in both; the test asking both and saying what each answered.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/home_names.dart';
import 'package:cupola/core/platform/local_network_access.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/core/widgets/failure_remedy.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_access.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/presentation/service_settings_screen.dart';

import '../../../test_helpers/home_names.dart';
import '../../../test_helpers/profiles/profiles.dart';

const _home = 'Address at home';
const _away = 'Address away\u00A0· optional';

/// Radarr's form on P3, pushed over a launcher so a save can pop.
Future<(ProfileHarness, ProviderContainer)> _pumpForm(
  WidgetTester tester, {
  ConfigProfile? profile,
  void Function(ProfileHarness harness)? network,
  List<Override> overrides = const [],
  bool focusAway = false,
  Future<void> Function(ProviderContainer container)? before,
}) async {
  final harness = await ProfileHarness.start(
    profile ?? Profiles.p3,
    overrides: overrides,
  );
  network?.call(harness);
  final container = harness.container();
  await before?.call(container);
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
                  service: ServiceKey.radarr,
                  instanceId: WorldIds.radarr,
                  focusAway: focusAway,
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

Future<void> _type(WidgetTester tester, String label, String text) async {
  await tester.enterText(_field(label), text);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Finder finder, ProfileHarness h) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await h.settle(tester);
}

ServiceInstance? _saved(ProviderContainer container) =>
    container.read(settingsProvider).instanceById(WorldIds.radarr);

/// P3 with Radarr's address away, [away].
ConfigProfile _withAway(String away) => Profiles.p3.withConnection(
  ProfileConnection(
    WorldConnections.radarr.instance.copyWith(
      away: ConnectionAddress(url: away),
    ),
  ),
);

const _onlyAtHomeNote =
    'Radarr has no address away, so Cupola reaches it only on your home '
    'Wi-Fi.';

/// The line under the address at home when it is a Tailscale one and there is
/// no address away: it answers from anywhere, so it needs none.
const _tailnetLine =
    'Tailscale reaches it from anywhere, so this address works away too.';

/// The line under the address away while the one at home can only be on the
/// local network, and while it answers from anywhere.
const _awayLocal =
    "Used when the home address doesn't answer. Leave it empty to reach Radarr "
    'only at home.';
const _awayAnywhere = "Used when the home address doesn't answer.";

const _sameAddress =
    'This is the address at home. With one address, Cupola uses it '
    'everywhere: leave this empty.';

const _refusedHome =
    "Cupola doesn't send your key over plain http across the internet. "
    'Use its https address.';
const _refusedAway =
    "Cupola doesn't send your key over plain http across the internet. "
    'Use its https address, or leave this empty.';

void main() {
  group('the two addresses', () {
    testWidgets('at home, then away and optional, each with its Access', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(tester);

      expect(_field(_home), findsOneWidget);
      expect(_field(_away), findsOneWidget);
      expect(
        find.text(
          "Used when the home address doesn't answer. Leave it empty to "
          'reach Radarr only at home.',
        ),
        findsOneWidget,
      );
      // At home, folded while nothing stands in front of the address.
      expect(find.bySemanticsLabel('Change access at home'), findsOneWidget);
      expect(find.bySemanticsLabel('Cloudflare Access'), findsNothing);
      // Away, no Access until there is an address to put it in front of.
      expect(find.bySemanticsLabel('Change access away'), findsNothing);
      expect(find.text('The same key at both addresses.'), findsNothing);

      await _type(tester, _away, 'https://radarr.example.net');
      expect(find.bySemanticsLabel('Change access away'), findsOneWidget);
      expect(
        find.textContaining('The same key at both addresses.'),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(_field(_home)).dy,
        lessThan(tester.getTopLeft(_field(_away)).dy),
      );

      await harness.unmount(tester);
    });

    testWidgets('the address away saves with its own Access, and the one at '
        'home keeps none', (tester) async {
      final (harness, container) = await _pumpForm(tester);

      await _type(tester, _away, 'https://radarr.example.net');
      await _tap(tester, find.bySemanticsLabel('Change access away'), harness);
      await _tap(tester, find.bySemanticsLabel('Cloudflare Access'), harness);
      await _type(tester, 'Client ID', 'abc.access');
      await _type(tester, 'Client secret', 'shh');
      await _tap(tester, find.text('Save'), harness);

      final saved = _saved(container)!;
      expect(saved.access, const NoAccess());
      expect(
        saved.away,
        const ConnectionAddress(
          url: 'https://radarr.example.net',
          access: CloudflareServiceToken(
            clientId: 'abc.access',
            clientSecret: 'shh',
          ),
        ),
      );

      await harness.unmount(tester);
    });

    testWidgets('emptied, the address away is forgotten', (tester) async {
      final (harness, container) = await _pumpForm(
        tester,
        profile: Profiles.p3.withConnection(
          ProfileConnection(
            WorldConnections.radarr.instance.copyWith(
              away: const ConnectionAddress(url: 'https://radarr.example.net'),
            ),
          ),
        ),
      );
      expect(
        tester.widget<TextField>(_field(_away)).controller!.text,
        'https://radarr.example.net',
      );

      await _type(tester, _away, '');
      await _tap(tester, find.text('Save'), harness);

      expect(_saved(container)!.away, isNull);

      await harness.unmount(tester);
    });

    testWidgets('the address away cannot be the one at home', (tester) async {
      final (harness, container) = await _pumpForm(tester);
      final home = _saved(container)!.url;

      await _type(tester, _away, home);
      await _tap(tester, find.text('Save'), harness);

      expect(find.text(_sameAddress), findsOneWidget);
      expect(_saved(container)!.away, isNull);

      await harness.unmount(tester);
    });
  });

  group('an address that answers from anywhere', () {
    testWidgets('a tailnet address says it works away too, and says it once '
        'an address away is typed', (tester) async {
      final (harness, _) = await _pumpForm(tester);
      expect(find.text(_tailnetLine), findsNothing);

      await _type(tester, _home, 'http://100.101.102.103:7878');
      expect(find.text(_tailnetLine), findsOneWidget);
      // The address away no longer says leaving it empty keeps Radarr at
      // home: that would deny the line above it.
      expect(find.text(_awayLocal), findsNothing);
      expect(find.text(_awayAnywhere), findsOneWidget);

      await _type(tester, _home, 'https://nas.tail1234.ts.net');
      expect(find.text(_tailnetLine), findsOneWidget);
      expect(find.text(_awayAnywhere), findsOneWidget);

      // A public name answers from anywhere too: no Tailscale line, and no
      // `only at home` under the address away either.
      await _type(tester, _home, 'https://radarr.example.com');
      expect(find.text(_tailnetLine), findsNothing);
      expect(find.text(_awayAnywhere), findsOneWidget);

      await _type(tester, _away, 'https://radarr.example.net');
      expect(find.text(_tailnetLine), findsNothing);

      await harness.unmount(tester);
    });

    testWidgets('a local address says nothing: it may really only be at '
        'home', (tester) async {
      final (harness, _) = await _pumpForm(tester);

      await _type(tester, _home, 'http://192.168.1.10:7878');
      expect(find.text(_tailnetLine), findsNothing);
      expect(find.text(_awayLocal), findsOneWidget);
      expect(
        find.text("Used on your home Wi-Fi. Radarr's default port is 7878."),
        findsOneWidget,
        reason: 'the field keeps its ordinary helper',
      );

      await harness.unmount(tester);
    });

    testWidgets('away from home, a tailnet-only connection is not said to be '
        'only at home', (tester) async {
      final (harness, _) = await _pumpForm(
        tester,
        profile: Profiles.p3.withConnection(
          ProfileConnection(
            WorldConnections.radarr.instance.copyWith(
              url: 'http://100.101.102.103:7878',
            ),
          ),
        ),
        overrides: [awayFromHomeProvider.overrideWithValue(true)],
      );

      expect(find.text(_onlyAtHomeNote), findsNothing);
      expect(find.text(_tailnetLine), findsOneWidget);

      await harness.unmount(tester);
    });
  });

  group('http across the internet', () {
    testWidgets('is refused at home: nothing saved, Save leads to the field, '
        'and Use https is the fix', (tester) async {
      final (harness, container) = await _pumpForm(tester);
      final before = _saved(container)!.url;

      await _type(tester, _home, 'http://radarr.example.com');
      expect(find.text(_refusedHome), findsOneWidget);
      expect(find.text('Use https'), findsOneWidget);

      await _tap(tester, find.text('Save'), harness);
      expect(_saved(container)!.url, before);
      expect(find.text('Use https'), findsOneWidget, reason: 'still here');
      expect(
        tester.widget<TextField>(_field(_home)).focusNode!.hasFocus,
        isTrue,
        reason: 'Save moves to the refused field',
      );

      await _tap(tester, find.text('Use https'), harness);
      expect(
        tester.widget<TextField>(_field(_home)).controller!.text,
        'https://radarr.example.com',
      );
      expect(find.text(_refusedHome), findsNothing);

      await harness.unmount(tester);
    });

    testWidgets('is refused away, where it can also be left empty', (
      tester,
    ) async {
      final (harness, container) = await _pumpForm(tester);

      await _type(tester, _away, 'http://radarr.example.com');
      expect(find.text(_refusedAway), findsOneWidget);
      await _tap(tester, find.text('Save'), harness);
      expect(_saved(container)!.away, isNull);

      await harness.unmount(tester);
    });

    testWidgets('is taken for a name that leads home, and saved as typed', (
      tester,
    ) async {
      final (harness, container) = await _pumpForm(
        tester,
        network: (h) {
          answerNames({
            'radarr.example.com': ['192.168.1.20'],
          });
          h.network.serveAlsoAt(
            WorldIds.radarr,
            'http://radarr.example.com:7878',
          );
        },
      );

      await _type(tester, _home, 'http://radarr.example.com:7878');
      // Refused until DNS has answered, once the typing pauses.
      expect(find.text(_refusedHome), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.text(_refusedHome), findsNothing);
      expect(find.text('Use https'), findsNothing);

      await _tap(tester, find.text('Test connection'), harness);
      expect(find.text('Answering'), findsOneWidget);
      await _tap(tester, find.text('Save'), harness);
      expect(_saved(container)!.url, 'http://radarr.example.com:7878');
      // Held from the save on, or away from home the key would leave with it.
      expect(
        HomeNames.isGuarded(Uri.parse('http://radarr.example.com:7878')),
        isTrue,
      );

      await harness.unmount(tester);
    });

    testWidgets('Save pressed at once waits for the answer', (tester) async {
      final (harness, container) = await _pumpForm(
        tester,
        network: (_) => answerNames({
          'radarr.example.com': ['192.168.1.20'],
        }),
      );

      await _type(tester, _away, 'http://radarr.example.com');
      await tester.tap(find.text('Save'));
      await harness.settle(tester);
      expect(_saved(container)!.away?.url, 'http://radarr.example.com');

      await harness.unmount(tester);
    });

    testWidgets('a name that leads outside too is refused', (tester) async {
      final (harness, container) = await _pumpForm(
        tester,
        network: (_) => answerNames({
          'radarr.example.com': ['192.168.1.20', '203.0.113.7'],
        }),
      );

      await _type(tester, _away, 'http://radarr.example.com');
      await _tap(tester, find.text('Save'), harness);
      expect(find.text(_refusedAway), findsWidgets);
      expect(_saved(container)!.away, isNull);

      await harness.unmount(tester);
    });

    testWidgets('a name saved at home is not refused away, where it does not '
        'lead home', (tester) async {
      final (harness, container) = await _pumpForm(
        tester,
        profile: _withAway('http://radarr.example.com'),
        network: (_) => HomeNames.hold(['radarr.example.com']),
      );

      expect(find.text(_refusedAway), findsNothing);
      await _type(tester, _home, 'http://radarr.home.arpa:7878');
      await _tap(tester, find.text('Save'), harness);
      expect(_saved(container)!.away?.url, 'http://radarr.example.com');
      expect(
        HomeNames.isGuarded(Uri.parse('http://radarr.example.com')),
        isTrue,
      );

      await harness.unmount(tester);
    });

    testWidgets('a tailnet address is not refused: WireGuard carries it', (
      tester,
    ) async {
      final (harness, container) = await _pumpForm(tester);

      await _type(tester, _away, 'http://100.101.102.103:7878');
      expect(find.text(_refusedAway), findsNothing);
      expect(find.text('Use https'), findsNothing);
      await _tap(tester, find.text('Save'), harness);
      expect(_saved(container)!.away?.url, 'http://100.101.102.103:7878');

      await harness.unmount(tester);
    });

    testWidgets('on the local network nothing is said', (tester) async {
      final (harness, _) = await _pumpForm(tester);

      await _type(tester, _home, 'http://192.168.1.20:7878');
      expect(find.text(_refusedHome), findsNothing);
      expect(find.text('Use https'), findsNothing);

      await harness.unmount(tester);
    });
  });

  group('the test asks both addresses', () {
    testWidgets('both answer: one panel for each, saying where', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(
        tester,
        network: (h) => h.network.serveAlsoAt(
          WorldIds.radarr,
          'https://radarr.example.net',
        ),
      );

      await _type(tester, _away, 'https://radarr.example.net');
      await _tap(tester, find.text('Test connection'), harness);

      expect(find.text('Answering'), findsNWidgets(2));
      expect(find.text('At home\u00A0· nas.home.arpa:7878'), findsOneWidget);
      expect(find.text('Away\u00A0· radarr.example.net'), findsOneWidget);
      expect(find.text('Not checked from here'), findsNothing);

      await harness.unmount(tester);
    });

    testWidgets('the address away silent from home is blue, not a fault (Q2)', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(tester);

      await _type(tester, _away, 'https://silent.example.net');
      await _tap(tester, find.text('Test connection'), harness);

      expect(find.text('Answering'), findsOneWidget);
      expect(find.text('Not checked from here'), findsOneWidget);
      expect(
        find.text("Cupola tries it when the home address doesn't answer."),
        findsOneWidget,
      );
      expect(find.text('Away\u00A0· silent.example.net'), findsOneWidget);
      expect(find.text('Unreachable'), findsNothing);

      await harness.unmount(tester);
    });

    testWidgets('in use is the address that answered, never a silent one', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(
        tester,
        profile: _withAway('https://silent.example.net'),
      );

      await _tap(tester, find.text('Test connection'), harness);

      expect(
        find.text('At home\u00A0· nas.home.arpa:7878\u00A0· in use'),
        findsOneWidget,
      );
      expect(find.text('Away\u00A0· silent.example.net'), findsOneWidget);

      await harness.unmount(tester);
    });

    testWidgets('neither answers: one red panel naming both', (tester) async {
      final (harness, _) = await _pumpForm(
        tester,
        profile: Profiles.p3.withBehaviour(
          WorldIds.radarr,
          ConnectionBehaviour.didNotAnswer,
        ),
      );

      await _type(tester, _away, 'https://silent.example.net');
      await _tap(tester, find.text('Test connection'), harness);

      expect(
        find.text('Radarr did not answer at home or away.'),
        findsOneWidget,
      );
      expect(find.text('At home\u00A0· nas.home.arpa:7878'), findsOneWidget);
      expect(find.text('Away\u00A0· silent.example.net'), findsOneWidget);
      expect(find.text('Not checked from here'), findsNothing);

      await harness.unmount(tester);
    });

    testWidgets('one address alone keeps the one panel, with no address line', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(tester);

      await _tap(tester, find.text('Test connection'), harness);

      expect(find.text('Radarr answered as expected.'), findsOneWidget);
      expect(find.textContaining('At home\u00A0·'), findsNothing);

      await harness.unmount(tester);
    });
  });
  group('the rest of the page', () {
    testWidgets('a certificate trusted for the address away has its line '
        'under that address, and is forgotten there', (tester) async {
      final (harness, container) = await _pumpForm(
        tester,
        profile: _withAway('https://radarr.example.net'),
        before: (container) => container
            .read(settingsProvider.notifier)
            .updateSettings(
              container
                  .read(settingsProvider)
                  .copyWithTrustedCertificate(
                    url: 'https://radarr.example.net',
                    fingerprint: 'ab' * 32,
                  ),
            ),
      );

      final line = find.text(
        'Trusted self-signed certificate for radarr.example.net.',
      );
      expect(line, findsOneWidget);
      expect(
        tester.getTopLeft(line).dy,
        greaterThan(tester.getTopLeft(_field(_away)).dy),
        reason: 'under the address it belongs to',
      );

      await _tap(tester, find.text('Forget'), harness);
      await _tap(tester, find.text('Forget certificate'), harness);
      expect(
        container
            .read(settingsProvider)
            .pinForUrl('https://radarr.example.net'),
        isNull,
      );

      await harness.unmount(tester);
    });

    testWidgets('Remove says both addresses go, when there are two', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(
        tester,
        profile: _withAway('https://radarr.example.net'),
      );

      expect(
        find.text('Deletes both addresses and credentials'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Remove Radarr'), harness);
      expect(
        find.textContaining('This deletes both saved addresses, their access'),
        findsOneWidget,
      );

      await harness.unmount(tester);
    });

    testWidgets('with one address, Remove says what it always said', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(tester);

      expect(
        find.text('Deletes the saved address and credentials'),
        findsOneWidget,
      );

      await harness.unmount(tester);
    });

    testWidgets('away from home, a connection only at home says so above '
        'the field that changes it', (tester) async {
      final (harness, _) = await _pumpForm(
        tester,
        overrides: [awayFromHomeProvider.overrideWithValue(true)],
      );

      expect(find.text(_onlyAtHomeNote), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(_onlyAtHomeNote)).dy,
        lessThan(tester.getTopLeft(_field(_away)).dy),
      );

      final field = tester.getTopLeft(_field(_away)).dy;
      await _type(tester, _away, 'https://radarr.example.net');
      expect(
        tester.getTopLeft(_field(_away)).dy,
        field,
        reason: 'the field stays under the caret while it is typed in',
      );

      await harness.unmount(tester);
    });

    testWidgets('at home nothing is said about it', (tester) async {
      final (harness, _) = await _pumpForm(tester);

      expect(find.text(_onlyAtHomeNote), findsNothing);

      await harness.unmount(tester);
    });

    testWidgets('Add an address away opens the form on that field, focused', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(tester, focusAway: true);

      expect(
        tester.widget<TextField>(_field(_away)).focusNode!.hasFocus,
        isTrue,
      );

      await harness.unmount(tester);
    });
    testWidgets('the other connections say their setup and their address', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(
        tester,
        profile: _withAway(
          'https://radarr.example.net',
        ).withConnection(WorldConnections.radarr4k),
      );

      expect(find.text('Home only\u00A0· nas.home.arpa:7879'), findsOneWidget);

      await harness.unmount(tester);
    });

    testWidgets('with no address away anywhere, they say the address alone', (
      tester,
    ) async {
      final (harness, _) = await _pumpForm(
        tester,
        profile: Profiles.p3.withConnection(WorldConnections.radarr4k),
      );

      expect(find.text('nas.home.arpa:7879'), findsOneWidget);
      expect(find.textContaining('Home only'), findsNothing);

      await harness.unmount(tester);
    });

    testWidgets('the remedy of a connection only at home opens its form on '
        'the address away', (tester) async {
      final harness = await ProfileHarness.start(Profiles.p3);
      final container = harness.container();
      Uri? opened;
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: TextButton(
                onPressed: () => FailureRemedy.forReason(
                  ServiceKey.radarr,
                  ServiceFailureReason.onlyAtHome,
                  instanceId: WorldIds.radarr,
                )!.open(context),
                child: const Text('Add an address away'),
              ),
            ),
          ),
          GoRoute(
            path: '/settings/service/:service',
            builder: (context, state) {
              opened = state.uri;
              return const SizedBox();
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('Add an address away'));
      await tester.pumpAndSettle();

      expect(
        opened.toString(),
        ServiceRoutes.settingsForConnection(
          ServiceKey.radarr,
          WorldIds.radarr,
          away: true,
        ),
      );
      expect(opened!.queryParameters['away'], '1');
    });
    testWidgets('a test stopped by a field out of view brings it into view, '
        'focused', (tester) async {
      final (harness, _) = await _pumpForm(
        tester,
        profile: Profiles.p3.withConnection(WorldConnections.radarr4k),
      );
      // A second Radarr asks the first for a name, at the top of the form.
      final name = _field('Name');
      expect(tester.widget<TextField>(name).controller!.text, isEmpty);
      await tester.drag(
        find.byType(SingleChildScrollView).first,
        const Offset(0, -1200),
      );
      await tester.pumpAndSettle();

      await _tap(tester, find.text('Test connection'), harness);

      expect(find.text('Give this one a name'), findsOneWidget);
      expect(tester.widget<TextField>(name).focusNode!.hasFocus, isTrue);
      expect(tester.getTopLeft(name).dy, greaterThanOrEqualTo(0));

      await harness.unmount(tester);
    });
  });
}
