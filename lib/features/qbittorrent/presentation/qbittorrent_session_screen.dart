import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/qbittorrent/data/qbittorrent_service.dart';
import 'package:cupola/features/qbittorrent/domain/models/qbittorrent_preferences.dart';
import 'package:cupola/features/qbittorrent/domain/models/transfer_info.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_actions.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_overview_provider.dart';
import 'package:cupola/features/qbittorrent/presentation/qbittorrent_provider.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// qBittorrent's Session tab: the settings this app can read and write on the
/// daemon, in the shape Transmission's Session tab has.
///
/// Two reads, and both are written back the same way. The session's own figures
/// (limits, alternative speeds) come from `transfer/info` and are written
/// through `transfer/setDownloadLimit` / `setUploadLimit` and
/// `transfer/toggleSpeedLimitsMode`; the daemon's preferences (queueing,
/// seeding, connections, encryption) come from `app/preferences` and are
/// written through `app/setPreferences`, one JSON object of only the keys being
/// changed. The preference fields are the ten `QbittorrentPreferences` names
/// the WebUI API wiki lists, and nothing else in that document is ever read
/// into the app.
class QbittorrentSessionScreen extends ConsumerWidget {
  const QbittorrentSessionScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.qbittorrent),
      ),
    );
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.qbittorrent);
    }

    // The same three-second read as the queue: the figures the limits start
    // from are the session's, and they move while the page is open.
    ref.watchWhileLive(context, torrentPollingProvider);
    final transfer = ref.watch(transferInfoProvider);

    return AmbientScaffold(
      accent: ServiceKey.qbittorrent.accent,
      body: Padding(
        // The host's two bands and the status bar the upper one consumes: this
        // page has no `SafeArea` and no app bar to take the inset off.
        padding: EdgeInsets.only(
          top: topPadding + MediaQuery.paddingOf(context).top,
        ),
        child: AsyncValueWidget<TransferInfo>(
          value: transfer,
          serviceName: 'qBittorrent session',
          loadingLabel: 'Loading qBittorrent session settings',
          onRetry: () {
            clearQbittorrentLoginRefusal(ref);
            ref.invalidate(transferInfoProvider);
          },
          skeleton: const ListRowsShimmer(count: 4),
          data: (info) => _QbittorrentSessionBody(info: info),
        ),
      ),
    );
  }
}

class _QbittorrentSessionBody extends ConsumerStatefulWidget {
  const _QbittorrentSessionBody({required this.info});

  final TransferInfo info;

  @override
  ConsumerState<_QbittorrentSessionBody> createState() =>
      _QbittorrentSessionBodyState();
}

