/// Calibrated bundle spans, in milliseconds, for ordering run targets.
///
/// `test_bundles.dart` hands `flutter test` its targets in this order,
/// longest first, so the bundles that finish last start first instead of in
/// the last waves of slots. The values order one run; they never decide
/// which files run or which shard a bundle lands in (that stays source
/// length, so CI shards agree on every machine). A stale value costs time,
/// never coverage.
///
/// Regenerate from one full run with the JSON reporter:
///
/// ```sh
/// dart run tool/test_bundles/test_bundles.dart -- -r json
/// ```
///
/// Per suite, take the time of its first `testStart` to its last `testDone`
/// event and key it by the bundle file's stem (`features_settings` for
/// `.dart_tool/test_bundles/features_settings_test.dart`). Spans include
/// lane contention on the machine that measured them, which is fine for an
/// ordering and is why they are refreshed occasionally, not held exact.
/// Bundles missing here order as zero, after every calibrated one.
library;

/// Bundle stem to its measured span in milliseconds.
const Map<String, int> bundleDurationsMs = {
  'features_settings': 98216,
  'features_media': 96405,
  'features_activity': 92633,
  'features_tracearr': 61395,
  'features_stream': 49398,
  'demo': 43051,
  'core_widgets': 39925,
  'features_discover': 35299,
  'features_services': 31809,
  'features_music': 31056,
  'core': 28744,
  'features_truenas': 25971,
  'features_onboarding': 20312,
  'core_utils': 17290,
  'features_shell': 13976,
  'features_home': 13952,
  'features_qbittorrent': 11106,
  'core_theme': 10196,
  'features_import': 9702,
  'features_transmission': 8250,
  'features_sabnzbd': 7158,
  'features_movies': 7150,
  'features_nzbget': 6917,
  'features_series': 6882,
  'features_bazarr': 6098,
  'features_dockge': 5694,
  'features_readarr': 5656,
  'features_pairing': 5630,
  'core_network': 5592,
  'features_prowlarr': 5284,
  'features_emby': 4942,
  'core_profiles': 4932,
  'tool': 4839,
  'features_requests': 4665,
  'core_models': 4595,
  'features_npm': 4527,
  'features_unraid': 4495,
  'core_lifecycle': 4483,
  'features_release_search': 4090,
  'core_last_known': 3841,
  'core_platform': 3790,
  'core_identity': 3750,
  'core_capability': 3479,
  'features_jellyfin': 3476,
  'core_api': 3127,
  'features_outside': 2781,
  'features_plex': 2399,
  'core_status': 2106,
  'core_providers': 1419,
  'features_search': 1362,
  'features': 968,
  'design_catalog': 909,
  'e2e': 832,
};
