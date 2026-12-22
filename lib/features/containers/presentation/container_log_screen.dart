import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/utils/log_line.dart';
import 'package:cupola/core/widgets/log_row_view.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The newest lines of a container's log, opened on the last one.
///
/// Read once, and again from the button in the bar. It does not follow: the
/// four managers stream a log in four ways, over sockets and events, and the
/// question a phone is taken out for is why something stopped, which is in the
/// lines already written.
class ContainerLogScreen extends ConsumerWidget {
  const ContainerLogScreen({
    super.key,
    required this.service,
    required this.containerName,
    this.now,
  });

  final ServiceKey service;
  final String containerName;

  /// The day the page takes as today, for the day headings: the phone's clock,
  /// unless a test pins it.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(service),
      ),
    );
    if (!configured) {
      return _page(child: NotConfiguredPlaceholder.forService(service));
    }

    // The host and the name come from the read the rows draw: Komodo asks for
    // a container by name. Selected, so a poll that finds the same container
    // does not read its log again.
    final (hostId, container) = ref.watch(
      containerReadingProvider(service).select((reading) {
        final read = reading.value;
        final found = read?.snapshot.container(containerName);
        return (read?.host?.id, found?.ref);
      }),
    );
    final reading = ref.watch(
      containerReadingProvider(
        service,
      ).select((reading) => (reading.isLoading, reading.error)),
    );

    if (hostId == null || container == null) {
      final (loading, error) = reading;
      return _page(
        child: error != null
            ? AppErrorState(
                error: error,
                service: service,
                onRetry: () {
                  ref.invalidate(containerHostsProvider(service));
                  ref.invalidate(containerReadingProvider(service));
                },
              )
            : loading
            ? const Center(child: CircularProgressIndicator())
            : _gone,
      );
    }

    final provider = containerLogProvider((
      service: service,
      hostId: hostId,
      container: container,
    ));
    final log = ref.watch(provider);
    final lines = log.value;
    return _page(
      name: container.name,
      count: lines?.length,
      actions: [
        IconButton(
          tooltip: 'Read the log again',
          icon: const Icon(Symbols.refresh_rounded),
          onPressed: log.isLoading ? null : () => ref.invalidate(provider),
        ),
      ],
      child: log.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => AppErrorState(
          error: error,
          service: service,
          onRetry: () => ref.invalidate(provider),
        ),
        data: (lines) => lines == null
            ? _gone
            : lines.isEmpty
            ? const AppEmptyState(
                icon: Symbols.article_rounded,
                title: 'No lines yet',
                message: 'This container has written nothing to its log.',
              )
            : _Lines(rows: logRows(lines, now: now ?? DateTime.now())),
      ),
    );
  }

  static const Widget _gone = AppEmptyState(
    icon: Symbols.article_rounded,
    title: 'No log here',
    message: 'This container is not on the host any more.',
  );

  Widget _page({
    required Widget child,
    String? name,
    int? count,
    List<Widget>? actions,
  }) => AmbientScaffold(
    accent: service.accent,
    appBar: GlassAppBar.inPage(pageTitle: 'Log', actions: actions),
    body: SafeArea(
      bottom: false,
      child: TitledBody(
        title: 'Log',
        summary: name == null
            ? null
            : Text(
                [
                  name,
                  if (count != null && count >= kContainerLogLines)
                    'the newest $count lines'
                  else if (count != null)
                    count == 1 ? '1 line' : '$count lines',
                ].join(', '),
              ),
        child: child,
      ),
    ),
  );
}

/// The rows, laid out from the end: the newest line is on screen from the first
/// frame, and a short log still starts at the top of the page.
class _Lines extends StatelessWidget {
  const _Lines({required this.rows});

  final List<LogRow> rows;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ListView.builder(
      reverse: true,
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        FloatingNavBarMetrics.getScrollViewBottomPadding(context),
      ),
      itemCount: rows.length,
      itemBuilder: (context, index) =>
          LogRowView(rows[rows.length - 1 - index]),
    ),
  );
}
