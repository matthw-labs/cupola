import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/utils/string_utils.dart';
import 'package:cupola/core/widgets/app_dialog.dart';
import 'package:cupola/core/widgets/list_rows_shimmer.dart';
import 'package:cupola/core/widgets/notice_line.dart';
import 'package:cupola/core/widgets/status_badge.dart';
import 'package:cupola/features/proxmox/domain/pve_access.dart';
import 'package:cupola/features/proxmox/domain/pve_token_setup.dart';
import 'package:cupola/features/proxmox/presentation/pve_gate.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// What Cupola may do on this Proxmox: its own limit, which is chosen here, and
/// what the token carries, which is chosen in Proxmox.
class PveAllowancePage extends ConsumerWidget {
  const PveAllowancePage({super.key, this.missing});

  /// The privilege that brought somebody here, named first.
  final PveNeed? missing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(pveConnectionIdProvider);
    final control = ref.watch(pveControlProvider(id));
    final permissions = ref.watch(pvePermissionsProvider(id));
    final tokenId = ref.watch(pveTokenIdProvider);
    void readAgain() => ref.invalidate(pvePermissionsProvider(id));

    return PvePushedPage(
      title: 'What Cupola may do',
      summary: Text(tokenId),
      onRefresh: () async => readAgain(),
      children: (context) => [
        const PveHeading(
          'How far Cupola goes',
          note:
              'Cupola holds itself to this on this device, whatever the '
              'token could do.',
        ),
        PveCard(
          children: [
            for (final level in PveControl.values)
              _LevelRow(
                level: level,
                chosen: level == control,
                onTap: () => _choose(context, ref, id, control, level),
              ),
          ],
        ),
        PveHeading(
          'What the token holds',
          note: 'Proxmox decides this one, and it always has the last word.',
        ),
        permissions.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const ListRowsShimmer(count: 2),
          error: (error, _) => PveFailure(
            error: error,
            consequence: 'what the token holds is not known',
            onRetry: readAgain,
          ),
          data: (held) => _TokenCard(
            held: held,
            tokenId: tokenId,
            control: control,
            missing: missing,
          ),
        ),
        PveHeading(
          'A token of its own',
          note:
              'Run these in a node\'s shell, as root. They make a user with '
              'no password and a token that can do this and no more. Then '
              'put the token in the settings of this connection.',
        ),
        for (final level in PveControl.values) ...[
          _Commands(level: level, commands: pveTokenCommands(level)),
          const SizedBox(height: AppSpacing.m),
        ],
      ],
    );
  }

  Future<void> _choose(
    BuildContext context,
    WidgetRef ref,
    String id,
    PveControl now,
    PveControl level,
  ) async {
    if (level == now) return;
    if (level.index > now.index) {
      final answer = await showAppConfirmDialog(
        context: context,
        title: level == PveControl.full
            ? 'Let Cupola do everything its token can?'
            : 'Let Cupola run everyday commands?',
        message: level == PveControl.full
            ? 'It can then create, edit and delete guests, open their '
                  'consoles and change the nodes and the datacenter. Whoever '
                  'holds this phone unlocked can too. It still asks before '
                  'anything that cannot be taken back.'
            : 'It can then start and stop guests, take snapshots and run '
                  'backups. It still asks before it stops anything.',
        confirmLabel: 'Allow ${pveControlTitle(level).toLowerCase()}',
      );
      if (!answer.confirmed || !context.mounted) return;
    }
    await ref.read(pveControlProvider(id).notifier).allow(level);
    if (!context.mounted) return;
    SnackBarHelper.success(context, switch (level) {
      PveControl.look => 'Cupola only looks at this Proxmox now',
      PveControl.operate => 'Cupola can run everyday commands now',
      PveControl.full => 'Cupola can do what its token allows now',
    });
  }
}

class _LevelRow extends StatelessWidget {
  const _LevelRow({
    required this.level,
    required this.chosen,
    required this.onTap,
  });

  final PveControl level;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    inMutuallyExclusiveGroup: true,
    selected: chosen,
    child: PveLine(
      icon: switch (level) {
        PveControl.look => Symbols.visibility_rounded,
        PveControl.operate => Symbols.play_arrow_rounded,
        PveControl.full => Symbols.tune_rounded,
      },
      title: pveControlTitle(level),
      detail: switch (level) {
        PveControl.look => 'Reads and changes nothing.',
        PveControl.operate =>
          'Starts and stops guests, takes snapshots, runs backups and stops '
              'tasks.',
        PveControl.full =>
          'Also creates, edits and deletes, opens consoles, and changes the '
              'nodes and the datacenter.',
      },
      onTap: onTap,
      trailing: Icon(
        chosen
            ? Symbols.radio_button_checked_rounded
            : Symbols.radio_button_unchecked_rounded,
        size: DesignTokens.sizeIcon,
        color: chosen
            ? Theme.of(context).colorScheme.onSurface
            : CupolaThemeColors.of(context).dimText,
      ),
    ),
  );
}

