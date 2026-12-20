import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/widgets/page_tabs.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/stream/domain/stream_view.dart';

/// The views bar a media server tab root draws above its page: every server's
/// Libraries tab has Libraries | Playlists, shaped as TrueNAS's Storage bar and
/// drawn with the same [PageTabs].
///
/// A tab with a single view draws nothing: a bar whose only segment is already
/// selected is a control that cannot do anything.
///
/// It carries the page's own horizontal inset ([AppSpacing.gutter]) so it lines up
/// with the rows beneath it; the reading well is the caller's, because a page
/// slot that already applies it would otherwise count it twice.
class StreamTabViews extends StatelessWidget {
  const StreamTabViews({
    super.key,
    required this.service,
    required this.tab,
    required this.view,
    this.instanceId,
  });

  final ServiceKey service;
  final ServiceTab tab;

  /// The view in view.
  final StreamView view;

  /// The connection the page reads (`?i=`), carried onto the view the person
  /// picks so the tab does not fall back to the lens on a switch.
  final String? instanceId;

  @override
  Widget build(BuildContext context) {
    final views = StreamView.of(tab, service);
    if (views.length < 2) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: PageTabs<StreamView>(
        values: views,
        selected: view,
        labelBuilder: (value) => value.label,
        semanticLabel: '${tab.label} views',
        onSelected: (value) =>
            context.go(value.location(service, instanceId: instanceId)),
      ),
    );
  }
}
