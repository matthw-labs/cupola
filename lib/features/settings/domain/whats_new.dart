/// What's new: a release's notes as lines, and the one decision of whether the
/// Home shows them.
///
/// The notes are the store's own changelog files (`fastlane/metadata/...`), so
/// F-Droid, IzzyOnDroid and the app say the same thing about a release. This
/// file holds the pure part; the asset and the preference live in
/// `whats_new_provider.dart`.
library;

/// The preference that holds the build whose notes were last offered (or
/// silently recorded on a first run). Absent on a fresh install.
const String kWhatsNewSeenBuildKey = 'whats_new_seen_build';

/// The lines of a changelog text: each trimmed, a leading `- ` or `* `
/// dropped, empty lines gone.
List<String> whatsNewLines(String text) {
  final lines = <String>[];
  for (final raw in text.split('\n')) {
    var line = raw.trim();
    if (line.startsWith('- ') || line.startsWith('* ')) {
      line = line.substring(2).trim();
    }
    if (line.isEmpty) continue;
    lines.add(line);
  }
  return lines;
}

/// What the Home does on a launch, given what the preference holds.
enum WhatsNewStep {
  /// Nothing to offer, and the build is already recorded.
  nothing,

  /// Record the build without showing anything: a fresh install, or a new
  /// build with no notes.
  storeOnly,

  /// Record the build, then show the sheet once.
  show,
}

/// The step for a Home launch.
///
/// [seenBuild] is the stored build, null when none is stored. [onboardedAtStartup]
/// is whether onboarding was complete when the app was drawn, not whether it is
/// now: a person who finishes onboarding in this run is still a fresh install.
///
/// With no stored build, an install that was already onboarded at startup is an
/// upgrade from a release that predates this feature, so its notes are shown
/// once. Otherwise it is a fresh install, which records the build silently. A
/// stored build at or above [build] (the same launch, or a downgrade) is left
/// alone.
WhatsNewStep whatsNewOnHome({
  required int? seenBuild,
  required int build,
  required bool hasNotes,
  required bool onboardedAtStartup,
}) {
  if (seenBuild == null) {
    if (!onboardedAtStartup) return WhatsNewStep.storeOnly;
    return hasNotes ? WhatsNewStep.show : WhatsNewStep.storeOnly;
  }
  if (seenBuild >= build) return WhatsNewStep.nothing;
  return hasNotes ? WhatsNewStep.show : WhatsNewStep.storeOnly;
}
