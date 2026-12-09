import 'package:material_ui/material_ui.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/widgets/floating_bottom_nav_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/dynamic_map_utils.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/widgets/section_header.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/truenas/data/network_api.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_config_edit.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_interface_page.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_network_forms.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_form_sheet.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_settings_form.dart';
import 'package:cupola/features/truenas/domain/truenas_settings_form.dart';
import 'package:cupola/features/truenas/data/system_api.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_info_row.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_async_body.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// Renders an async config map/list into a standard section scaffold.
class _AsyncSection<T> extends StatelessWidget {
  final String title;
  final AsyncValue<T> value;
  final VoidCallback onRefresh;
  final Widget Function(T data) builder;
  final List<Widget>? actions;

  /// Forwarded to [TrueNasSectionScaffold.capabilityAreas].
  final Set<String>? capabilityAreas;

  const _AsyncSection({
    required this.title,
    required this.value,
    required this.onRefresh,
    required this.builder,
    this.actions,
    this.capabilityAreas,
  });

  @override
  Widget build(BuildContext context) {
    return TrueNasSectionScaffold(
      title: title,
      actions: actions,
      capabilityAreas: capabilityAreas,
      body: TrueNasAsyncBody(
        value: value,
        onRetry: onRefresh,
        skeleton: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [AppSkeleton.detailBody()],
        ),
        data: (data) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            FloatingNavBarMetrics.getScrollViewBottomPadding(context),
          ),
          children: [builder(data)],
        ),
      ),
    );
  }
}

Widget _infoCard(List<TrueNasInfoRow> rows) => AppCard.surfaceOutlined(
  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
);

// ── General ────────────────────────────────────────────────────────────────
class TrueNasGeneralScreen extends ConsumerWidget {
  const TrueNasGeneralScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(truenasGeneralConfigProvider);
    return _AsyncSection<Map<String, dynamic>>(
      title: 'General',
      capabilityAreas: {TrueNasCapabilityArea.systemGeneral.key},
      value: config,
      onRefresh: () => ref.invalidate(truenasGeneralConfigProvider),
      actions: [
        trueNasGatedIcon(
          ref: ref,
          area: TrueNasCapabilityArea.systemGeneral.key,
          verbPhrase: 'change general settings',
          icon: const Icon(Icons.edit_outlined),
          tooltip: 'Edit',
          onTap: () {
            final data = config.asData?.value ?? const {};
            final api = ref.read(truenasSystemApiProvider);
            Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(
                builder: (_) => TrueNasSettingsForm(
                  title: 'General',
                  summary: 'TrueNAS\u00A0· System',
                  config: data,
                  sections: trueNasGeneralSections(data, api),
                  save: (patch) => trueNasGeneralSave(api, patch),
                  reread: api.getGeneralConfig,
                  invalidate: [truenasGeneralConfigProvider],
                ),
              ),
            );
          },
        ),
      ],
      builder: (data) => _infoCard([
        TrueNasInfoRow(
          label: 'Timezone',
          value: stringOrNull(data['timezone']),
        ),
        // 25.10 dropped the setting: a key the config does not carry is no row.
        if (data.containsKey('language'))
          TrueNasInfoRow(
            label: 'Language',
            value: stringOrNull(data['language']),
          ),
        TrueNasInfoRow(label: 'Keyboard', value: stringOrNull(data['kbdmap'])),
        TrueNasInfoRow(
          label: 'UI HTTP port',
          value: intOrNull(data['ui_port'])?.toString(),
        ),
        TrueNasInfoRow(
          label: 'UI HTTPS port',
          value: intOrNull(data['ui_httpsport'])?.toString(),
        ),
      ]),
    );
  }
}

