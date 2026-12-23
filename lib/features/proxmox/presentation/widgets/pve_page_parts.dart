import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/data/pve_failures.dart';
import 'package:cupola/features/proxmox/domain/pve_words.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The names a page's paths take: `{'node': 'pve', 'vmid': '100'}`.
typedef PveScope = Map<String, String>;

/// Opens a page of Proxmox's over everything else: the forms, the lists of the
/// administration, a task that was just started.
Future<T?> pushPvePage<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(
      context,
      rootNavigator: true,
    ).push<T>(MaterialPageRoute<T>(builder: builder));

/// A page over the rooms: its name in the page, a pull, and what is in it.
///
/// It stays on the connection it opened on. Its commands reach a machine, and
/// two servers can each have a VM 100: when the rooms come to show another
/// one, the page says so instead of drawing that one's.
class PvePushedPage extends ConsumerStatefulWidget {
  const PvePushedPage({
    super.key,
    required this.title,
    required this.children,
    this.summary,
    this.actions,
    this.onRefresh,
    this.fallbackTitle,
  });

  final String title;

  /// The line under the title.
  final Widget? summary;
  final List<Widget>? actions;
  final Future<void> Function()? onRefresh;

  /// Built only while the page is still about its own connection.
  final List<Widget> Function(BuildContext context) children;

  /// What the bar says where [title] is too long or not known yet.
  final String? fallbackTitle;

  @override
  ConsumerState<PvePushedPage> createState() => _PvePushedPageState();
}

class _PvePushedPageState extends ConsumerState<PvePushedPage> {
  String? _connectionId;

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.proxmox),
      ),
    );
    if (!configured) {
      return AmbientScaffold(
        accent: ServiceKey.proxmox.accent,
        appBar: GlassAppBar.inPage(pageTitle: widget.title),
        body: SafeArea(
          bottom: false,
          child: NotConfiguredPlaceholder.forService(ServiceKey.proxmox),
        ),
      );
    }
    final id = ref.watch(pveConnectionIdProvider);
    if (id.isNotEmpty) _connectionId ??= id;
    final elsewhere = _connectionId != null && _connectionId != id;

    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      children: [
        PageTitle.flush(widget.title, summary: widget.summary),
        if (elsewhere)
          Text(
            'This page is about another Proxmox, and the app shows a '
            'different one now. Go back and open it again.',
            style: Theme.of(context).textTheme.bodyMedium,
          )
        else
          ...widget.children(context),
      ],
    );
    return AmbientScaffold(
      accent: ServiceKey.proxmox.accent,
      appBar: GlassAppBar.inPage(
        pageTitle: widget.fallbackTitle ?? widget.title,
        actions: elsewhere ? null : widget.actions,
      ),
      body: SafeArea(
        bottom: false,
        child: widget.onRefresh == null || elsewhere
            ? list
            : RefreshIndicator(
                onRefresh: () async {
                  await widget.onRefresh!();
                  await Future<void>.delayed(AppAnimation.durationMd);
                },
                child: list,
              ),
      ),
    );
  }
}

/// A heading over a card, with the room the pages leave between groups.
class PveHeading extends StatelessWidget {
  const PveHeading(this.title, {super.key, this.note, this.action});

  final String title;

  /// A sentence for what the group is about.
  final String? note;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.m),
    child: action == null
        ? SectionHeader.flush(title: title, subtitle: note, showChevron: false)
        : SectionHeader.flushAction(
            title: title,
            subtitle: note,
            trailing: action,
          ),
  );
}

/// The card a group of rows sits on.
class PveCard extends StatelessWidget {
  const PveCard({super.key, required this.children, this.padded = false});

  final List<Widget> children;

  /// Whether the card insets what is in it, for text rather than for rows that
  /// carry their own inset and ink.
  final bool padded;

