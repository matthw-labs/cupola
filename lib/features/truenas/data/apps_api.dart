import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/domain/models/app.dart';

/// Installed application operations (`app.*`).
class TrueNasAppsApi extends TrueNasApiBase {
  const TrueNasAppsApi(super.client);

  Future<List<TrueNasApp>> getApps() =>
      queryList('app.query', TrueNasApp.fromJson);

  Future<TrueNasApp?> getApp(String name) =>
      queryFirst('app.query', TrueNasApp.fromJson, [
        [
          ['name', '=', name],
        ],
      ]);

  Future<dynamic> start(String name) => client.callJob('app.start', [name]);

  Future<dynamic> stop(String name) => client.callJob('app.stop', [name]);

  Future<dynamic> upgrade(String name) => client.callJob('app.upgrade', [name]);

  Future<dynamic> delete(String name) => client.callJob('app.delete', [name]);

  /// The next version's name and changelog (`app.upgrade_summary`, positional
  /// `[app_name, options]`).
  Future<TrueNasUpgradeSummary> upgradeSummary(String name) =>
      fetchObject('app.upgrade_summary', TrueNasUpgradeSummary.fromJson, [
        name,
        {'app_version': 'latest'},
      ]);

  /// Versions the app can go back to, oldest first (`app.rollback_versions`).
  Future<List<String>> rollbackVersions(String name) async {
    final result = await client.call('app.rollback_versions', [name]);
    if (result is! List) return const [];
    return result.whereType<String>().toList(growable: false);
  }

  /// Goes back to [version] as a job. `rollback_snapshot: false` keeps the
  /// app's data where it is: the middleware's default rolls the app's data
  /// back to a snapshot taken at that version, which this screen promises
  /// it does not do.
  Future<dynamic> rollback(String name, String version) =>
      client.callJob('app.rollback', [
        name,
        {'app_version': version, 'rollback_snapshot': false},
      ]);
}
