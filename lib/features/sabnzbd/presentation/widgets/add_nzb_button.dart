import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_actions.dart';
import 'package:cupola/features/sabnzbd/presentation/sabnzbd_provider.dart';
import 'package:cupola/features/services/presentation/service_band_ink.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// SABnzbd's Add, as the service band carries it on every tab.
///
/// It lived in the Queue section header, which meant an NZB could be added only
/// from that one tab. qBittorrent's Add has always been a band action, and the
/// two clients now put the same instrument in the same place.
class SabnzbdAddButton extends ConsumerWidget {
  const SabnzbdAddButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The band outlives the page gate: it is drawn above every tab, including
    // an install that was never set up, where the add would have no client to
    // speak to. Checked before anything is watched, as Dockge's lens does.
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.sabnzbd),
      ),
    );
    if (!configured) return const SizedBox.shrink();
    return IconButton(
      icon: Icon(
        Symbols.add_rounded,
        color: serviceBandInk(context, ServiceKey.sabnzbd),
      ),
      onPressed: () => showAddNzbSheet(context, ref),
      tooltip: 'Add NZB',
    );
  }
}

/// Opens the add form, on the page that asked for it.
///
/// Told on the page rather than inside the form: the sheet is gone by the time
/// the toast is due. [opened] fills the form in, for an .nzb the system opened
/// Cupola with.
Future<void> showAddNzbSheet(
  BuildContext context,
  WidgetRef ref, {
  PickedNzbFile? opened,
}) async {
  final result = await AppBottomSheet.show<AddNzbFormResult>(
    context: context,
    title: 'Add NZB',
    icon: Symbols.add_link_rounded,
    accent: ServiceKey.sabnzbd.accent,
    builder: (_) => SabnzbdAddNzbForm(file: opened),
  );
  if (result == null || !context.mounted) return;

  // A picked file travels as the file itself (`addfile` multipart), where a
  // URL is fetched by SABnzbd server-side, exactly as NZBGet's two shapes.
  final file = result.file;
  await runSabnzbdAction(
    context,
    ref,
    action: (c) => file == null
        ? c.addUrl(result.url ?? '', category: result.category)
        : c.addFile(file.name, file.bytes, category: result.category),
    successMessage: 'NZB added',
    failureMessage: 'Could not add the NZB',
    invalidate: [sabnzbdQueueProvider, sabnzbdHistoryProvider],
  );
}

/// A picked .nzb, or null when nothing usable was picked.
typedef PickSabnzbdNzbFile = PickNzbFile;

/// The picker the add form reads a local .nzb with.
///
/// A provider rather than a direct [FilePicker] call so the file path can be
/// driven in a test, as NZBGet's `pickNzbFileProvider` does: `PlatformFile`
/// is a sealed class of the picker's own library, so a test cannot hand the
/// form one of its own.
final pickSabnzbdNzbFileProvider = Provider<PickSabnzbdNzbFile>(
  (ref) => _pickNzbFile,
);

/// Opens the platform picker and reads what it returns as bytes. Null when
/// the pick was cancelled, unreadable or empty.
Future<PickedNzbFile?> _pickNzbFile() async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['nzb'],
  );
  if (picked.isEmpty) return null;
  final file = picked.first;
  try {
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return PickedNzbFile(name: file.name, bytes: bytes);
  } on Exception {
    return null;
  }
}

/// The add-NZB form: a URL or a file from disk, and a category. The form
/// itself is the shared [AddNzbForm]; what is SABnzbd's own is which
/// categories it watches and which picker it reads a file with.
class SabnzbdAddNzbForm extends StatelessWidget {
  const SabnzbdAddNzbForm({super.key, this.file});

  /// The .nzb the form opens with; null when the user picks one.
  final PickedNzbFile? file;

  @override
  Widget build(BuildContext context) {
    return AddNzbForm(
      categoriesProvider: sabnzbdCategoriesProvider,
      pickerProvider: pickSabnzbdNzbFileProvider,
      file: file,
    );
  }
}
