/// The text a feedback mail opens with: what the app is, on what, and which
/// kinds of service it talks to, so the reply can start where the problem is.
///
/// Pure on purpose. It takes plain values, never providers, so the block can be
/// proven in a test: a connection's label, address, key or account never reaches
/// it, because the only thing it reads from a connection is the service it
/// belongs to.
library;

import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

/// Where feedback goes.
const String kFeedbackAddress = 'matthw.labs@gmail.com';

/// The mail's subject line.
const String kFeedbackSubject = 'Cupola feedback';

/// The line that opens the block, under the two empty lines the person types
/// into.
const String kFeedbackBlockHeading = 'About this app (you can delete this):';

/// The mail body: two empty lines for the person's message, then the block.
///
/// [operatingSystem] is `Platform.operatingSystem` (null where it is not read,
/// on the web), [operatingSystemVersion] its version, and [deviceClass] is
/// `phone` or `tablet` on iOS and Android, null elsewhere. [services] counts the
/// configured connections of each service; a service with none is left out.
///
/// A household member's app ([householdMember]) names no service: the person
/// reading the mail before sending it is the requester, who never reads a
/// service's name in the app (`RoleGate.namesService`), so the block says whose
/// app it is instead.
String feedbackDiagnostics({
  required String release,
  required int build,
  String? operatingSystem,
  String? operatingSystemVersion,
  String? deviceClass,
  required AppThemeMode theme,
  required Map<ServiceKey, int> services,
  required bool demo,
  bool householdMember = false,
}) {
  final lines = <String>[
    'Cupola $release ($build)',
    if (operatingSystem != null)
      [
        'Platform: ${_platformName(operatingSystem)}',
        if (operatingSystemVersion != null && operatingSystemVersion.isNotEmpty)
          operatingSystemVersion,
        if (deviceClass != null) '($deviceClass)',
      ].join(' '),
    'Theme: ${theme.label}',
    householdMember
        ? "A household member's app"
        : 'Services: ${_servicesLine(services)}',
    if (demo) 'Demo',
  ];
  return '\n\n$kFeedbackBlockHeading\n${lines.join('\n')}';
}

/// The `mailto:` link for [body], with the subject and body percent-encoded
/// the way a mail client reads them: a space is `%20`, since a `+` would show
/// literally.
Uri feedbackMailUri(String body) => Uri(
  scheme: 'mailto',
  path: kFeedbackAddress,
  query:
      'subject=${Uri.encodeComponent(kFeedbackSubject)}'
      '&body=${Uri.encodeComponent(body)}',
);

/// How many configured connections each service has, for [feedbackDiagnostics].
/// A service with none is left out. Only the service of each connection is read:
/// its label, address, key and account never leave this function.
Map<ServiceKey, int> feedbackServiceCounts(SettingsModel settings) => {
  for (final service in ServiceKey.values)
    if (settings.configuredInstancesOf(service).isNotEmpty)
      service: settings.configuredInstancesOf(service).length,
};

String _servicesLine(Map<ServiceKey, int> services) {
  final parts = <String>[
    for (final service in ServiceKey.values)
      if ((services[service] ?? 0) > 0)
        services[service]! > 1
            ? '${service.title} ×${services[service]}'
            : service.title,
  ];
  return parts.isEmpty ? 'None' : parts.join(', ');
}

String _platformName(String operatingSystem) => switch (operatingSystem) {
  'ios' => 'iOS',
  'android' => 'Android',
  'macos' => 'macOS',
  'windows' => 'Windows',
  'linux' => 'Linux',
  _ => operatingSystem,
};
