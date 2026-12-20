@Tags(['catalog'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/utils/url_utils.dart';
import 'package:cupola/features/onboarding/presentation/widgets/onboarding_parts.dart';

import 'catalog.dart';

/// An onboarding address field holding [text], its controller made by the
/// scene. Drawn without focus: one field on a sheet holds the focus when it is
/// drawn, and the autofocus scene already does.
Widget _onboardingAddress(String text, {String? problem}) => OnboardingField(
  label: 'Address at home',
  controller: TextEditingController(text: text),
  isUrl: true,
  defaultPort: 7878,
  help: "Radarr's default port is 7878.",
  problem: problem,
);

const _malformed = 'http://radarr lan';

Widget _controlled(String text, Widget Function(TextEditingController) build) {
  final controller = TextEditingController(text: text);
  return build(controller);
}

void main() {
  catalogCard(
    'TextField',
    scenes: [
      CatalogScene(
        'TextFormField · rest, filled, a 1px room.edge border',
        (_) => const TextField(
          decoration: InputDecoration(
            labelText: 'Address at home',
            hintText: 'https://your-server:7878',
          ),
        ),
        width: 360,
      ),
      CatalogScene(
        'TextFormField(autofocus: true) · focused, a 1.5px room.focus border',
        (_) => _controlled(
          'https://radarr.lan:7878',
          (controller) => TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Address at home'),
          ),
        ),
        width: 360,
      ),
      CatalogScene(
        'TextFormField(errorText:) · a 1.5px amber border at rest, the '
        'message in body-small in the same tone under the field',
        (_) => _controlled(
          'radarr.lan:7878',
          (controller) => TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Address at home',
              errorText: 'Include http:// or https://',
            ),
          ),
        ),
        width: 360,
      ),
      CatalogScene(
        'TextFormField(obscureText: true) · the API-key field\'s shape: '
        'reveal and copy in the suffix, the credential path as a helper',
        (_) => _controlled(
          'a1b2c3d4e5f6',
          (controller) => TextField(
            controller: controller,
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            decoration: InputDecoration(
              labelText: 'API key',
              hintText: 'Enter your API key',
              helperText: 'Radarr → Settings → General → Security',
              helperMaxLines: 2,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Symbols.visibility_rounded),
                    onPressed: () {},
                    tooltip: 'Show API key',
                  ),
                  IconButton(
                    icon: const Icon(Symbols.content_copy_rounded),
                    onPressed: () {},
                    tooltip: 'Copy API key',
                  ),
                ],
              ),
            ),
          ),
        ),
        width: 360,
      ),
      CatalogScene(
        'TextField(enabled: false) · disabled, with a value',
        (_) => _controlled(
          'https://radarr.lan:7878',
          (controller) => TextField(
            controller: controller,
            enabled: false,
            decoration: const InputDecoration(labelText: 'Address at home'),
          ),
        ),
        width: 360,
      ),
      CatalogScene(
        'A long label, value and helper · on a 280pt field: the value scrolls, '
        'the helper wraps to its two lines',
        (_) => _controlled(
          'https://radarr.with-a-very-long-hostname.home.arpa:7878/radarr',
          (controller) => TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Address at home, with the port and any base path',
              helperText:
                  'Radarr → Settings → General → Host: the address you open '
                  'in a browser, without a trailing slash',
              helperMaxLines: 2,
            ),
          ),
        ),
        width: 280,
      ),
      CatalogScene(
        'Text at 200% · rest with a hint, filled, and with an error: the '
        'label, the value, the message and the field at twice the reading '
        'size',
        (_) => Column(
          children: [
            const TextField(
              decoration: InputDecoration(
                labelText: 'Address at home',
                hintText: 'https://your-server:7878',
              ),
            ),
            const SizedBox(height: 16),
            _controlled(
              'radarr.lan:7878',
              (controller) => TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Address at home',
                  errorText: 'Include http:// or https://',
                ),
              ),
            ),
          ],
        ),
        width: 360,
        textScale: catalogTextScale,
      ),
      CatalogScene(
        'Focused and in error · autofocus with errorText, on the desktop where '
        'the keyboard holds focus: the amber border at 1.5px',
        (_) => _controlled(
          'radarr.lan:7878',
          (controller) => TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Address at home',
              errorText: 'Include http:// or https://',
            ),
          ),
        ),
        width: 360,
        platform: CatalogPlatform.desktop,
      ),
      CatalogScene(
        'OnboardingField · a malformed address not yet judged: no message '
        'while it is written, the steady note stays',
        (_) => _onboardingAddress(_malformed),
        width: 390,
      ),
      CatalogScene(
        'OnboardingField once it is judged (left, or Continue pressed) · a '
        'malformed address: the message in amber with the service\'s port, '
        'never red',
        (_) => _onboardingAddress(
          _malformed,
          problem: UrlUtils.validateServiceHost(
            _malformed,
            allowCredentials: true,
            defaultPort: 7878,
          ),
        ),
        width: 390,
      ),
    ],
  );
}