/// Writes a General patch, then restarts the web UI when the patch needs it.
///
/// A certificate or a redirect takes effect only after the web UI restarts,
/// on both lines (the update itself does not restart it). The restart waits 3
/// seconds, so the read-back that follows the save still gets through. When
/// the write landed and the restart did not, the save still counts: the
/// returned sentence is what the closing toast says instead of `Settings
/// saved`, and nothing is reported as a failure.
Future<String?> trueNasGeneralSave(
  TrueNasSystemApi api,
  Map<String, Object?> patch,
) async {
  await api.updateGeneralConfig(patch);
  if (!patch.containsKey('ui_certificate') &&
      !patch.containsKey('ui_httpsredirect')) {
    return null;
  }
  try {
    await api.restartGeneralUi();
    return null;
  } on Object {
    return 'Settings saved. TrueNAS applies the change when its web UI next restarts.';
  }
}

// The General form's sections. A key the config does not carry is not drawn:
// 25.10 dropped `language`, so its form has no Language row at all.
// TrueNAS's Web UI route of this page on both lines: admin.routes.ts:24-25 mounts
// system.routes.ts, whose `general` child (line 31) holds the General settings
// card (gui, localization, email) on release/25.04.2.6 and release/25.10.9.
const _generalWebPath = '/ui/system/general';
const _restartSentence =
    'TrueNAS restarts its web UI. Cupola reconnects in a few seconds.';

List<TrueNasSettingSection> trueNasGeneralSections(
  Map<String, Object?> config,
  TrueNasSystemApi api,
) => [
  TrueNasSettingSection('Place and language', [
    TrueNasChoiceField(
      key: 'timezone',
      label: 'Time zone',
      loadChoices: () => _labelled(api.getTimezoneChoices),
    ),
    if (config.containsKey('language'))
      TrueNasChoiceField(
        key: 'language',
        label: 'Language',
        loadChoices: () => _labelled(api.getLanguageChoices),
      ),
    TrueNasChoiceField(
      key: 'kbdmap',
      label: 'Console keyboard',
      loadChoices: () => _labelled(api.getKbdmapChoices),
    ),
  ]),
  TrueNasSettingSection('Web UI', [
    TrueNasReadOnlyField(
      key: 'ui_httpsport',
      label: 'HTTPS port',
      webPath: _generalWebPath,
    ),
    TrueNasReadOnlyField(
      key: 'ui_port',
      label: 'HTTP port',
      webPath: _generalWebPath,
    ),
    TrueNasChoiceField(
      key: 'ui_certificate',
      label: 'Certificate',
      readFrom: (c) {
        final value = c['ui_certificate'];
        return value is Map ? value['id'] : value;
      },
      loadChoices: () async => [
        for (final entry in (await api.getUiCertificateChoices()).entries)
          TrueNasChoice(entry.key, entry.value),
      ],
      consequences: const [
        'TrueNAS presents the new certificate. Cupola asks you to trust it the next time it connects.',
        _restartSentence,
      ],
    ),
    TrueNasToggleField(
      key: 'ui_httpsredirect',
      label: 'Send HTTP to HTTPS',
      consequences: const [_restartSentence],
    ),
  ]),
];

Future<List<TrueNasChoice>> _labelled(
  Future<Map<String, String>> Function() load,
) async => [
  for (final entry in (await load()).entries)
    TrueNasChoice(entry.key, entry.value),
];

