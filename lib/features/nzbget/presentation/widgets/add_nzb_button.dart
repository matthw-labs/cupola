import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_actions.dart';
import 'package:cupola/features/nzbget/presentation/nzbget_provider.dart';
import 'package:cupola/features/services/presentation/service_band_ink.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_key.dart';

/// NZBGet's Add, as the service band carries it on every tab.
///
/// It lived in the Queue section header, which meant an NZB could be added only
/// from that one tab. qBittorrent's Add has always been a band action, and the
/// two clients now put the same instrument in the same place.
class NzbgetAddButton extends ConsumerWidget {
  const NzbgetAddButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The band outlives the page gate: it is drawn above every tab, including
    // an install that was never set up, where the add would have no client to
    // speak to. Checked before anything is watched, as Dockge's lens does.
    final configured = ref.watch(
      currentSettingsProvider.select(
        (settings) => settings.isServiceConfigured(ServiceKey.nzbget),
      ),
    );
    if (!configured) return const SizedBox.shrink();
    return IconButton(
      icon: Icon(
        Symbols.add_rounded,
        color: serviceBandInk(context, ServiceKey.nzbget),
      ),
      onPressed: () => showAddNzbSheet(context, ref),
      tooltip: 'Add NZB',
    );
  }
}

/// Opens the add form, on the page that asked for it. [opened] fills it in,
/// for an .nzb the system opened Cupola with.
Future<void> showAddNzbSheet(
  BuildContext context,
  WidgetRef ref, {
  PickedNzbFile? opened,
}) async {
  final result = await AppBottomSheet.show<AddNzbFormResult>(
    context: context,
    title: 'Add NZB',
    icon: Symbols.add_link_rounded,
    accent: ServiceKey.nzbget.accent,
    builder: (_) => AddNzbForm(
      categoriesProvider: _nzbgetCategoryNamesProvider,
      pickerProvider: pickNzbFileProvider,
      file: opened,
    ),
  );
  if (result == null || !context.mounted) return;

  // An NZB picked from disk travels as its own content, in base64: NZBGet
  // decodes whatever is not a URL, so the XML as it is arrived as noise.
  final file = result.file;
  final String name;
  final String content;
  if (file != null) {
    name = file.name;
    content = base64Encode(file.bytes);
  } else {
    final url = result.url ?? '';
    // NZBGet fetches the URL server-side and queues only a file that ends in
    // .nzb. An indexer's API link (`…/api?t=get&id=…`) names none: left empty,
    // NZBGet takes the name the indexer answers with.
    final segment = url.split('/').last.split('?').first;
    name = segment.toLowerCase().endsWith('.nzb') ? segment : '';
    content = url;
  }
  await runNzbgetAction(
    context,
    ref,
    action: (c) => c.append(name, content, category: result.category ?? ''),
    successMessage: 'NZB added',
    failureMessage: 'Could not add the NZB',
    invalidate: [
      nzbgetStatusProvider,
      nzbgetQueueProvider,
      nzbgetHistoryProvider,
    ],
  );
}

/// NZBGet's categories as the plain names the shared form's dropdown takes.
final _nzbgetCategoryNamesProvider = FutureProvider<List<String>>((ref) async {
  final categories = await ref.watch(nzbgetCategoriesProvider.future);
  return [for (final category in categories) category.name];
}, retry: noProviderRetry);

/// The picker the add form reads a local .nzb with.
///
/// A provider rather than a direct [FilePicker] call so the file path can be
/// driven in a test: `PlatformFile` is a sealed class of the picker's own
/// library, so a test cannot hand the form one of its own.
final pickNzbFileProvider = Provider<PickNzbFile>((ref) => _pickNzbFile);

/// Opens the platform picker and reads what it returns as bytes. Null when
/// the pick was cancelled, unreadable or empty as text, since an NZB is XML.
Future<PickedNzbFile?> _pickNzbFile() async {
  final picked = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['nzb'],
  );
  if (picked.isEmpty) return null;
  final file = picked.first;
  try {
    final bytes = await file.readAsBytes();
    if (utf8.decode(bytes, allowMalformed: true).trim().isEmpty) return null;
    return PickedNzbFile(name: file.name, bytes: bytes);
  } on Exception {
    return null;
  }
}
