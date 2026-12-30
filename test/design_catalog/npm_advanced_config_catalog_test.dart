@Tags(['catalog'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/features/npm/data/npm_client.dart';
import 'package:cupola/features/npm/domain/models/npm_models.dart';
import 'package:cupola/features/npm/presentation/npm_advanced_config_screen.dart';
import 'package:cupola/features/npm/presentation/npm_access.dart';
import 'package:cupola/features/npm/presentation/npm_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

import '../test_helpers/settings_scope.dart';
import 'catalog.dart';

const _domain = 'jellyfin.home.arpa';

NpmProxyHost _host({
  bool enabled = true,
  bool loaded = true,
  String error = '',
}) => NpmProxyHost.fromJson({
  'id': 1,
  'domain_names': [_domain],
  'forward_host': 'jellyfin.lan',
  'forward_port': 8096,
  'enabled': enabled,
  'advanced_config': 'client_max_body_size 0;',
  'meta': {'nginx_online': loaded, 'nginx_err': error},
});

/// An NPM that takes every block, and answers the re-read with [after].
class _Npm implements NpmClient {
  const _Npm(this.after);

  final NpmProxyHost? after;

  @override
  Future<NpmProxyHost?> updateProxyHostAdvancedConfig(
    int id,
    String block,
  ) async => after;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CatalogScene _scene(
  String id,
  String caption, {
  required NpmProxyHost? after,
  String typed = 'client_max_body_size 0;\nproxy_buffering off;',
  double height = 760,
  double textScale = 1,
}) => CatalogScene(
  caption,
  (_) => const ScaffoldMessenger(child: NpmAdvancedConfigScreen(hostId: 1)),
  width: 390,
  height: height,
  textScale: textScale,
  id: id,
  overrides: [
    npmProxyHostsProvider.overrideWith(
      (ref) async => [_host(enabled: after?.enabled ?? true)],
    ),
    npmClientProvider.overrideWithValue(_Npm(after)),
    npmAccountProvider.overrideWith(
      (ref) async => const NpmAccount(
        id: 1,
        name: 'admin',
        isAdmin: true,
        permissions: {},
      ),
    ),
  ],
  act: (tester, scene) async {
    Finder inScene(Finder finder) =>
        find.descendant(of: scene, matching: finder);
    await tester.enterText(inScene(find.byType(TextField)), typed);
    await tester.pumpAndSettle();
    await tester.tap(inScene(find.text('Save changes…')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      _domain,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and reload'));
    await tester.pumpAndSettle();
    // The toast of the page itself, kept up: the sheet is drawn after the
    // seconds a real one lasts.
    final said = tester
        .widget<Text>(
          find
              .descendant(
                of: inScene(find.byType(SnackBar)),
                matching: find.byType(Text),
              )
              .first,
        )
        .data!;
    final messenger = ScaffoldMessenger.of(
      tester.element(inScene(find.byType(ListView)).first),
    )..clearSnackBars();
    await tester.pumpAndSettle();
    messenger.showSnackBar(
      SnackBar(content: Text(said), duration: const Duration(days: 1)),
    );
    await tester.pumpAndSettle();
  },
);

void main() {
  catalogCard(
    'NpmAdvancedConfig',
    width: 470,
    overrides: () =>
        settingsScopeOverrides(configured: [ServiceKey.nginxProxyManager]),
    scenes: [
      _scene(
        'loaded',
        'Saved, and nginx loaded it · the only time the reload is claimed',
        after: _host(),
      ),
      _scene(
        'refused',
        'Saved, and nginx refused it · its own line, exactly as it came',
        typed: 'client_max_body_size 0;\nproxy_bufering off;',
        after: _host(
          loaded: false,
          error:
              'nginx: [emerg] unknown directive "proxy_bufering" in '
              '/data/nginx/proxy_host/1.conf:42',
        ),
        height: 860,
      ),
      _scene(
        'unknown',
        'Saved, and the host could not be read again · nothing is claimed',
        after: null,
      ),
      _scene(
        'host-off',
        'Saved on a host that is off · nginx has nothing to load yet',
        after: _host(enabled: false),
      ),
      _scene(
        'refused-large-text',
        'Text at 200% · the refusal and its two buttons',
        after: _host(
          loaded: false,
          error: 'nginx: [emerg] unknown directive "proxy_bufering"',
        ),
        height: 1700,
        textScale: catalogTextScale,
      ),
    ],
  );
}
