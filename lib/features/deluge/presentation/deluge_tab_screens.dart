import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/services/presentation/service_tab_well.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/deluge/data/deluge_client.dart';
import 'package:cupola/features/deluge/domain/models/deluge_models.dart';
import 'package:cupola/features/deluge/presentation/deluge_actions.dart';
import 'package:cupola/features/deluge/presentation/deluge_overview_provider.dart';
import 'package:cupola/features/deluge/presentation/deluge_provider.dart';
import 'package:cupola/features/deluge/presentation/widgets/deluge_label_field.dart';

/// Deluge's labels: one a torrent, out of the list its Label plugin keeps.
///
/// The plugin ships with Deluge and starts switched off, and without it there
/// is nothing to file torrents by. So the page has a state of its own for that,
/// with the switch in it.
class DelugeLabelsScreen extends ConsumerStatefulWidget {
  const DelugeLabelsScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  ConsumerState<DelugeLabelsScreen> createState() => _DelugeLabelsScreenState();
}

class _DelugeLabelsScreenState extends ConsumerState<DelugeLabelsScreen> {
  String? _selectedLabel;

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.deluge),
      ),
    );
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.deluge);
    }

    // The same three-second read as the Queue tab: the labels and their counts
    // move with the torrents, so they move with the poll.
    ref.watchWhileLive(context, delugePollingProvider);
    final snapshot = ref.watch(delugeSnapshotProvider);

    return AmbientScaffold(
      accent: ServiceKey.deluge.accent,
      body: Padding(
        // The host's two bands and the status bar the upper one consumes:
        // this page has no `SafeArea` and no app bar to take the inset off.
        padding: EdgeInsets.only(
          top: widget.topPadding + MediaQuery.paddingOf(context).top,
        ),
        child: AsyncValueWidget<DelugeSnapshot>(
          value: snapshot,
          serviceName: 'Deluge labels',
          loadingLabel: 'Loading Deluge labels',
          onRetry: () => ref.invalidate(delugeSnapshotProvider),
          skeleton: const ListRowsShimmer(count: 6),
          data: (value) => switch (delugeLabelTallies(value)) {
            null => AppEmptyStatePage(
              emptyState: AppEmptyState(
                icon: Symbols.label_off_rounded,
                title: 'Labels are off',
                message:
                    'Deluge files torrents with its Label plugin, which is '
                    'switched off on this server.',
                accentColor: ServiceKey.deluge.accent,
                action: FilledButton(
                  onPressed: _turnOn,
                  child: const Text('Turn on labels'),
                ),
              ),
            ),
            _ when value.torrents.isEmpty => AppEmptyStatePage(
              emptyState: AppEmptyState(
                icon: Symbols.label_off_rounded,
                title: 'No torrents to label',
                message: 'A label can be given after a torrent is added.',
                accentColor: ServiceKey.deluge.accent,
              ),
            ),
            final tallies => _labelsBody(context, value.torrents, tallies),
          },
        ),
      ),
    );
  }

  Widget _labelsBody(
    BuildContext context,
    List<DelugeTorrent> torrents,
    List<DelugeLabelTally> tallies,
  ) {
    final well = ServiceTabWell.insetOf(context);
    final labels = tallies.map((item) => item.label).toList(growable: false);
    final selected = labels.contains(_selectedLabel) ? _selectedLabel : null;
    final visible = selected == null
        ? torrents
        : torrents
              .where((torrent) => torrent.label == selected)
              .toList(growable: false);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(delugeSnapshotProvider);
        await Future<void>.delayed(AppAnimation.durationMd);
      },
      // A `CustomScrollView`, not a `ListView(children:)`: the rows are every
      // torrent the daemon holds, one or two thousand on a seedbox, and
      // `setState` fires on every pill tap. Only the rows go lazy.
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: well),
            sliver: SliverList.list(
              children: [
                SectionHeader(
                  title: 'Labels',
                  subtitle: tallies.isEmpty ? 'None yet' : '${tallies.length}',
                  showChevron: false,
                ),
                const SizedBox(height: AppSpacing.m),
                SelectionPills<String?>(
                  values: [null, ...labels],
                  selected: selected,
                  labelBuilder: (label) {
                    if (label == null) return 'All\u00A0· ${torrents.length}';
                    final count = tallies
                        .firstWhere((item) => item.label == label)
                        .count;
                    return '$label\u00A0· $count';
                  },
                  onSelected: (label) => setState(() => _selectedLabel = label),
                ),
                SectionHeader(
                  title: 'Torrents',
                  subtitle: selected == null
                      ? '${torrents.length}'
                      : '${visible.length} of ${torrents.length}',
                  showChevron: false,
                ),
                const SizedBox(height: AppSpacing.m),
              ],
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.gutter + well,
              0,
              AppSpacing.gutter + well,
              FloatingNavBarMetrics.getScrollViewBottomPadding(context),
            ),
            sliver: visible.isEmpty
                ? const SliverToBoxAdapter(
                    child: AppEmptyState.inline(
                      icon: Symbols.filter_alt_off_rounded,
                      title: 'No torrents with this label',
                    ),
                  )
                : SliverList.separated(
                    itemCount: visible.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.m),
                    itemBuilder: (context, index) => _TorrentLabelRow(
                      torrent: visible[index],
                      onEdit: () => _editLabel(visible[index], labels),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _turnOn() => runDelugeAction(
    context,
    ref,
    action: (client) => client.enableLabels(),
    successMessage: 'Labels are on',
    failureMessage: 'Could not turn on labels',
    invalidate: delugeReadAfterWrite,
  );

  Future<void> _editLabel(DelugeTorrent torrent, List<String> labels) async {
    final label = await showDialog<String>(
      context: context,
      builder: (_) => _LabelDialog(torrent: torrent, labels: labels),
    );
    if (label == null || !mounted) return;

    await runDelugeAction(
      context,
      ref,
      action: (client) => client.setLabel(torrent.hash, label),
      successMessage: label.isEmpty ? 'Label cleared' : 'Label updated',
      failureMessage: 'Could not update the label',
      invalidate: delugeReadAfterWrite,
    );
  }
}