class _QbittorrentSessionBodyState
    extends ConsumerState<_QbittorrentSessionBody> {
  bool _saving = false;

  TransferInfo get info => widget.info;

  @override
  Widget build(BuildContext context) {
    final well = ServiceTabWell.insetOf(context);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(transferInfoProvider);
        // The preferences groups below are this page too: a pull is the
        // person's ask to re-read, and leaving them stale until a write
        // showed toggles for a position the daemon had moved on from.
        ref.invalidate(qbittorrentPreferencesProvider);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter + well,
          AppSpacing.m,
          AppSpacing.gutter + well,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          if (_saving)
            Semantics(
              label: 'Saving qBittorrent session settings',
              child: const LinearProgressIndicator(),
            ),
          _SettingsSection(
            title: 'Limits',
            children: [
              _limitRow(
                icon: Symbols.south_rounded,
                title: 'Download limit',
                value: info.dlRateLimit,
                onTap: () => _editLimit(isDownload: true),
              ),
              _limitRow(
                icon: Symbols.north_rounded,
                title: 'Upload limit',
                value: info.upRateLimit,
                onTap: () => _editLimit(isDownload: false),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.gutter),
          _SettingsSection(
            title: 'Alternative speeds',
            children: [
              _toggleRow(
                icon: Symbols.shield_moon_rounded,
                title: 'Alternative speed limits',
                value: info.altSpeedEnabled,
                subtitle: info.altSpeedEnabled
                    ? 'The alternative limits are in force'
                    : 'The limits above are in force',
                onChanged: (_) => _toggleAlternative(),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.gutter),
          // A section of the page, not the page: a failure here is one line in
          // the slot the rows would fill, under a header that is still standing,
          // and it names the connection it went to.
          AsyncValueWidget<QbittorrentPreferences>.section(
            value: ref.watch(qbittorrentPreferencesProvider),
            service: ServiceKey.qbittorrent,
            consequence: 'the daemon settings are not shown',
            instanceId: ref
                .watch(activeInstanceProvider(ServiceKey.qbittorrent))
                ?.id,
            onRetry: () {
              clearQbittorrentLoginRefusal(ref);
              ref.invalidate(qbittorrentPreferencesProvider);
            },
            skeleton: const ListRowsShimmer(count: 6),
            data: _preferencesGroups,
          ),
        ],
      ),
    );
  }

  /// The four groups the preferences document fills.
  Widget _preferencesGroups(QbittorrentPreferences prefs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SettingsSection(
          title: 'Queueing',
          children: [
            _toggleRow(
              icon: Symbols.tune_rounded,
              title: 'Torrent queueing',
              value: prefs.queueingEnabled,
              subtitle: prefs.queueingEnabled
                  ? 'qBittorrent orders the queue'
                  : 'The queue is not ordered',
              onChanged: (value) => _writePreference(
                {'queueing_enabled': value},
                successMessage: value
                    ? 'Torrent queueing is on'
                    : 'Torrent queueing is off',
              ),
            ),
            _preferenceIntRow(
              icon: Symbols.download_rounded,
              title: 'Active downloads',
              key: 'max_active_downloads',
              value: prefs.maxActiveDownloads,
            ),
            _preferenceIntRow(
              icon: Symbols.upload_rounded,
              title: 'Active uploads',
              key: 'max_active_uploads',
              value: prefs.maxActiveUploads,
            ),
            _preferenceIntRow(
              icon: Symbols.swap_vert_rounded,
              title: 'Active torrents',
              key: 'max_active_torrents',
              value: prefs.maxActiveTorrents,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.gutter),
        _SettingsSection(
          title: 'Seeding',
          children: [
            _toggleRow(
              icon: Symbols.percent_rounded,
              title: 'Stop at ratio',
              value: prefs.maxRatioEnabled,
              subtitle: prefs.maxRatioEnabled
                  ? 'Ratio ${_figure(prefs.maxRatio, decimals: 2)}'
                  : null,
              onChanged: (value) => _writePreference(
                {'max_ratio_enabled': value},
                successMessage: value
                    ? 'The ratio limit is on'
                    : 'The ratio limit is off',
              ),
            ),
            _SessionValueRow(
              icon: Symbols.balance_rounded,
              title: 'Ratio limit',
              value: _figure(prefs.maxRatio, decimals: 2),
              hint: 'edits the ratio limit',
              onTap: _saving ? null : () => _editRatio(prefs.maxRatio),
            ),
            _SessionValueRow(
              icon: Symbols.rule_rounded,
              title: 'When the ratio is reached',
              value: prefs.maxRatioAct?.label ?? '—',
              hint: 'chooses what happens when the ratio is reached',
              onTap: _saving ? null : () => _pickRatioAction(prefs.maxRatioAct),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.gutter),
        _SettingsSection(
          title: 'Connections',
          children: [
            _preferenceIntRow(
              icon: Symbols.hub_rounded,
              title: 'Connections limit',
              key: 'max_connec',
              value: prefs.maxConnec,
            ),
            _preferenceIntRow(
              icon: Symbols.arrow_upward_rounded,
              title: 'Upload slots',
              key: 'max_uploads',
              value: prefs.maxUploads,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.gutter),
        _SettingsSection(
          title: 'Privacy',
          children: [
            _SessionValueRow(
              icon: Symbols.lock_rounded,
              title: 'Encryption',
              value: prefs.encryption?.label ?? '—',
              hint: 'chooses the encryption mode',
              onTap: _saving ? null : () => _pickEncryption(prefs.encryption),
            ),
          ],
        ),
      ],
    );
  }

  /// One integer preference row, edited in the same dialog family as the
  /// limits: the field starts from the value in force and a value that is not a
  /// figure writes nothing.
  Widget _preferenceIntRow({
    required IconData icon,
    required String title,
    required String key,
    required int? value,
  }) {
    return _SessionValueRow(
      icon: icon,
      title: title,
      value: value?.toString() ?? '—',
      hint: 'edits $title',
      onTap: _saving ? null : () => _editPreferenceInt(key, title, value),
    );
  }

  Future<void> _editPreferenceInt(
    String key,
    String title,
    int? current,
  ) async {
    final raw = await _askForNumber(
      title: title,
      current: current?.toString() ?? '',
      hint: '1 or more',
    );
    if (raw == null) return;
    final value = int.tryParse(raw);
    if (value == null || value < 1) return;
    await _writePreference({key: value}, successMessage: '$title updated');
  }

  Future<void> _editRatio(double? current) async {
    final raw = await _askForNumber(
      title: 'Ratio limit',
      current: current?.toString() ?? '',
      hint: '0 or more',
      decimal: true,
    );
    if (raw == null) return;
    final value = double.tryParse(raw.replaceAll(',', '.'));
    if (value == null || !value.isFinite || value < 0) return;
    await _writePreference({
      'max_ratio': value,
    }, successMessage: 'Ratio limit updated');
  }

  Future<String?> _askForNumber({
    required String title,
    required String current,
    required String hint,
    bool decimal = false,
  }) {
    return showDialog<String>(
      context: context,
      builder: (_) => ValueFieldDialog<String>(
        title: title,
        initialText: current,
        labelText: title,
        hintText: hint,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        resultOf: (raw) => raw.trim(),
      ),
    );
  }

  Future<void> _pickRatioAction(QbittorrentRatioAction? current) async {
    final picked = await _pickEnum<QbittorrentRatioAction>(
      title: 'When the ratio is reached',
      icon: Symbols.rule_rounded,
      values: QbittorrentRatioAction.values,
      labelOf: (value) => value.label,
      current: current,
    );
    if (picked == null) return;
    await _writePreference({
      'max_ratio_act': picked.code,
    }, successMessage: 'Ratio action set to ${picked.label.toLowerCase()}');
  }

  Future<void> _pickEncryption(QbittorrentEncryption? current) async {
    final picked = await _pickEnum<QbittorrentEncryption>(
      title: 'Encryption',
      icon: Symbols.lock_rounded,
      values: QbittorrentEncryption.values,
      labelOf: (value) => value.label,
      current: current,
    );
    if (picked == null) return;
    await _writePreference({
      'encryption': picked.code,
    }, successMessage: 'Encryption set to ${picked.label.toLowerCase()}');
  }

  /// One choice from a short, closed list, in the sheet the file priorities in
  /// this feature already use.
  Future<T?> _pickEnum<T>({
    required String title,
    required IconData icon,
    required List<T> values,
    required String Function(T value) labelOf,
    required T? current,
  }) {
    return AppBottomSheet.show<T>(
      context: context,
      title: title,
      icon: icon,
      // The queue's own accent, as every sheet on a qBittorrent page.
      accent: ServiceKey.qbittorrent.accent,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final value in values)
            ListTile(
              dense: true,
              title: Text(labelOf(value)),
              trailing: value == current
                  ? Icon(
                      Symbols.check_rounded,
                      color: Theme.of(ctx).colorScheme.onSurface,
                      size: DesignTokens.sizeIcon,
                    )
                  : null,
              onTap: () => Navigator.of(ctx).pop(value),
            ),
        ],
      ),
    );
  }

  /// One preference write, as the wiki's *Set application preferences* asks for
  /// it: only the keys being changed. The read is invalidated after it, and a
  /// write that may have landed is read back (`runServiceAction`).
  Future<void> _writePreference(
    Map<String, Object> values, {
    required String successMessage,
  }) {
    return _write(
      (service) => service.setPreferences(values),
      successMessage: successMessage,
      invalidate: [qbittorrentPreferencesProvider],
    );
  }

  /// A limit row: the figure in force, or *no limit*, in the words the
  /// Overview's Session region uses for the same number.
  Widget _limitRow({
    required IconData icon,
    required String title,
    required int value,
    required VoidCallback onTap,
  }) {
    return _SessionValueRow(
      icon: icon,
      title: title,
      value: qbittorrentGlobalLimitLabel(value),
      hint: 'edits the $title',
      onTap: _saving ? null : onTap,
    );
  }

  Widget _toggleRow({
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    String? subtitle,
  }) {
    return _SessionToggleRow(
      icon: icon,
      title: title,
      value: value,
      subtitle: subtitle,
      enabled: !_saving,
      onChanged: onChanged,
    );
  }

  Future<void> _editLimit({required bool isDownload}) async {
    final current = isDownload ? info.dlRateLimit : info.upRateLimit;
    final result = await showSpeedLimitDialog(
      context,
      title: isDownload ? 'Download limit' : 'Upload limit',
      currentLimitBytes: current > 0 ? current : 0,
    );
    if (result == null || !mounted) return;
    // Not a figure: nothing is written rather than clearing a live limit.
    final bytes = result.bytesPerSecond;
    if (bytes == null) return;
    final label = bytes == 0 ? 'no limit' : withUnit(bytes ~/ 1024, 'KB/s');
    await _write(
      (service) => isDownload
          ? service.setGlobalDownloadLimit(bytes)
          : service.setGlobalUploadLimit(bytes),
      successMessage: isDownload
          ? 'Download limit set to $label'
          : 'Upload limit set to $label',
    );
  }

  Future<void> _toggleAlternative() => _write(
    (service) => service.toggleAlternativeSpeedLimits(),
    successMessage: 'Alternative speed limits toggled',
  );

  /// Every write here is one whose outcome the caller cannot read from the
  /// reply: [runTorrentAction] therefore invalidates the read on failure too
  /// (`refreshOnFailure`), and a write that may have landed is read back before
  /// the page offers it again.
  Future<void> _write(
    Future<void> Function(QbittorrentService service) action, {
    required String successMessage,
    List<ProviderOrFamily>? invalidate,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    await runTorrentAction(
      context,
      ref,
      action: (service) => action(service),
      successMessage: successMessage,
      failureMessage: 'Could not update the qBittorrent session',
      // The figures the rows start from are the session's own: every write
      // reads them again, and a write that may have landed is read back before
      // the page offers it again (`runServiceAction`).
      invalidate: invalidate ?? [transferInfoProvider],
    );
    if (mounted) setState(() => _saving = false);
  }
}

/// A number the daemon reported, or an em dash when it did not: an absent
/// preference and a preference set to zero are different facts.
String _figure(num? value, {int decimals = 0}) =>
    value == null ? '—' : value.toStringAsFixed(decimals);

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader.flush(title: title, showChevron: false),
      const SizedBox(height: AppSpacing.m),
      SettingsGroupCard(children: children),
    ],
  );
}

