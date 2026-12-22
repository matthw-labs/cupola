import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/gated_poll.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/cupola_back_button.dart';
import 'package:cupola/core/widgets/app_bottom_sheet.dart';
import 'package:cupola/core/widgets/app_card.dart';
import 'package:cupola/core/widgets/app_error_state.dart';
import 'package:cupola/core/widgets/app_skeleton.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/features/settings/data/connection_reach_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_address.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/domain/models/network.dart';
import 'package:cupola/features/truenas/domain/truenas_capability.dart';
import 'package:cupola/features/truenas/domain/truenas_interface.dart';
import 'package:cupola/features/truenas/domain/truenas_network.dart';
import 'package:cupola/features/truenas/domain/truenas_version.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_interface_trial.dart';
import 'package:cupola/features/truenas/presentation/system/truenas_system_providers.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';
import 'package:cupola/features/truenas/presentation/truenas_capability.dart';
import 'package:cupola/features/truenas/presentation/widgets/truenas_section_scaffold.dart';

/// The page of one interface: its address (DHCP or the first IPv4 alias), the
/// settings TrueNAS keeps read only, and, while a change is on trial, the
/// trial's frames. Opened from the Network page's interface rows.
class TrueNasInterfacePage extends ConsumerStatefulWidget {
  const TrueNasInterfacePage({super.key, required this.interfaceName});

  final String interfaceName;

  @override
  ConsumerState<TrueNasInterfacePage> createState() =>
      _TrueNasInterfacePageState();
}

class _TrueNasInterfacePageState extends ConsumerState<TrueNasInterfacePage> {
  final _address = TextEditingController();
  String? _seededFor;
  bool _dhcp = false;
  bool _touched = false;
  String? _refusal;
  bool _sheetOpen = false;

  /// True while the review reads what TrueNAS keeps; the button shows a spinner
  /// and a second tap does nothing.
  bool _reviewing = false;

  /// True from the review's confirmation until the start comes back: the form
  /// holds still while the change stages and commits, so no second review
  /// races it and no edit is silently irrelevant.
  bool _starting = false;

  bool get _formBusy => _reviewing || _starting;

