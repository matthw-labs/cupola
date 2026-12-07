import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/app_identity.dart';
import 'package:cupola/features/settings/domain/whats_new.dart';

/// The bundle the notes are read from. Tests override it with a fake.
final whatsNewBundleProvider = Provider<AssetBundle>((ref) => rootBundle);

/// The store's changelog folder, bundled as an asset in `pubspec.yaml`.
const String _changelogFolder = 'fastlane/metadata/android/en-US/changelogs';

/// The notes for this build, one line each. Empty when the build has no notes
/// file, which is "nothing to show", not an error.
final whatsNewNotesProvider = FutureProvider<List<String>>((ref) async {
  final bundle = ref.watch(whatsNewBundleProvider);
  try {
    final text = await bundle.loadString('$_changelogFolder/$kAppBuild.txt');
    return whatsNewLines(text);
  } catch (_) {
    // A missing asset throws; so does a bundle that cannot read it. Either
    // way there are no notes to offer.
    return const <String>[];
  }
});

/// Whether this build has notes, for a row that exists only then. False while
/// the notes are still loading, so the row appears once they are known.
final whatsNewAvailableProvider = Provider<bool>((ref) {
  final notes = ref.watch(whatsNewNotesProvider).value;
  return notes != null && notes.isNotEmpty;
});
