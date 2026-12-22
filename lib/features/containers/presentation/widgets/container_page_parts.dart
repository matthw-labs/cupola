import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/lifecycle/page_activity.dart';
import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/containers/data/container_manager_client.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// The page of one thing a manager lists: a stack or a container.
///
/// It finds [T] in the read the tabs draw, so a deep link shows what a tap on
/// the row shows, and it stays current while it is open. What the two pages
/// share is here: the bar, the pull, the failure above the content, and what is
/// said when the thing is not on the host.
///
/// Its commands reach a machine, so it stays on the one it opened on. When the
/// room comes to show another host, or another connection, whatever has the
/// same name there is not this thing, and the page says where it was.
class ContainerRecordPage<T extends Object> extends ConsumerStatefulWidget {
  const ContainerRecordPage({
    super.key,
    required this.service,
    required this.kind,
    required this.find,
    required this.nameOf,
    required this.updateOf,
    required this.summaryOf,
    required this.sections,
  });

  final ServiceKey service;

  /// `stack` or `container`: what the page calls the thing before it knows its
  /// name, and in the sentences about not finding it.
  final String kind;

  final T? Function(ContainerReading reading) find;
  final String Function(T record) nameOf;
  final bool Function(T record) updateOf;
  final Widget Function(ContainerReading reading, T record) summaryOf;
  final List<Widget> Function(ContainerReading reading, T record) sections;

  @override
  ConsumerState<ContainerRecordPage<T>> createState() =>
      _ContainerRecordPageState<T>();
}

class _ContainerRecordPageState<T extends Object>
    extends ConsumerState<ContainerRecordPage<T>> {
  /// Where the thing was first found: its connection, and its host there.
  ({String? connection, String host, String name})? _home;

  ServiceKey get service => widget.service;
  String get kind => widget.kind;

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(service),
      ),
    );
    final placeholder = '${kind[0].toUpperCase()}${kind.substring(1)}';
    if (!configured) {
      return AmbientScaffold(
        accent: service.accent,
        appBar: GlassAppBar.inPage(pageTitle: placeholder),
        body: SafeArea(
          bottom: false,
          child: NotConfiguredPlaceholder.forService(service),
        ),
      );
    }

    ref.watchWhileLive(context, containerPollingProvider(service));
    final reading = ref.watch(containerReadingProvider(service));
    final read = reading.value;
    final connection = ref.watch(
      activeInstanceProvider(service).select((instance) => instance?.id),
    );
    final host = read?.host;
    final home = _home;
    final elsewhere =
        home != null &&
        host != null &&
        (home.connection != connection || home.host != host.id);
    final record = read == null || elsewhere ? null : widget.find(read);
    if (home == null && record != null && host != null) {
      _home = (connection: connection, host: host.id, name: host.name);
    }
    final title = record == null ? placeholder : widget.nameOf(record);
    void readAgain() {
      ref.invalidate(containerHostsProvider(service));
      ref.invalidate(containerReadingProvider(service));
    }

    return AmbientScaffold(
      accent: service.accent,
      appBar: GlassAppBar.inPage(
        pageTitle: title,
        actions: [
          if (record != null && widget.updateOf(record))
            const Padding(
              padding: EdgeInsets.only(right: AppSpacing.gutter),
              child: UpdateBadge(),
            ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            readAgain();
            await Future<void>.delayed(AppAnimation.durationMd);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              AppSpacing.gutter,
              FloatingNavBarMetrics.getScrollViewBottomPadding(context),
            ),
            children: [
              PageTitle.flush(
                title,
                summary: record == null
                    ? null
                    : widget.summaryOf(read!, record),
              ),
              if (reading.hasError)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.l),
                  child: InlineErrorRetry(
                    message: _failureSentence(
                      service,
                      reading.error,
                      consequence: record == null
                          ? 'the $kind is not shown'
                          : 'what is below is from the last read',
                    ),
                    error: reading.error,
                    service: service,
                    onRetry: readAgain,
                  ),
                ),
              if (record != null)
                ...widget.sections(read!, record)
              else if (reading.isLoading)
                const ListRowsShimmer(count: 3)
              else if (!reading.hasError)
                Text(
                  elsewhere
                      ? 'This $kind is on ${home.name}, and ${service.title} '
                            'shows ${host.name} now. Go back and choose '
                            '${home.name} to see it.'
                      // An update gives a container a new id, so its old page
                      // is where somebody can be left standing.
                      : 'This $kind is not on '
                            '${host?.name ?? 'the host'} any more. An update '
                            'may have made it again: open it from the list.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Why the read failed. A host that its manager cannot reach is named: the
/// manager answered, and the general sentence would blame it.
String _failureSentence(
  ServiceKey service,
  Object? error, {
  required String consequence,
}) {
  final failure = error == null ? null : unwrapFailure(error);
  if (failure is! ContainerHostUnanswered) {
    return sectionFailureMessage(service, error, consequence: consequence);
  }
  final said = failure.failureDetail;
  return '${said.substring(0, said.length - 1)}, so $consequence.';
}

/// How the thing stands, under its name: a dot and the words, both in the tone.
/// The command under way takes their place.
class ContainerStateLine extends StatelessWidget {
  const ContainerStateLine({
    super.key,
    required this.tone,
    required this.words,
    this.underway,
  });

  final StatusTone tone;
  final String words;
  final String? underway;

  @override
  Widget build(BuildContext context) {
    final color = statusToneColor(
      Theme.of(context).colorScheme,
      underway == null ? tone : StatusTone.info,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 7,
          height: 7,
          margin: const EdgeInsets.only(top: DesignTokens.sizeDotInset),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Text(
            _sentence(underway ?? words),
            style: AppType.meta.weight(FontWeight.w600).copyWith(color: color),
          ),
        ),
      ],
    );
  }

  static String _sentence(String words) =>
      words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}

/// One command of a page's bar.
typedef ContainerPageCommand = ({
  String label,
  IconData icon,
  bool starts,
  VoidCallback onPressed,
});

/// The commands a page offers, side by side and wrapping. They wait while one
/// is under way.
class ContainerCommandBar extends StatelessWidget {
  const ContainerCommandBar({
    super.key,
    required this.commands,
    required this.waiting,
  });

  final List<ContainerPageCommand> commands;
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: AppSpacing.m,
      runSpacing: AppSpacing.m,
      children: [
        for (final command in commands)
          OutlinedButton.icon(
            onPressed: waiting ? null : command.onPressed,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(44, 44),
              visualDensity: VisualDensity.standard,
            ),
            icon: Icon(
              command.icon,
              size: DesignTokens.sizeIcon,
              color: command.starts && !waiting
                  ? statusToneColor(colorScheme, StatusTone.success)
                  : null,
            ),
            label: Text(command.label),
          ),
      ],
    );
  }
}

/// A label and its value, the shape of Unraid's and TrueNAS's pushed pages.
class ContainerInfoRow extends StatelessWidget {
  const ContainerInfoRow({
    super.key,
    required this.label,
    required this.value,
    this.machine = false,
  });

  final String label;

  /// `—` when the manager did not send it.
  final String? value;

  /// A string a machine wrote (an image's name), in the mono face.
  final bool machine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = this.value;
    final style = theme.textTheme.bodyMedium!.weight(FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: theme.textTheme.bodySmall!.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.l),
          Expanded(
            child: Text(
              value == null || value.isEmpty ? '—' : value,
              style: machine ? style.mono : style,
            ),
          ),
        ],
      ),
    );
  }
}