class _SessionValueRow extends StatelessWidget {
  const _SessionValueRow({
    required this.icon,
    required this.title,
    required this.value,
    this.hint,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return SettingsCard.grouped(
      leading: Icon(icon, size: DesignTokens.sizeIcon),
      title: title,
      // The value is the row's subject, not decoration: the card composes its
      // spoken name from title and subtitle, so it is handed the pair.
      semanticLabel: '$title, $value',
      trailing: Text(
        value,
        textAlign: TextAlign.end,
        style: Theme.of(context).textTheme.labelLarge!.weight(FontWeight.w600),
      ),
      onTap: onTap,
      accentColor: ServiceKey.qbittorrent.accent,
      semanticHint: onTap == null ? null : hint,
    );
  }
}

class _SessionToggleRow extends StatelessWidget {
  const _SessionToggleRow({
    required this.icon,
    required this.title,
    required this.value,
    required this.enabled,
    required this.onChanged,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final state = value ? 'On' : 'Off';
    final spoken = [title, state, ?subtitle].join(', ');
    final activate = enabled ? () => onChanged(!value) : null;
    return Semantics(
      container: true,
      enabled: enabled,
      toggled: value,
      label: spoken,
      hint: enabled ? 'toggles $title' : 'saving another setting',
      onTap: activate,
      child: ExcludeSemantics(
        child: SettingsCard.grouped(
          leading: Icon(icon, size: DesignTokens.sizeIcon),
          title: title,
          subtitle: subtitle,
          trailing: IgnorePointer(
            child: Switch(value: value, onChanged: enabled ? onChanged : null),
          ),
          onTap: activate,
          accentColor: ServiceKey.qbittorrent.accent,
        ),
      ),
    );
  }
}