// ── Advanced ─────────────────────────────────────────────────────────────
class TrueNasAdvancedScreen extends ConsumerWidget {
  const TrueNasAdvancedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(truenasAdvancedConfigProvider);
    return _AsyncSection<Map<String, dynamic>>(
      title: 'Advanced',
      capabilityAreas: {TrueNasCapabilityArea.systemAdvanced.key},
      value: config,
      onRefresh: () => ref.invalidate(truenasAdvancedConfigProvider),
      actions: [
        trueNasGatedIcon(
          ref: ref,
          area: TrueNasCapabilityArea.systemAdvanced.key,
          verbPhrase: 'change advanced settings',
          icon: const Icon(Icons.edit_outlined),
          tooltip: 'Edit',
          onTap: () {
            final data = config.asData?.value ?? const {};
            editTrueNasConfig(
              context: context,
              ref: ref,
              title: 'Edit advanced',
              current: data,
              labels: const {
                'consolemenu': 'Console menu',
                'serialconsole': 'Serial console',
                'sysloglevel': 'Syslog level',
                'syslogserver': 'Syslog server',
                'motd': 'Motd',
              },
              fields: [
                TrueNasFormField(
                  key: 'consolemenu',
                  label: 'Console menu',
                  boolField: true,
                  initialBool: data['consolemenu'] == true,
                ),
                TrueNasFormField(
                  key: 'serialconsole',
                  label: 'Serial console',
                  boolField: true,
                  initialBool: data['serialconsole'] == true,
                ),
                TrueNasFormField(
                  key: 'sysloglevel',
                  label: 'Syslog level',
                  initialValue: stringOrNull(data['sysloglevel']),
                  hint: 'e.g. F_INFO',
                ),
                TrueNasFormField(
                  key: 'syslogserver',
                  label: 'Syslog server',
                  initialValue: stringOrNull(data['syslogserver']),
                ),
                TrueNasFormField(
                  key: 'motd',
                  label: 'Motd',
                  initialValue: stringOrNull(data['motd']),
                ),
              ],
              apply: (patch) => ref
                  .read(truenasSystemApiProvider)
                  .updateAdvancedConfig(patch),
              invalidate: [truenasAdvancedConfigProvider],
            );
          },
        ),
      ],
      builder: (data) => _infoCard([
        TrueNasInfoRow(
          label: 'Console menu',
          value: data['consolemenu'] == true ? 'Enabled' : 'Disabled',
        ),
        TrueNasInfoRow(
          label: 'Serial console',
          value: data['serialconsole'] == true ? 'Enabled' : 'Disabled',
        ),
        TrueNasInfoRow(
          label: 'Syslog level',
          value: _orNull(stringOrNull(data['sysloglevel']), syslogLevelWord),
        ),
        TrueNasInfoRow(
          label: 'Syslog server',
          value: stringOrNull(data['syslogserver']),
        ),
        TrueNasInfoRow(label: 'Motd', value: stringOrNull(data['motd'])),
      ]),
    );
  }
}