  static const _whyBlocked =
      'Cupola is waiting for TrueNAS to keep or undo this change. '
      'You can leave once it has.';

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      unawaited(ref.read(truenasInterfaceTrialProvider.notifier).attach());
    });
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  /// Seeds the form from the interface as TrueNAS holds it, again whenever
  /// TrueNAS holds something else (a kept trial, or the old settings back).
  void _seed(TrueNasInterface iface) {
    final signature =
        '${iface.ipv4Dhcp}|${firstIpv4Text(iface.configuredAliases)}';
    if (signature == _seededFor) return;
    _seededFor = signature;
    _dhcp = iface.ipv4Dhcp ?? false;
    _address.text = firstIpv4Text(iface.configuredAliases) ?? '';
    _touched = false;
    _refusal = null;
  }

  bool _running(TrueNasTrial trial) =>
      trial is TrialTrying ||
      trial is TrialNotReached ||
      trial is TrialReached ||
      trial is TrialReturning;

  void _tick() {
    final notifier = ref.read(truenasInterfaceTrialProvider.notifier);
    unawaited(
      notifier.poll().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  void _showOthers(TrialKept kept) {
    if (_sheetOpen) return;
    _sheetOpen = true;
    final notifier = ref.read(truenasInterfaceTrialProvider.notifier);
    unawaited(
      AppBottomSheet.show<void>(
        context: context,
        title: 'Other services on ${kept.run.oldHost}',
        accent: ServiceKey.truenas.accent,
        showClose: true,
        builder: (sheetContext) => TrueNasMoveServicesSheet(
          newHost: kept.run.newHost,
          services: kept.movable,
          onMove: (ids) {
            Navigator.of(sheetContext).pop();
            unawaited(notifier.moveOthers(ids));
          },
          onNotNow: () => Navigator.of(sheetContext).pop(),
        ),
      ).then((_) {
        _sheetOpen = false;
        notifier.skipOthers();
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final interfaces = ref.watch(truenasInterfacesProvider);
    final trial = ref.watch(truenasInterfaceTrialProvider);
    final every = truenasTrialPollEvery(trial);
    ref.listen<TrueNasTrial>(truenasInterfaceTrialProvider, (_, next) {
      // TrueNAS holds the old settings again: the form takes them back, once.
      if (next is TrialIdle && next.reverted) _seededFor = null;
      if (next is TrialKept && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _showOthers(next);
        });
      }
    });

    final body = interfaces.when(
      loading: () => AppSkeleton.listRows(count: 3),
      error: (e, _) => AppErrorState(
        error: e,
        service: ServiceKey.truenas,
        onRetry: () => ref.invalidate(truenasInterfacesProvider),
      ),
      data: (list) {
        final iface = list
            .where((i) => i.name == widget.interfaceName)
            .firstOrNull;
        if (iface == null) {
          return const Text('TrueNAS has no interface by this name.');
        }
        _seed(iface);
        return _page(iface, trial);
      },
    );

    final subtitle = interfaces.asData?.value
        .where((i) => i.name == widget.interfaceName)
        .firstOrNull;
    final running = _running(trial);
    return PopScope(
      canPop: !running,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        SnackBarHelper.info(context, _whyBlocked);
      },
      child: VisibilityPoller(
        id: 'truenas-interface-trial',
        interval: TrueNasInterfaceTrial.pollEvery,
        enabled: every != null,
        onTick: _tick,
        child: TrueNasSectionScaffold(
          title: widget.interfaceName,
          subtitle: subtitle == null ? null : _subtitle(subtitle),
          capabilityAreas: {TrueNasCapabilityArea.networkInterface.key},
          leading: running ? _blockedBack() : null,
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.l),
            child: body,
          ),
        ),
      ),
    );
  }

  /// The state and the mode, as the sub line: `Up · fixed address`.
  String _subtitle(TrueNasInterface iface) {
    final state = iface.linkState == null
        ? null
        : linkStateWord(iface.linkState!).label;
    // An interface with no address holds none: the same rule as the Network
    // page's `No address`, so a fixed mode never reads over nothing.
    final mode = switch (iface.ipv4Dhcp) {
      true => 'DHCP',
      false => iface.addresses.isEmpty ? 'No address' : 'fixed address',
      null => iface.addresses.isEmpty ? 'No address' : null,
    };
    return [?state, ?mode].join(dotSeparator);
  }

  Widget _page(TrueNasInterface iface, TrueNasTrial trial) {
    return switch (trial) {
      TrialPending() => _pendingBody(),
      TrialTrying(:final run) => _countdownBody(
        run,
        seconds: _localSeconds(run),
        headline: 'Trying the new settings',
        detail:
            'Cupola is reconnecting at ${run.newHost}. TrueNAS goes back in '
            'the time shown unless the settings are kept.',
      ),
      TrialNotReached(:final run, :final notice) => _countdownBody(
        run,
        seconds: _localSeconds(run),
        headline: "Cupola can't reach TrueNAS at ${run.newHost}",
        detail:
            'TrueNAS goes back to the old settings by itself when the time '
            'shown runs out. Nothing to press.',
        amber: true,
        notice: notice,
      ),
      TrialReached(
        :final run,
        :final remaining,
        :final answeredAt,
        :final notice,
      ) =>
        _reachedBody(
          run,
          seconds: (remaining - DateTime.now().difference(answeredAt).inSeconds)
              .clamp(0, trueNasTrialSeconds),
          notice: notice,
        ),
      TrialReturning(:final run) => _returningBody(run),
      TrialUnreachable(:final run) => _unreachableBody(run),
      TrialKept() => _editBody(iface),
      TrialIdle(:final notice, :final amber) => _editBody(
        iface,
        notice: notice,
        amber: amber,
      ),
    };
  }

  int _localSeconds(TrialRun run) {
    final elapsed = DateTime.now().difference(run.sentAt).inSeconds;
    return (trueNasTrialSeconds - elapsed).clamp(0, trueNasTrialSeconds);
  }

  // ── Frames of the trial ──────────────────────────────────────────────

  Widget _pendingBody() => _statusCard(
    headline: 'TrueNAS has changes waiting',
    detail:
        'The changes to this interface are waiting to be kept or undone in '
        'TrueNAS. Cupola does not decide them from here.',
    action: _changeLink(),
  );

  Widget _countdownBody(
    TrialRun run, {
    required int seconds,
    required String headline,
    required String detail,
    bool amber = false,
    String? notice,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (notice != null) _noticeLine(notice, amber: amber),
      _statusCard(
        headline: headline,
        detail: detail,
        amber: amber,
        countdown: seconds,
      ),
    ],
  );

  Widget _reachedBody(TrialRun run, {required int seconds, String? notice}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notice != null) _noticeLine(notice, amber: false),
          _statusCard(
            headline: 'Cupola reached TrueNAS at ${run.newHost}',
            detail:
                'Keep these settings, or go back now. If you do nothing, '
                'TrueNAS goes back when the time shown runs out.',
            countdown: seconds,
            actions: [
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => unawaited(
                    ref.read(truenasInterfaceTrialProvider.notifier).keep(),
                  ),
                  child: const Text('Keep these settings'),
                ),
              ),
              const SizedBox(height: AppSpacing.m),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => unawaited(
                    ref
                        .read(truenasInterfaceTrialProvider.notifier)
                        .goBackNow(),
                  ),
                  child: const Text('Go back now'),
                ),
              ),
            ],
          ),
        ],
      );

  Widget _returningBody(TrialRun run) => _statusCard(
    headline: 'TrueNAS is going back to the old settings',
    detail: 'Cupola is reconnecting at ${run.oldHost}.',
  );

  Widget _unreachableBody(TrialRun run) => _statusCard(
    headline: "Cupola can't reach TrueNAS at ${run.oldHost}",
    detail: 'Open TrueNAS from a computer at home to see its settings.',
    amber: true,
  );

  /// The card of a trial frame: the headline, the countdown in figures, the
  /// sentence, and the actions.
  Widget _statusCard({
    required String headline,
    required String detail,
    bool amber = false,
    int? countdown,
    List<Widget> actions = const [],
    Widget? action,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final dim = CupolaThemeColors.of(context).dimText;
    return AppCard.surfaceOutlined(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (amber) ...[
                  ExcludeSemantics(
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.x2s),
                      child: Icon(
                        Symbols.warning_amber_rounded,
                        size: DesignTokens.sizeIconS,
                        color: statusToneColor(colorScheme, StatusTone.warning),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.m),
                ],
                Expanded(
                  child: Text(
                    headline,
                    style: theme.textTheme.titleSmall?.weight(FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              detail,
              style: theme.textTheme.bodySmall?.copyWith(color: dim),
            ),
            if (countdown != null) ...[
              const SizedBox(height: AppSpacing.l),
              Semantics(
                label: '$countdown seconds left',
                child: ExcludeSemantics(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '$countdown',
                        style: theme.textTheme.titleLarge?.weight(
                          FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        'seconds left',
                        style: theme.textTheme.bodySmall?.copyWith(color: dim),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.gutter),
              ...actions,
            ],
            if (action != null) ...[
              const SizedBox(height: AppSpacing.m),
              action,
            ],
          ],
        ),
      ),
    );
  }

  Widget _noticeLine(String text, {required bool amber}) {
    final colorScheme = Theme.of(context).colorScheme;
    final tone = amber ? StatusTone.warning : StatusTone.info;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.l),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.x2s),
              child: Icon(
                amber ? Symbols.warning_amber_rounded : Symbols.info_rounded,
                size: DesignTokens.sizeIconS,
                color: statusToneColor(colorScheme, tone),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.m),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  /// The back control while a trial runs: dimmed, still a 44pt target, its
  /// hint says why it is unavailable, and a press says it again.
  Widget _blockedBack() => Opacity(
    opacity: 0.4,
    child: Semantics(
      hint: _whyBlocked,
      child: CupolaBackButton(
        onPressed: () => SnackBarHelper.info(context, _whyBlocked),
      ),
    ),
  );

  Widget _changeLink() => TextButton.icon(
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      visualDensity: VisualDensity.standard,
      alignment: Alignment.centerLeft,
    ),
    onPressed: () => unawaited(_openNetworkPage()),
    icon: const Icon(Symbols.open_in_new_rounded, size: DesignTokens.sizeIconS),
    label: const Text('Change in TrueNAS'),
  );

  // ── Edit ─────────────────────────────────────────────────────────────

  Widget _editBody(
    TrueNasInterface iface, {
    String? notice,
    bool amber = false,
  }) {
    final theme = Theme.of(context);
    final dim = CupolaThemeColors.of(context).dimText;
    final cidr = _dhcp ? null : parseInterfaceAddress(_address.text);
    final error = _touched && !_dhcp
        ? interfaceAddressError(_address.text)
        : null;
    final changed =
        _dhcp != (iface.ipv4Dhcp ?? false) ||
        (!_dhcp &&
            cidr != null &&
            cidr.toString() != firstIpv4Text(iface.configuredAliases));
    final canTry = iface.configuredAliases != null && (_dhcp || cidr != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (notice != null) _noticeLine(notice, amber: amber),
        if (_refusal case final refusal?) _noticeLine(refusal, amber: true),
        if (iface.configuredAliases == null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.l),
            child: Text(
              'TrueNAS did not send the addresses of this interface, so Cupola cannot write them. Change them in TrueNAS.',
              style: theme.textTheme.bodySmall?.copyWith(color: dim),
            ),
          ),
        Text('Address', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.m),
        AppCard.surfaceOutlined(
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Get an address by DHCP'),
                    value: _dhcp,
                    onChanged: iface.configuredAliases == null || _formBusy
                        ? null
                        : (value) => setState(() {
                            _dhcp = value;
                            _refusal = null;
                          }),
                  ),
                  if (!_dhcp) ...[
                    const SizedBox(height: AppSpacing.m),
                    TextField(
                      controller: _address,
                      enabled: iface.configuredAliases != null && !_formBusy,
                      // iOS's url keyboard opens on letters; its numbers page
                      // has the digits, the dot and the slash. Other platforms
                      // keep the url keyboard, whose number pad has no slash.
                      keyboardType: defaultTargetPlatform == TargetPlatform.iOS
                          ? const TextInputType.numberWithOptions(
                              signed: true,
                              decimal: true,
                            )
                          : TextInputType.url,
                      autocorrect: false,
                      enableSuggestions: false,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9./]')),
                      ],
                      decoration: InputDecoration(
                        labelText: 'Address',
                        hintText: '192.168.1.20/24',
                        errorText: error,
                      ),
                      onChanged: (_) => setState(() {
                        _touched = true;
                        _refusal = null;
                      }),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        if (changed)
          SizedBox(
            width: double.infinity,
            child: trueNasGatedButton(
              ref: ref,
              area: TrueNasCapabilityArea.networkInterface.key,
              verbPhrase: 'change this interface',
              onTap: () => unawaited(_review(iface, cidr)),
              builder: (context, onPressed, annotate) => annotate(
                FilledButton(
                  onPressed: canTry && !_formBusy ? onPressed : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_formBusy) ...[
                        SizedBox(
                          width: DesignTokens.sizeIconXs,
                          height: DesignTokens.sizeIconXs,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.38),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.m),
                      ],
                      const Text('Review changes'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.gutter),
        Text('Other settings', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.m),
        SizedBox(width: double.infinity, child: _readOnlyCard(iface)),
      ],
    );
  }

  Widget _readOnlyCard(TrueNasInterface iface) {
    final theme = Theme.of(context);
    final aliases = iface.configuredAliases ?? const <TrueNasAlias>[];
    final ipv4 = aliases.where((a) => a.isIpv4).toList();
    final ipv6 = aliases.where((a) => !a.isIpv4).toList();
    final rows = <(String, String)>[
      if (ipv4.length > 1)
        (
          'Other IPv4 addresses',
          [
            for (final a in ipv4.skip(1)) '${a.address}/${a.netmask}',
          ].join('\n'),
        ),
      if (ipv6.isNotEmpty)
        (
          'IPv6 addresses',
          [for (final a in ipv6) '${a.address}/${a.netmask}'].join('\n'),
        ),
      if (iface.mtu != null) ('MTU', '${iface.mtu}'),
      if (iface.vlanParent != null)
        (
          'VLAN',
          '${iface.vlanParent}${iface.vlanTag == null ? '' : '$dotSeparator'
                    'tag ${iface.vlanTag}'}',
        ),
      if (iface.bridgeMembers.isNotEmpty)
        ('Bridge members', iface.bridgeMembers.join(', ')),
      if (iface.lagPorts.isNotEmpty) ('LAG ports', iface.lagPorts.join(', ')),
    ];
    return AppCard.surfaceOutlined(
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (rows.isEmpty)
                Text('None set.', style: theme.textTheme.bodySmall)
              else
                for (final (label, value) in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.m),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, style: theme.textTheme.bodySmall),
                        Text(value, style: theme.textTheme.bodyMedium),
                      ],
                    ),
                  ),
              _changeLink(),
            ],
          ),
        ),
      ),
    );
  }

  // ── Review and start ─────────────────────────────────────────────────

  Future<void> _openNetworkPage() async {
    final version = await _versionOrNull();
    if (!mounted) return;
    await openTrueNasWebUi(context, ref, trueNasNetworkWebPath(version));
  }

  Future<TrueNasVersion?> _versionOrNull() async {
    try {
      return await ref.read(truenasVersionProvider.future);
    } on Object {
      return null;
    }
  }

  Future<void> _review(TrueNasInterface iface, Ipv4Cidr? cidr) async {
    if (_formBusy) return;
    final oldAddress = firstIpv4Text(iface.configuredAliases);
    final newAddress = _dhcp ? null : cidr?.toString();
    final reach = _reachHost();
    final host = trialHostFor(
      oldHost: reach ?? '',
      dhcpAfter: _dhcp,
      onHome: _onHome(),
      iface: iface,
      newAddress: cidr?.address,
    );
    final dhcpChanged = _dhcp != (iface.ipv4Dhcp ?? false);
    final addressChanged = !_dhcp && newAddress != oldAddress;
    final changes = <(String, String, String)>[
      if (dhcpChanged || addressChanged)
        (
          'Address',
          iface.ipv4Dhcp == true ? 'DHCP' : (oldAddress ?? 'No address'),
          _dhcp ? 'DHCP' : newAddress!,
        ),
    ];
    final info = trialInfoLine(
      newHost: host.host,
      oldHost: reach ?? '',
      path: host.path,
    );
    setState(() => _reviewing = true);
    final keeps = await _keptSentence();
    if (!mounted) return;
    setState(() => _reviewing = false);
    final confirmed = await AppBottomSheet.show<bool>(
      context: context,
      title: 'Try the new settings on ${iface.name}?',
      accent: ServiceKey.truenas.accent,
      showClose: true,
      builder: (sheetContext) => TrueNasInterfaceReviewSheet(
        changes: changes,
        keeps: keeps,
        info: info,
        onTry: () => Navigator.of(sheetContext).pop(true),
        onKeep: () => Navigator.of(sheetContext).pop(false),
      ),
    );
    if (confirmed != true || !mounted) return;
    // Held until the start comes back: it stages, checks and commits over
    // seconds, and a second review (or an edit typed meanwhile) must not
    // race it. A started trial replaces this form, so the flag only ever
    // matters on the way back, with the refusal.
    setState(() => _starting = true);
    TrialStartFailure? failure;
    try {
      failure = await ref
          .read(truenasInterfaceTrialProvider.notifier)
          .start(iface: iface, ipv4Dhcp: _dhcp, address: cidr);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
    if (!mounted) return;
    setState(() => _refusal = failure?.message);
  }

  /// 25.10 only: the sentence that says which gateway and name servers the
  /// apply keeps, read before the review so the review can say it first. Null
  /// when TrueNAS keeps nothing or the server cannot say.
  Future<String?> _keptSentence() async {
    try {
      final version = await ref.read(truenasVersionProvider.future);
      if (version == null || version < const TrueNasVersion(25, 10)) {
        return null;
      }
      final api = ref.read(truenasNetworkApiProvider);
      final atRisk = await networkConfigAtRisk(api);
      if (atRisk.removed.isEmpty) return null;
      return keptNetworkSentence(
        toBeRemoved: atRisk.removed,
        gateway: atRisk.gateway,
        nameservers: atRisk.nameservers.values.toList(),
      );
    } on Object {
      return null;
    }
  }

  String? _reachHost() {
    final instance = ref.read(activeInstanceProvider(ServiceKey.truenas));
    if (instance == null) return null;
    final url = ref.read(connectionReachProvider(instance.id))?.url;
    return url == null ? null : reachedHost(url);
  }

  bool _onHome() {
    final instance = ref.read(activeInstanceProvider(ServiceKey.truenas));
    if (instance == null) return false;
    return ref.read(connectionRouteProvider(instance.id)) ==
        ConnectionRoute.home;
  }
}