  @override
  Widget build(BuildContext context) => AppCard.surfaceOutlined(
    padding: padded
        ? const EdgeInsets.all(AppSpacing.l)
        : const EdgeInsets.symmetric(vertical: AppSpacing.xs),
    // The card's own decoration would hide the ink of the rows.
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

/// One line of a card: a name, what there is to say of it, how it stands and
/// where it leads.
class PveLine extends StatelessWidget {
  const PveLine({
    super.key,
    required this.title,
    this.detail,
    this.tone,
    this.state,
    this.icon,
    this.onTap,
    this.trailing,
    this.held = false,
    this.machine = false,
    this.underway = false,
  });

  final String title;
  final String? detail;

  /// The state's word and its colour. A word without a tone is a plain fact.
  final StatusTone? tone;
  final String? state;
  final IconData? icon;
  final VoidCallback? onTap;

  /// In place of the chevron.
  final Widget? trailing;

  /// Whether what it does is held back: dimmed, and a tap still says why.
  final bool held;

  /// Whether [detail] is something a machine wrote.
  final bool machine;
  final bool underway;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = CupolaThemeColors.of(context).dimText;
    final color = tone == null
        ? dim
        : statusToneColor(theme.colorScheme, tone!);
    final small = theme.textTheme.bodySmall!.copyWith(color: dim);
    final row = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.m,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: DesignTokens.sizeIcon,
              color: held ? dim : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.l),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyLarge!.copyWith(
                    color: held ? dim : null,
                  ),
                ),
                if (detail case final detail? when detail.isNotEmpty)
                  Text(
                    detail,
                    // Proxmox can answer with a whole command line: the row
                    // says enough of it, and its own page has the rest.
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: machine ? small.mono : small,
                  ),
              ],
            ),
          ),
          if (state case final state? when state.isNotEmpty) ...[
            const SizedBox(width: AppSpacing.m),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                state,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodySmall!
                    .weight(FontWeight.w600)
                    .copyWith(color: color),
              ),
            ),
          ],
          if (underway) ...[
            const SizedBox(width: AppSpacing.m),
            const SizedBox(
              width: DesignTokens.sizeIconXs,
              height: DesignTokens.sizeIconXs,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ] else if (trailing != null) ...[
            const SizedBox(width: AppSpacing.m),
            trailing!,
          ] else if (onTap != null) ...[
            const SizedBox(width: AppSpacing.s),
            Icon(
              Symbols.chevron_right_rounded,
              size: DesignTokens.sizeIcon,
              color: dim,
            ),
          ],
        ],
      ),
    );
    final sized = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: row,
    );
    return onTap == null
        ? MergeSemantics(child: sized)
        : MergeSemantics(
            child: Semantics(
              button: true,
              child: InkWell(onTap: underway ? null : onTap, child: sized),
            ),
          );
  }
}

/// A fact and its name. Past 130% text the two stack.
class PveFact extends StatelessWidget {
  const PveFact(this.label, this.value, {super.key, this.machine = false});

  final String label;

  /// `—` when Proxmox did not say.
  final String? value;
  final bool machine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final said = value == null || value!.isEmpty ? '—' : value!;
    final style = theme.textTheme.bodyMedium!.weight(FontWeight.w600);
    final name = Text(
      label,
      style: theme.textTheme.bodySmall!.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final figure = Text(said, style: machine ? style.mono : style);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.l,
        vertical: AppSpacing.s,
      ),
      child: MergeSemantics(
        child: pveLargeText(context)
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, figure],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: name),
                  const SizedBox(width: AppSpacing.l),
                  Expanded(flex: 3, child: figure),
                ],
              ),
      ),
    );
  }
}

/// Past this a row's value goes under its label.
bool pveLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;

/// Why something of Proxmox could not be read, with its way out.
class PveFailure extends StatelessWidget {
  const PveFailure({
    super.key,
    required this.error,
    required this.consequence,
    required this.onRetry,
  });

  final Object? error;

  /// `the users are not shown`.
  final String consequence;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    // Something that was never put on this server is not a failure, and asking
    // again would not bring it.
    if (pveAbsence(error) case final absence?) {
      return PveCard(children: [PveQuiet(absence)]);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.m),
      child: InlineErrorRetry(
        message: _message,
        error: error,
        service: ServiceKey.proxmox,
        onRetry: onRetry,
      ),
    );
  }

  /// When Proxmox gave a reason, the reason: no sentence of ours says more
  /// than `storage 'nfs' is not online`.
  String get _message {
    final said = switch (error) {
      PveRefused(status: 401) => null,
      PveRefused(:final failureDetail) => failureDetail,
      PveNodeUnanswered(:final failureDetail) => failureDetail,
      PveHeldBack(:final failureDetail) => failureDetail,
      _ => null,
    };
    if (said == null) {
      return sectionFailureMessage(
        ServiceKey.proxmox,
        error,
        consequence: consequence,
      );
    }
    final whole = RegExp(r'[.!?]$').hasMatch(said) ? said : '$said.';
    return '${pveCapital(whole)}\n${pveCapital(consequence)}.';
  }
}

/// A sentence where a list would be.
class PveQuiet extends StatelessWidget {
  const PveQuiet(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.l,
      vertical: AppSpacing.m,
    ),
    child: Text(
      words,
      style: Theme.of(context).textTheme.bodyMedium!.copyWith(
        color: CupolaThemeColors.of(context).dimText,
      ),
    ),
  );
}

/// What a machine wrote, whole, to be selected and copied.
class PveMachineText extends StatelessWidget {
  const PveMachineText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: SelectableText(
      text,
      style: Theme.of(context).textTheme.bodySmall!.mono,
    ),
  );
}