// ── Network ────────────────────────────────────────────────────────────────
class TrueNasNetworkScreen extends ConsumerWidget {
  const TrueNasNetworkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(truenasNetworkConfigProvider);
    final interfaces = ref.watch(truenasInterfacesProvider);
    final host = watchTrueNasReachedHost(ref);
    return _AsyncSection<TrueNasNetworkConfig>(
      title: 'Network',
      capabilityAreas: {TrueNasCapabilityArea.networkConfig.key},
      value: config,
      onRefresh: () {
        ref.invalidate(truenasNetworkConfigProvider);
        ref.invalidate(truenasInterfacesProvider);
      },
      builder: (data) {
        final list = interfaces.asData?.value ?? const <TrueNasInterface>[];
        final reach = host == null ? null : reachLine(host, list);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader.flush(
              title: 'This machine',
              showChevron: false,
            ),
            const SizedBox(height: AppSpacing.sm),
            _networkCard([
              _editRow(
                ref: ref,
                label: 'Name',
                value: data.hostname,
                verb: 'change the name of this machine',
                onOpen: () => _openNetworkForm(
                  context,
                  ref,
                  (api) => trueNasThisMachineForm(
                    config: data.raw,
                    api: api,
                    host: host,
                  ),
                ),
              ),
              _editRow(
                ref: ref,
                label: 'Domain',
                value: data.domain,
                verb: 'change the domain of this machine',
                onOpen: () => _openNetworkForm(
                  context,
                  ref,
                  (api) => trueNasThisMachineForm(
                    config: data.raw,
                    api: api,
                    host: host,
                  ),
                ),
              ),
            ]),
            const SizedBox(height: AppSpacing.md),
            const SectionHeader.flush(title: 'The way out', showChevron: false),
            const SizedBox(height: AppSpacing.sm),
            _networkCard([
              _editRow(
                ref: ref,
                label: 'Gateway',
                value: data.ipv4Gateway,
                verb: 'change the gateway',
                onOpen: () => _openNetworkForm(
                  context,
                  ref,
                  (api) => trueNasWayOutForm(config: data.raw, api: api),
                ),
              ),
              _editRow(
                ref: ref,
                label: 'Name servers',
                value: data.nameservers.isEmpty
                    ? null
                    : nameServersText(data.nameservers),
                verb: 'change the name servers',
                onOpen: () => _openNetworkForm(
                  context,
                  ref,
                  (api) => trueNasWayOutForm(config: data.raw, api: api),
                ),
              ),
              if (data.ipv6Gateway != null)
                _editRow(
                  ref: ref,
                  label: 'IPv6 gateway',
                  value: data.ipv6Gateway,
                  verb: 'change the IPv6 gateway',
                  onOpen: () => _openNetworkForm(
                    context,
                    ref,
                    (api) => trueNasWayOutForm(config: data.raw, api: api),
                  ),
                ),
            ]),
            const SizedBox(height: AppSpacing.md),
            SectionHeader.flush(
              title: 'Interfaces',
              showChevron: false,
              semanticLabel: interfaces.asData == null
                  ? null
                  : 'Interfaces, ${list.length}',
              trailing: interfaces.asData == null
                  ? null
                  : Text('${list.length}'),
            ),
            const SizedBox(height: AppSpacing.sm),
            interfaces.when(
              loading: () => AppSkeleton.listRows(count: 2),
              error: (e, _) => AppErrorState(
                error: e,
                service: ServiceKey.truenas,
                onRetry: () => ref.invalidate(truenasInterfacesProvider),
              ),
              data: (list) => _networkCard([
                for (final iface in list) _interfaceRow(context, iface),
              ]),
            ),
            if (reach != null) ...[
              const SizedBox(height: AppSpacing.md),
              Text(
                reach,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: CupolaThemeColors.of(context).dimText,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// One card of rows: outlined, with a Material ancestor for the ink.
Widget _networkCard(List<Widget> rows) => AppCard.surfaceOutlined(
  child: Material(
    type: MaterialType.transparency,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows),
  ),
);

/// A row that opens a settings form. Gated on the network write role: without
/// it the row dims and says why, and a tap raises the toast. The row merges
/// into one node for a screen reader: its label and value, the hint.
Widget _editRow({
  required WidgetRef ref,
  required String label,
  required String? value,
  required String verb,
  required VoidCallback onOpen,
}) => trueNasGatedButton(
  ref: ref,
  area: TrueNasCapabilityArea.networkConfig.key,
  verbPhrase: verb,
  onTap: onOpen,
  builder: (context, onPressed, annotate) => MergeSemantics(
    child: InkWell(
      onTap: onPressed,
      child: annotate(
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(child: _networkValue(context, label, value)),
                Icon(
                  Icons.chevron_right_rounded,
                  size: DesignTokens.sizeIconS,
                  color: CupolaThemeColors.of(context).dimText,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  ),
);

/// A label and a machine value. Past 130% text the label takes a line of its
/// own and the value sits whole beneath it, so an address is not broken at its
/// dots; below it the label and the value share the row.
Widget _networkValue(BuildContext context, String label, String? value) {
  if (MediaQuery.textScalerOf(context).scale(16) <= 16 * 1.3) {
    return TrueNasInfoRow(label: label, value: value, machine: true);
  }
  final theme = Theme.of(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      Text(
        value?.isNotEmpty == true ? value! : '—',
        style: theme.textTheme.bodyMedium!.weight(FontWeight.w600).mono,
      ),
    ],
  );
}

/// Opens a network settings form as a pushed page, on the config and the API
/// as they are at the tap.
void _openNetworkForm(
  BuildContext context,
  WidgetRef ref,
  TrueNasSettingsForm Function(TrueNasNetworkApi api) form,
) {
  final api = ref.read(truenasNetworkApiProvider);
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(builder: (_) => form(api)));
}

/// One interface: its name, its addresses and mode, and its link state with
/// its dot. One sentence to a screen reader.
Widget _interfaceRow(BuildContext context, TrueNasInterface iface) {
  final theme = Theme.of(context);
  final colorScheme = theme.colorScheme;
  final dim = CupolaThemeColors.of(context).dimText;
  final detail = interfaceDetail(iface);
  final word = iface.linkState == null ? null : linkStateWord(iface.linkState!);
  final tone = word?.tone;
  final stateLabel = word?.label ?? '—';
  final machine = theme.textTheme.bodyMedium!.weight(FontWeight.w600).mono;
  final sub = theme.textTheme.bodySmall!.weight(FontWeight.w400);
  void open() => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => TrueNasInterfacePage(interfaceName: iface.name),
    ),
  );
  return InkWell(
    onTap: open,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Semantics(
        container: true,
        excludeSemantics: true,
        button: true,
        hint: 'Opens this interface',
        label: [iface.name, ...detail, stateLabel].join(', '),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(iface.name, style: machine),
                  Text(
                    detail.join(dotSeparator),
                    style: sub.copyWith(color: dim),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            // The dot centred on its word, the pair on the name's line.
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tone != null)
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(right: AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: statusToneColor(
                        colorScheme,
                        tone,
                        surface: colorScheme.surfaceContainer,
                      ),
                      shape: BoxShape.circle,
                    ),
                  ),
                Text(stateLabel, style: sub),
              ],
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(
              Icons.chevron_right_rounded,
              size: DesignTokens.sizeIconS,
              color: dim,
            ),
          ],
        ),
      ),
    ),
  );
}

