import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/features/proxmox/data/console/pve_console_session.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// The name of a console and whose it is, in its bar: the page has no room for
/// a heading.
class ConsoleTitle extends StatelessWidget {
  const ConsoleTitle({super.key, required this.title, required this.subject});

  final String title;
  final String subject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(subject, maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(
          title,
          style: theme.textTheme.bodySmall!.copyWith(
            color: CupolaThemeColors.of(context).dimText,
          ),
        ),
      ],
    );
  }
}

/// What a console says over its screen while it is not open: that it is on its
/// way, or that it ended and why.
class ConsoleStateBand extends StatelessWidget {
  const ConsoleStateBand({
    super.key,
    required this.session,
    required this.onAgain,
  });

  final PveConsoleSession session;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) => switch (session.state) {
    PveConsoleState.open => const SizedBox.shrink(),
    PveConsoleState.opening => const Padding(
      padding: EdgeInsets.all(AppSpacing.l),
      child: Row(
        children: [
          SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: AppSpacing.l),
          Expanded(child: Text('Opening the console')),
        ],
      ),
    ),
    PveConsoleState.closed when session.failure != null => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: PveFailure(
        error: session.failure,
        consequence: 'the console is closed',
        onRetry: onAgain,
      ),
    ),
    PveConsoleState.closed => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.m,
      ),
      child: Row(
        children: [
          const Expanded(child: Text('The console was closed.')),
          OutlinedButton(onPressed: onAgain, child: const Text('Open again')),
        ],
      ),
    ),
  };
}
