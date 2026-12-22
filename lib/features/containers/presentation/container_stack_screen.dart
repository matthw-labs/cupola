import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_radius.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/containers/domain/container_words.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/container_actions.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/containers/presentation/widgets/container_glyphs.dart';
import 'package:cupola/features/containers/presentation/widgets/container_page_parts.dart';
import 'package:cupola/features/containers/presentation/widgets/container_tiles.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// One stack: how it stands, what the manager takes for it, its containers and
/// its Compose file.
class ContainerStackScreen extends StatelessWidget {
  const ContainerStackScreen({
    super.key,
    required this.service,
    required this.stackId,
  });

  final ServiceKey service;
  final String stackId;

  @override
  Widget build(BuildContext context) => ContainerRecordPage<ManagedStack>(
    service: service,
    kind: 'stack',
    find: (reading) => reading.snapshot.stack(stackId),
    nameOf: (stack) => stack.name,
    updateOf: (stack) => stack.updateAvailable,
    summaryOf: (reading, stack) => Consumer(
      builder: (context, ref, _) => ContainerStateLine(
        tone: stack.tone,
        words: stack.summary,
        underway: watchCommandUnderWay(
          ref,
          service,
          reading.host!.id,
          stack.id,
        ),
      ),
    ),
    sections: (reading, stack) => [
      _Commands(service: service, hostId: reading.host!.id, stack: stack),
      const SectionHeader.flush(title: 'Containers', showChevron: false),
      const SizedBox(height: AppSpacing.m),
      if (stack.containers.isEmpty)
        AppEmptyState.compact(
          icon: Symbols.deployed_code_rounded,
          title: 'No containers now',
          message: stack.offeredVerbs.contains(StackVerb.start)
              ? 'Start creates them from the compose file.'
              : null,
        )
      else
        for (final container in stack.containers) ...[
          ContainerTile(
            key: ValueKey(container.id),
            service: service,
            hostId: reading.host!.id,
            container: container,
            stackId: stack.id,
            inStacks: true,
          ),
          const SizedBox(height: AppSpacing.m),
        ],
      if (stack.managed) ...[
        const SizedBox(height: AppSpacing.m),
        _ComposeFile(
          file: (service: service, hostId: reading.host!.id, stackId: stack.id),
        ),
      ],
    ],
  );
}

/// What can be asked of the stack, or why nothing can.
class _Commands extends ConsumerWidget {
  const _Commands({
    required this.service,
    required this.hostId,
    required this.stack,
  });

  final ServiceKey service;
  final String hostId;
  final ManagedStack stack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offered = stack.offeredVerbs;
    if (offered.isEmpty) {
      // A stack being deployed takes nothing until it is done, and its state
      // already says so.
      if (stack.managed) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        child: Text(
          '${service.title} did not create this stack, so it takes no command '
          'for the whole of it. Its containers start and stop one by one.',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: ContainerCommandBar(
        waiting: watchCommandUnderWay(ref, service, hostId, stack.id) != null,
        commands: [
          for (final verb in offered)
            (
              label: verb.words.label,
              icon: stackVerbGlyph(verb),
              starts: verb == StackVerb.start,
              onPressed: () => runStackCommand(
                context,
                ref,
                service: service,
                hostId: hostId,
                stack: stack,
                verb: verb,
              ),
            ),
        ],
      ),
    );
  }
}

/// The Compose file, read only when somebody asks to see it: most visits are
/// for the containers above, and a file can hold a password.
class _ComposeFile extends ConsumerStatefulWidget {
  const _ComposeFile({required this.file});

  final ContainerStackKey file;

  @override
  ConsumerState<_ComposeFile> createState() => _ComposeFileState();
}

class _ComposeFileState extends ConsumerState<_ComposeFile> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader.flushAction(
        title: 'Compose file',
        trailing: TextButton(
          onPressed: () => setState(() => _shown = !_shown),
          child: Text(
            _shown ? 'Hide' : 'Show',
            semanticsLabel: _shown
                ? 'Hide the compose file'
                : 'Show the compose file',
          ),
        ),
      ),
      if (_shown) ...[const SizedBox(height: AppSpacing.m), _body(context)],
    ],
  );

  Widget _body(BuildContext context) {
    final service = widget.file.service;
    final provider = containerComposeProvider(widget.file);
    return ref
        .watch(provider)
        .when(
          skipLoadingOnRefresh: true,
          loading: () => const ShimmerPlaceholder(height: 160),
          error: (error, _) => InlineErrorRetry(
            message: sectionFailureMessage(
              service,
              error,
              consequence: 'the compose file is not shown',
            ),
            error: error,
            service: service,
            onRetry: () => ref.invalidate(provider),
          ),
          data: (file) => file == null
              ? Text(
                  '${service.title} keeps no compose file for this stack.',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              : _well(context, file),
        );
  }

  /// The plate Dockge's log sits in, dark in both themes. Long lines scroll
  /// sideways instead of wrapping: in YAML the indentation is the meaning.
  Widget _well(BuildContext context, String file) => DecoratedBox(
    decoration: ShapeDecoration(
      color: AppColors.plateWell,
      shape: RoundedSuperellipseBorder(
        borderRadius: AppRadius.borderRadiusControl,
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(AppSpacing.l),
      child: SelectableText(
        file.trimRight(),
        style: Theme.of(
          context,
        ).textTheme.bodySmall!.mono.copyWith(color: AppColors.plateInk),
      ),
    ),
  );
}