// ── Email ────────────────────────────────────────────────────────────────
class TrueNasEmailScreen extends ConsumerWidget {
  const TrueNasEmailScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(truenasMailConfigProvider);
    return _AsyncSection<Map<String, dynamic>>(
      title: 'Email',
      capabilityAreas: {
        TrueNasCapabilityArea.mailConfig.key,
        TrueNasCapabilityArea.mailSend.key,
      },
      value: config,
      onRefresh: () => ref.invalidate(truenasMailConfigProvider),
      actions: [
        trueNasGatedIcon(
          ref: ref,
          area: TrueNasCapabilityArea.mailConfig.key,
          verbPhrase: 'change email settings',
          icon: const Icon(Icons.edit_outlined),
          tooltip: 'Edit',
          onTap: () {
            final data = config.asData?.value ?? const {};
            editTrueNasConfig(
              context: context,
              ref: ref,
              title: 'Edit email',
              current: data,
              intKeys: const {'port'},
              labels: const {
                'fromemail': 'From',
                'outgoingserver': 'Server',
                'port': 'Port',
                'security': 'Security',
                'user': 'Username',
              },
              fields: [
                TrueNasFormField(
                  key: 'fromemail',
                  label: 'From',
                  initialValue: stringOrNull(data['fromemail']),
                  keyboardType: TextInputType.emailAddress,
                ),
                TrueNasFormField(
                  key: 'outgoingserver',
                  label: 'Server',
                  initialValue: stringOrNull(data['outgoingserver']),
                ),
                TrueNasFormField(
                  key: 'port',
                  label: 'Port',
                  initialValue: intOrNull(data['port'])?.toString(),
                  keyboardType: TextInputType.number,
                ),
                TrueNasFormField(
                  key: 'security',
                  label: 'Security',
                  initialValue: stringOrNull(data['security']),
                  hint: 'PLAIN\u00A0· SSL\u00A0· TLS',
                ),
                TrueNasFormField(
                  key: 'user',
                  label: 'Username',
                  initialValue: stringOrNull(data['user']),
                ),
              ],
              apply: (patch) =>
                  ref.read(truenasSystemApiProvider).updateMailConfig(patch),
              invalidate: [truenasMailConfigProvider],
            );
          },
        ),
        trueNasGatedIcon(
          ref: ref,
          area: TrueNasCapabilityArea.mailSend.key,
          verbPhrase: 'send a test email',
          icon: const Icon(Icons.send_rounded),
          tooltip: 'Send test email',
          onTap: () => runTrueNasAction(
            context,
            ref,
            action: () => ref.read(truenasSystemApiProvider).sendTestMail(null),
            successMessage: 'Test email sent',
            failureMessage: 'Could not send test email',
          ),
        ),
      ],
      builder: (data) => _infoCard([
        TrueNasInfoRow(label: 'From', value: stringOrNull(data['fromemail'])),
        TrueNasInfoRow(
          label: 'Server',
          value: stringOrNull(data['outgoingserver']),
        ),
        TrueNasInfoRow(
          label: 'Port',
          value: intOrNull(data['port'])?.toString(),
        ),
        TrueNasInfoRow(
          label: 'Security',
          value: _orNull(stringOrNull(data['security']), mailSecurityWord),
        ),
        TrueNasInfoRow(label: 'Username', value: stringOrNull(data['user'])),
      ]),
    );
  }
}