/// The path of TrueNAS's Network page in its web UI, for the `Change in
/// TrueNAS` links. Below 25.10 it sits at the top level; from 25.10 it is under
/// System. An unknown version gets the newer path.
String trueNasNetworkWebPath(TrueNasVersion? version) =>
    version != null && version < const TrueNasVersion(25, 10)
    ? '/ui/network'
    : '/ui/system/network';

/// The review of an interface change before it is tried: the changed fields,
/// struck from their old value, the blue line that says what TrueNAS does, and
/// `Try for 60 seconds` / `Keep editing`.
class TrueNasInterfaceReviewSheet extends StatelessWidget {
  const TrueNasInterfaceReviewSheet({
    super.key,
    required this.changes,
    required this.info,
    required this.onTry,
    required this.onKeep,
    this.keeps,
  });

  /// (field, before, after) for each changed field.
  final List<(String, String, String)> changes;
  final String info;

  /// What the apply keeps of the gateway and name servers (25.10), said before
  /// the trial line. Null when it keeps none.
  final String? keeps;
  final VoidCallback onTry;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final dim = CupolaThemeColors.of(context).dimText;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (field, before, after) in changes) ...[
          Text(field, style: theme.textTheme.titleSmall),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.m,
            children: [
              Text(
                before,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: dim,
                  decoration: TextDecoration.lineThrough,
                  decorationColor: dim,
                ),
              ),
              Icon(
                Symbols.arrow_forward_rounded,
                size: DesignTokens.sizeIconXs,
                color: dim,
              ),
              Text(after, style: theme.textTheme.bodyMedium),
            ],
          ),
          const SizedBox(height: AppSpacing.l),
        ],
        if (keeps case final sentence?)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.m),
            child: Text(sentence, style: theme.textTheme.bodySmall),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.x2s),
                child: Icon(
                  Symbols.info_rounded,
                  size: DesignTokens.sizeIconS,
                  color: statusToneColor(colorScheme, StatusTone.info),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.m),
            Expanded(child: Text(info, style: theme.textTheme.bodySmall)),
          ],
        ),
        const SizedBox(height: AppSpacing.gutter),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onTry,
            child: const Text('Try for $trueNasTrialSeconds seconds'),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: onKeep,
            child: const Text('Keep editing'),
          ),
        ),
      ],
    );
  }
}

