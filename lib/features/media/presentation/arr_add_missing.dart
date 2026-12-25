import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/theme.dart';
import 'package:cupola/core/utils/snack_bar_helper.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/media/presentation/shelf_page.dart';
import 'package:cupola/features/services/presentation/open_service_page.dart';

/// An \*arr with nothing to file under, or no profile to give, in the sheet
/// that would add a title to it: what is true, and the way out, which is the
/// \*arr's own settings. One for the four of them, so a first film and a first
/// artist meet the same words.
///
/// Coming back to the app asks the \*arr again ([onReturn]): the folder is
/// usually there by then, and the sheet that sent the person away picks it up
/// without being closed and opened again.
class ArrAddMissing extends StatefulWidget {
  const ArrAddMissing({
    super.key,
    required this.missing,
    required this.name,
    required this.connectionId,
    required this.onReturn,
  });

  /// `root folder`, or the profile that is not there.
  final String missing;

  /// The connection's name, as the sheet says it.
  final String name;
  final String connectionId;

  /// The app is in front again.
  final VoidCallback onReturn;

  @override
  State<ArrAddMissing> createState() => _ArrAddMissingState();
}

class _ArrAddMissingState extends State<ArrAddMissing> {
  late final _listener = AppLifecycleListener(
    onResume: () => widget.onReturn(),
  );

  @override
  void initState() {
    super.initState();
    _listener;
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final opened = await openServicePage(
      context,
      instanceId: widget.connectionId,
      path: widget.missing == 'root folder'
          ? '/settings/mediamanagement'
          : '/settings/profiles',
    );
    if (!opened && mounted) {
      SnackBarHelper.error(context, 'Could not open ${widget.name}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final room = CupolaRoom.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${widget.name} has no ${widget.missing} yet.',
          style: AppType.row.copyWith(
            color: statusToneColor(
              Theme.of(context).colorScheme,
              StatusTone.warning,
              surface: room.raised,
            ),
          ),
        ),
        Text(
          'Add one in ${widget.name}, then come back.',
          style: AppType.meta
              .weight(FontWeight.w400)
              .copyWith(color: room.inkSecondary),
        ),
        const SizedBox(height: AppSpacing.m),
        ShelfOpenIn(name: widget.name, onTap: _open),
      ],
    );
  }
}