// ── Certificates ───────────────────────────────────────────────────────────
class TrueNasCertificatesScreen extends ConsumerWidget {
  const TrueNasCertificatesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final certs = ref.watch(truenasCertificatesProvider);
    return _AsyncSection<List<Map<String, dynamic>>>(
      title: 'Certificates',
      value: certs,
      onRefresh: () => ref.invalidate(truenasCertificatesProvider),
      builder: (list) => list.isEmpty
          ? _infoCard([
              const TrueNasInfoRow(label: 'Certificates', value: 'None'),
            ])
          : Column(
              children: [
                for (final cert in list)
                  AppCard.surfaceOutlined(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            stringOrNull(cert['name']) ?? '—',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          stringOrNull(cert['issuer']) ?? '',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

// ── NTP ────────────────────────────────────────────────────────────────────
class TrueNasNtpScreen extends ConsumerWidget {
  const TrueNasNtpScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers = ref.watch(truenasNtpServersProvider);
    return _AsyncSection<List<Map<String, dynamic>>>(
      title: 'NTP servers',
      value: servers,
      onRefresh: () => ref.invalidate(truenasNtpServersProvider),
      builder: (list) => list.isEmpty
          ? _infoCard([
              const TrueNasInfoRow(
                label: 'NTP servers',
                value: 'None configured',
              ),
            ])
          : Column(
              children: [
                for (final server in list)
                  AppCard.surfaceOutlined(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: DesignTokens.sizeIconXs,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            stringOrNull(server['address']) ?? '—',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

// ── Alert Settings ───────────────────────────────────────────────────────
class TrueNasAlertSettingsScreen extends ConsumerWidget {
  const TrueNasAlertSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ref.watch(truenasAlertServicesProvider);
    return _AsyncSection<List<Map<String, dynamic>>>(
      title: 'Alert settings',
      value: services,
      onRefresh: () => ref.invalidate(truenasAlertServicesProvider),
      builder: (list) => list.isEmpty
          ? _infoCard([
              const TrueNasInfoRow(
                label: 'Alert services',
                value: 'None configured',
              ),
            ])
          : Column(
              children: [
                for (final service in list)
                  AppCard.surfaceOutlined(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            stringOrNull(service['name']) ??
                                stringOrNull(service['type']) ??
                                '—',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          service['enabled'] == true ? 'On' : 'Off',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// [raw] read through [word], or null when there is no value.
String? _orNull(String? raw, String Function(String) word) =>
    raw == null ? null : word(raw);