class _TorrentLabelRow extends StatelessWidget {
  const _TorrentLabelRow({required this.torrent, required this.onEdit});

  final DelugeTorrent torrent;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = torrent.label;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '${torrent.name}, ${label.isEmpty ? 'No label' : label}',
      child: AppCard.outlined(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Symbols.sell_rounded,
                color: theme.colorScheme.onSurfaceVariant,
                size: DesignTokens.sizeIcon,
              ),
            ),
            const SizedBox(width: AppSpacing.l),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      torrent.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.rowTitle(theme.brightness),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (label.isEmpty)
                      Text(
                        'No label',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: CupolaThemeColors.of(context).dimText,
                        ),
                      )
                    else
                      TagChip(text: label),
                  ],
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.m),
            IconButton(
              key: ValueKey('deluge-label-edit-${torrent.hash}'),
              onPressed: onEdit,
              tooltip: 'Edit the label of ${torrent.name}',
              icon: const Icon(
                Symbols.edit_rounded,
                size: DesignTokens.sizeIcon,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pops with the label to write, empty to take it away, or null on Cancel.
class _LabelDialog extends StatefulWidget {
  const _LabelDialog({required this.torrent, required this.labels});

  final DelugeTorrent torrent;
  final List<String> labels;

  @override
  State<_LabelDialog> createState() => _LabelDialogState();
}

class _LabelDialogState extends State<_LabelDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.torrent.label,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final label = DelugeClient.normaliseLabel(_controller.text);
    if (label.isNotEmpty && !DelugeClient.isValidLabel(label)) {
      setState(() => _error = delugeLabelRule);
      return;
    }
    Navigator.of(context).pop(label);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Label for ${widget.torrent.name}'),
      scrollable: true,
      content: DelugeLabelField(
        controller: _controller,
        labels: widget.labels,
        autofocus: true,
        errorText: _error,
        onChanged: () => setState(() => _error = null),
        onSubmitted: _submit,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

/// The settings of the daemon worth changing from a phone, out of the hundred
/// or so its own preferences hold. The figures are Deluge's, in its units.
class DelugeSessionScreen extends ConsumerWidget {
  const DelugeSessionScreen({super.key, this.topPadding = 0});

  final double topPadding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.deluge),
      ),
    );
    if (!configured) {
      return NotConfiguredPlaceholder.forService(ServiceKey.deluge);
    }

    final session = ref.watch(delugeSessionProvider);
    return AmbientScaffold(
      accent: ServiceKey.deluge.accent,
      body: Padding(
        // The host's two bands and the status bar the upper one consumes:
        // this page has no `SafeArea` and no app bar to take the inset off.
        padding: EdgeInsets.only(
          top: topPadding + MediaQuery.paddingOf(context).top,
        ),
        child: AsyncValueWidget<DelugeSession>(
          value: session,
          serviceName: 'Deluge session',
          loadingLabel: 'Loading Deluge session settings',
          onRetry: () => ref.invalidate(delugeSessionProvider),
          skeleton: const ListRowsShimmer(count: 8),
          data: (value) => _DelugeSessionBody(session: value),
        ),
      ),
    );
  }
}