/// The other services at the old host after a kept move: one row each, every
/// one ticked, with `Move them to <host>` and `Not now`.
class TrueNasMoveServicesSheet extends StatefulWidget {
  const TrueNasMoveServicesSheet({
    super.key,
    required this.newHost,
    required this.services,
    required this.onMove,
    required this.onNotNow,
  });

  final String newHost;
  final List<ServiceInstance> services;
  final ValueChanged<List<String>> onMove;
  final VoidCallback onNotNow;

  @override
  State<TrueNasMoveServicesSheet> createState() =>
      _TrueNasMoveServicesSheetState();
}

class _TrueNasMoveServicesSheetState extends State<TrueNasMoveServicesSheet> {
  late final Set<String> _ticked = {for (final s in widget.services) s.id};

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final service in widget.services)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _ticked.contains(service.id),
            title: Text(_sentence(service)),
            onChanged: (value) => setState(() {
              if (value == true) {
                _ticked.add(service.id);
              } else {
                _ticked.remove(service.id);
              }
            }),
          ),
        const SizedBox(height: AppSpacing.gutter),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => widget.onMove(_ticked.toList(growable: false)),
            child: Text('Move them to ${widget.newHost}'),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: widget.onNotNow,
            child: const Text('Not now'),
          ),
        ),
      ],
    );
  }

  String _sentence(ServiceInstance service) {
    final uri = Uri.tryParse(service.url);
    final host = uri == null || uri.host.isEmpty
        ? service.url
        : (uri.hasPort ? '${uri.host}:${uri.port}' : uri.host);
    return '${service.service.title} at $host';
  }
}
