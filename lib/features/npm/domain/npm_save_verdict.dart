import 'package:cupola/features/npm/domain/models/npm_models.dart';

/// What became of a configuration NPM took: it answers 200 to a block nginx
/// then refuses, so only the host read again tells.
enum NpmSaveVerdict {
  /// nginx loaded it.
  loaded,

  /// nginx refused it, and the host is not served.
  refused,

  /// The host is off: NPM keeps the text and gives nginx nothing to load.
  /// What the host says of nginx is from the last time it was on.
  hostOff,

  /// The host could not be read again.
  unknown;

  /// [after] is the host as NPM reports it after the save, null when it did
  /// not.
  static NpmSaveVerdict of(NpmProxyHost? after) => switch (after) {
    null => unknown,
    NpmProxyHost(enabled: false) => hostOff,
    NpmProxyHost(configLoaded: true) => loaded,
    _ => refused,
  };
}