class _TokenCard extends StatelessWidget {
  const _TokenCard({
    required this.held,
    required this.tokenId,
    required this.control,
    required this.missing,
  });

  final PvePermissions held;
  final String tokenId;
  final PveControl control;
  final PveNeed? missing;

  @override
  Widget build(BuildContext context) {
    final privileges = held.privileges;
    final isRoot = tokenId.startsWith('root@pam!');
    final lacks = missing != null && !held.meets(missing!);
    // More than the level uses is a risk without a use: whoever finds the
    // token is not held to what Cupola holds itself to.
    final tooMuch = control != PveControl.full && held.canChangeSomething;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lacks) ...[
          NoticeLine(
            title: 'It does not hold ${missing!.words}',
            sentence: 'This gives it that, and nothing else.',
            tone: StatusTone.warning,
          ),
          const SizedBox(height: AppSpacing.m),
          _Commands(commands: [pveGrantCommand(tokenId, missing!)]),
          const SizedBox(height: AppSpacing.l),
        ],
        if (held.isEmpty)
          const NoticeLine(
            title: 'Nothing',
            sentence:
                'A token with privilege separation starts with no permission '
                'of its own. Give it one in Proxmox, or make it again without '
                'the separation.',
            tone: StatusTone.warning,
          )
        else if (isRoot || held.canGrantItself)
          NoticeLine(
            title: isRoot
                ? 'It is a token of root'
                : 'It can hand out permissions',
            sentence: isRoot
                ? 'Whoever gets it has the whole server. One of its own is '
                      'safer.'
                : 'So it can give itself any other. Keep it only if you '
                      'manage users from here.',
            tone: StatusTone.warning,
          )
        else if (tooMuch)
          const NoticeLine(
            title: 'It can do more than Cupola uses',
            sentence:
                'A smaller token is safer if this phone, or a backup of it, '
                'is ever lost.',
            tone: StatusTone.info,
          ),
        if (!held.isEmpty) ...[
          const SizedBox(height: AppSpacing.m),
          PveCard(
            children: [
              Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  title: Text(countLabel(privileges.length, 'privilege')),
                  subtitle: Text(
                    held.canChangeSomething
                        ? 'It can change things'
                        : 'It can only read',
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(
                    AppSpacing.l,
                    0,
                    AppSpacing.l,
                    AppSpacing.l,
                  ),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      privileges.join('\n'),
                      style: Theme.of(context).textTheme.bodySmall!.mono,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Commands for a node's shell, with their copy.
class _Commands extends StatelessWidget {
  const _Commands({required this.commands, this.level});

  final PveControl? level;
  final List<String> commands;

  @override
  Widget build(BuildContext context) => PveCommandCard(
    title: level == null ? null : pveControlTitle(level!),
    commands: commands,
  );
}

/// Commands to paste in a shell, whole, with one button that copies them.
class PveCommandCard extends StatelessWidget {
  const PveCommandCard({
    super.key,
    required this.commands,
    this.title,
    this.detail,
    this.value,
  });

  final String? title;
  final String? detail;

  /// What the setting the command is about holds now.
  final String? value;
  final List<String> commands;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.textTheme.bodySmall!.copyWith(
      color: CupolaThemeColors.of(context).dimText,
    );
    return PveCard(
      padded: true,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (title case final title?)
                    Text(title, style: theme.textTheme.titleSmall),
                  if (detail case final detail?) Text(detail, style: dim),
                  if (value case final value?) Text('Now: $value', style: dim),
                ],
              ),
            ),
            IconButton(
              tooltip: title == null ? 'Copy command' : 'Copy: $title',
              visualDensity: VisualDensity.standard,
              icon: const Icon(Symbols.content_copy_rounded),
              onPressed: () => copyForPve(
                context,
                commands.join('\n'),
                said: commands.length == 1
                    ? 'Command copied'
                    : 'Commands copied',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s),
        for (final command in commands)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: SelectableText(
              command,
              style: theme.textTheme.bodySmall!.mono,
            ),
          ),
      ],
    );
  }
}