class _DelugeSessionBody extends ConsumerStatefulWidget {
  const _DelugeSessionBody({required this.session});

  final DelugeSession session;

  @override
  ConsumerState<_DelugeSessionBody> createState() => _DelugeSessionBodyState();
}

class _DelugeSessionBodyState extends ConsumerState<_DelugeSessionBody> {
  bool _saving = false;

  DelugeSession get session => widget.session;

  @override
  Widget build(BuildContext context) {
    final well = ServiceTabWell.insetOf(context);
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(delugeSessionProvider);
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
          _DaemonCard(session: session),
          if (_saving) ...[
            const SizedBox(height: AppSpacing.m),
            Semantics(
              label: 'Saving Deluge session settings',
              child: const LinearProgressIndicator(),
            ),
          ],
          const SizedBox(height: AppSpacing.gutter),
          _SettingsSection(
            title: 'Speed',
            children: [
              _valueRow(
                icon: Symbols.south_rounded,
                title: 'Download limit',
                value: delugeLimitLabel(session.downloadLimitKb),
                hint: 'edits the global download limit',
                onTap: () => _editLimit(isDownload: true),
              ),
              _valueRow(
                icon: Symbols.north_rounded,
                title: 'Upload limit',
                value: delugeLimitLabel(session.uploadLimitKb),
                hint: 'edits the global upload limit',
                onTap: () => _editLimit(isDownload: false),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.gutter),
          _SettingsSection(
            title: 'Connection',
            children: [
              _valueRow(
                icon: Symbols.router_rounded,
                title: 'Port',
                // The one in use, which is the one a router has to forward;
                // the one that was set, when Deluge did not say.
                value: _figure(session.activePort ?? session.listenPort),
                hint: 'edits the port',
                onTap: () => _editInt(
                  title: 'Port',
                  current: session.randomPort
                      ? session.activePort
                      : session.listenPort,
                  min: 1,
                  max: 65535,
                  // A port chosen by hand is not in force while Deluge draws
                  // one at random, so the one write turns that off.
                  onSave: (value) => _write(
                    (client) => client.setSessionPreferences(
                      listenPort: value,
                      randomPort: false,
                    ),
                    successMessage: 'Port updated',
                  ),
                ),
              ),
              _toggleRow(
                icon: Symbols.shuffle_rounded,
                title: 'Random port',
                value: session.randomPort,
                onChanged: (value) => _write(
                  (client) => client.setSessionPreferences(randomPort: value),
                  successMessage: 'Random port preference updated',
                ),
              ),
              _toggleRow(
                icon: Symbols.device_hub_rounded,
                title: 'UPnP',
                value: session.upnp,
                onChanged: (value) => _write(
                  (client) => client.setSessionPreferences(upnp: value),
                  successMessage: 'UPnP preference updated',
                ),
              ),
              _toggleRow(
                icon: Symbols.device_hub_rounded,
                title: 'NAT-PMP',
                value: session.natPmp,
                onChanged: (value) => _write(
                  (client) => client.setSessionPreferences(natPmp: value),
                  successMessage: 'NAT-PMP preference updated',
                ),
              ),
              _valueRow(
                icon: Symbols.lock_rounded,
                title: 'Encryption',
                value: _encryptionLabel(session),
                hint: 'edits peer encryption',
                onTap: _editEncryption,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.gutter),
          _SettingsSection(
            title: 'Peers',
            children: [
              _valueRow(
                icon: Symbols.groups_rounded,
                title: 'Global connection limit',
                value: _limit(session.maxConnections),
                hint: 'edits the global connection limit',
                onTap: () => _editCount(
                  title: 'Global connection limit',
                  current: session.maxConnections,
                  min: 1,
                  onSave: (value) => _write(
                    (client) =>
                        client.setSessionPreferences(maxConnections: value),
                    successMessage: 'Global connection limit updated',
                  ),
                ),
              ),
              _toggleRow(
                icon: Symbols.hub_rounded,
                title: 'DHT',
                value: session.dht,
                onChanged: (value) => _write(
                  (client) => client.setSessionPreferences(dht: value),
                  successMessage: 'DHT preference updated',
                ),
              ),
              _toggleRow(
                icon: Symbols.swap_horiz_rounded,
                title: 'Peer exchange',
                value: session.peerExchange,
                onChanged: (value) => _write(
                  (client) => client.setSessionPreferences(peerExchange: value),
                  successMessage: 'Peer exchange preference updated',
                ),
              ),
              _toggleRow(
                icon: Symbols.lan_rounded,
                title: 'Local peer discovery',
                value: session.localDiscovery,
                onChanged: (value) => _write(
                  (client) =>
                      client.setSessionPreferences(localDiscovery: value),
                  successMessage: 'Local discovery preference updated',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.gutter),
          _SettingsSection(
            title: 'Queues',
            children: [
              _valueRow(
                icon: Symbols.download_rounded,
                title: 'Active downloads',
                value: _limit(session.maxActiveDownloading),
                hint: 'edits how many torrents download at once',
                onTap: () => _editCount(
                  title: 'Active downloads',
                  current: session.maxActiveDownloading,
                  onSave: (value) => _write(
                    (client) => client.setSessionPreferences(
                      maxActiveDownloading: value,
                    ),
                    successMessage: 'Active downloads updated',
                  ),
                ),
              ),
              _valueRow(
                icon: Symbols.upload_rounded,
                title: 'Active seeds',
                value: _limit(session.maxActiveSeeding),
                hint: 'edits how many torrents seed at once',
                onTap: () => _editCount(
                  title: 'Active seeds',
                  current: session.maxActiveSeeding,
                  onSave: (value) => _write(
                    (client) =>
                        client.setSessionPreferences(maxActiveSeeding: value),
                    successMessage: 'Active seeds updated',
                  ),
                ),
              ),
              _valueRow(
                icon: Symbols.format_list_numbered_rounded,
                title: 'Active torrents in all',
                value: _limit(session.maxActive),
                hint: 'edits how many torrents are active at once',
                onTap: () => _editCount(
                  title: 'Active torrents in all',
                  current: session.maxActive,
                  onSave: (value) => _write(
                    (client) => client.setSessionPreferences(maxActive: value),
                    successMessage: 'Active torrents updated',
                  ),
                ),
              ),
              _toggleRow(
                icon: Symbols.speed_rounded,
                title: 'Do not count slow torrents',
                value: session.ignoreSlowTorrents,
                onChanged: (value) => _write(
                  (client) =>
                      client.setSessionPreferences(ignoreSlowTorrents: value),
                  successMessage: 'Slow torrents preference updated',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.gutter),
          // Deluge copies these onto a torrent as it is added and never looks at
          // them again, so changing one leaves the torrents already there as they
          // are. The heading says so.
          _SettingsSection(
            title: 'For new torrents',
            children: [
              _toggleRow(
                icon: Symbols.play_arrow_rounded,
                title: 'Start added torrents',
                value: !session.addPaused,
                onChanged: (value) => _write(
                  (client) => client.setSessionPreferences(addPaused: !value),
                  successMessage: 'Start preference updated',
                ),
              ),
              _toggleRow(
                icon: Symbols.vertical_align_top_rounded,
                title: 'New torrents to the top',
                value: session.queueNewToTop,
                onChanged: (value) => _write(
                  (client) =>
                      client.setSessionPreferences(queueNewToTop: value),
                  successMessage: 'Queue preference updated',
                ),
              ),
              _valueRow(
                icon: Symbols.group_rounded,
                title: 'Per-torrent connection limit',
                value: _limit(session.maxConnectionsPerTorrent),
                hint: 'edits the per-torrent connection limit',
                onTap: () => _editCount(
                  title: 'Per-torrent connection limit',
                  current: session.maxConnectionsPerTorrent,
                  min: 1,
                  onSave: (value) => _write(
                    (client) => client.setSessionPreferences(
                      maxConnectionsPerTorrent: value,
                    ),
                    successMessage: 'Per-torrent connection limit updated',
                  ),
                ),
              ),
              _toggleRow(
                icon: Symbols.percent_rounded,
                title: 'Stop at ratio',
                value: session.stopSeedAtRatio,
                subtitle: session.stopSeedAtRatio
                    ? 'Ratio ${_ratio(session.stopSeedRatio)}'
                    : null,
                onChanged: (value) => _write(
                  (client) =>
                      client.setSessionPreferences(stopSeedAtRatio: value),
                  successMessage: 'Seed ratio preference updated',
                ),
              ),
              _valueRow(
                icon: Symbols.balance_rounded,
                title: 'Seed ratio limit',
                value: _ratio(session.stopSeedRatio),
                hint: 'edits the seed ratio limit',
                onTap: () => _editDouble(
                  title: 'Seed ratio limit',
                  current: session.stopSeedRatio,
                  min: 0,
                  onSave: (value) => _write(
                    (client) =>
                        client.setSessionPreferences(stopSeedRatio: value),
                    successMessage: 'Seed ratio limit updated',
                  ),
                ),
              ),
              _toggleRow(
                icon: Symbols.delete_rounded,
                title: 'Remove at ratio',
                value: session.removeSeedAtRatio,
                // Deluge removes only what it also stops, so alone this does
                // nothing. The files stay on disk either way.
                subtitle: session.stopSeedAtRatio
                    ? 'The files stay on disk'
                    : 'Only with Stop at ratio on',
                onChanged: (value) => _write(
                  (client) =>
                      client.setSessionPreferences(removeSeedAtRatio: value),
                  successMessage: 'Remove preference updated',
                ),
              ),
              _toggleRow(
                icon: Symbols.hard_drive_rounded,
                title: 'Reserve disk space first',
                value: session.preAllocate,
                onChanged: (value) => _write(
                  (client) => client.setSessionPreferences(preAllocate: value),
                  successMessage: 'Disk space preference updated',
                ),
              ),
            ],
          ),
        ],
      ),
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

  Widget _valueRow({
    required IconData icon,
    required String title,
    required String value,
    String? hint,
    VoidCallback? onTap,
  }) {
    return _SessionValueRow(
      icon: icon,
      title: title,
      value: value,
      hint: hint,
      onTap: _saving ? null : onTap,
    );
  }

  Future<void> _write(
    Future<void> Function(DelugeClient client) action, {
    required String successMessage,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    await runDelugeAction(
      context,
      ref,
      action: action,
      successMessage: successMessage,
      failureMessage: 'Could not update the Deluge session',
      invalidate: <ProviderOrFamily>[delugeSessionProvider],
    );
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _editInt({
    required String title,
    required int? current,
    required int min,
    int? max,
    // `Future<void> Function`, not `ValueChanged`: every caller hands back a
    // `_write`, and firing that and forgetting it left `_saving` flipping back
    // before the request had answered.
    required Future<void> Function(int value) onSave,
  }) async {
    final value = await _showNumberDialog<int>(
      context,
      title: title,
      current: current?.toString() ?? '',
      parse: int.tryParse,
      valid: (value) => value >= min && (max == null || value <= max),
      range: max == null ? '$min or more' : '$min–$max',
    );
    if (value != null && mounted) await onSave(value);
  }

  /// [_editInt] for a figure Deluge can leave without a limit, which it writes
  /// as `-1` and this as an empty field.
  Future<void> _editCount({
    required String title,
    required int? current,
    int min = 0,
    required Future<void> Function(int value) onSave,
  }) async {
    final value = await _showNumberDialog<int>(
      context,
      title: title,
      current: current == null || current < 0 ? '' : '$current',
      parse: (text) => text.isEmpty ? -1 : int.tryParse(text),
      valid: (value) => value == -1 || value >= min,
      range: '$min or more, empty for no limit',
    );
    if (value != null && mounted) await onSave(value);
  }

  Future<void> _editDouble({
    required String title,
    required double? current,
    required double min,
    required Future<void> Function(double value) onSave,
  }) async {
    final value = await _showNumberDialog<double>(
      context,
      title: title,
      current: current?.toString() ?? '',
      parse: double.tryParse,
      valid: (value) => value.isFinite && value >= min,
      range: '$min or more',
      decimal: true,
    );
    if (value != null && mounted) await onSave(value);
  }

  Future<void> _editLimit({required bool isDownload}) async {
    if (_saving) return;
    await setDelugeGlobalLimit(
      context,
      ref,
      isDownload: isDownload,
      currentKb: isDownload ? session.downloadLimitKb : session.uploadLimitKb,
    );
  }

  /// One choice for both directions. Deluge keeps two, and a server that has
  /// them apart reads `Mixed` until somebody picks here.
  Future<void> _editEncryption() async {
    final value = await showDialog<DelugeEncryption>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Peer encryption'),
        children: [
          for (final value in DelugeEncryption.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(value),
              child: Text(value.label),
            ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    await _write(
      (client) => client.setSessionPreferences(encryption: value),
      successMessage: 'Encryption preference updated',
    );
  }
}

class _DaemonCard extends StatelessWidget {
  const _DaemonCard({required this.session});

  final DelugeSession session;

  @override
  Widget build(BuildContext context) {
    final version = session.version.trim().isEmpty
        ? '—'
        : session.version.trim();
    return Semantics(
      container: true,
      label: 'Deluge version $version',
      child: ExcludeSemantics(
        child: AppCard.filled(
          accentColor: ServiceKey.deluge.accent,
          child: Row(
            children: [
              const Icon(
                Symbols.settings_ethernet_rounded,
                size: DesignTokens.sizeIcon,
              ),
              const SizedBox(width: AppSpacing.l),
              Expanded(
                child: Text(
                  'Deluge $version',
                  style: AppTheme.rowTitle(Theme.of(context).brightness),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
    return Semantics(
      container: true,
      button: onTap != null,
      label: '$title, $value',
      hint: onTap == null ? null : hint,
      onTap: onTap,
      child: ExcludeSemantics(
        child: SettingsCard.grouped(
          leading: Icon(icon, size: DesignTokens.sizeIcon),
          title: title,
          trailing: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.weight(FontWeight.w600),
          ),
          onTap: onTap,
          accentColor: ServiceKey.deluge.accent,
        ),
      ),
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
          accentColor: ServiceKey.deluge.accent,
        ),
      ),
    );
  }
}

Future<T?> _showNumberDialog<T extends num>(
  BuildContext context, {
  required String title,
  required String current,
  required T? Function(String value) parse,
  required bool Function(T value) valid,
  required String range,
  bool decimal = false,
}) {
  return showDialog<T>(
    context: context,
    builder: (_) => _NumberDialog<T>(
      title: title,
      current: current,
      parse: parse,
      valid: valid,
      range: range,
      decimal: decimal,
    ),
  );
}

/// A number field with Cancel and Save, for one session preference.
///
/// The controller lives in this [State]: a `showDialog` future completes as the
/// route pops, well before the exit transition ends, so a controller disposed
/// after that `await` was gone while the field was still on screen fading out.
class _NumberDialog<T extends num> extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.current,
    required this.parse,
    required this.valid,
    required this.range,
    required this.decimal,
  });

  final String title;
  final String current;
  final T? Function(String value) parse;
  final bool Function(T value) valid;
  final String range;
  final bool decimal;

  @override
  State<_NumberDialog<T>> createState() => _NumberDialogState<T>();
}

class _NumberDialogState<T extends num> extends State<_NumberDialog<T>> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = widget.parse(_controller.text.trim());
    if (value == null || !widget.valid(value)) {
      setState(() => _error = 'Enter a value in range');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const ValueKey('deluge-session-number-field'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
        decoration: InputDecoration(
          labelText: widget.title,
          helperText: 'Accepted range: ${widget.range}',
          errorText: _error,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

String _encryptionLabel(DelugeSession session) {
  final incoming = session.encryptionIn;
  final outgoing = session.encryptionOut;
  if (incoming == null || outgoing == null) return '—';
  return incoming == outgoing ? incoming.label : 'Mixed';
}

/// A figure the daemon reported, or an em dash when it did not report one:
/// zero is a value, not an absence.
String _figure(num? value) => value == null ? '—' : '$value';

/// [_figure] for one Deluge can leave without a limit, which it writes `-1`.
String _limit(int? value) =>
    value != null && value < 0 ? 'No limit' : _figure(value);

/// A seed ratio to two places, or an em dash when the daemon has no opinion.
String _ratio(double? value) => value == null ? '—' : value.toStringAsFixed(2);
