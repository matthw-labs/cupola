import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/utils/service_routes.dart';
import 'package:cupola/features/services/domain/service_tab.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/unraid_view.dart';

void main() {
  test('Storage holds Array then Shares, in that order', () {
    expect(UnraidView.of(ServiceTab.storage), [
      UnraidView.array,
      UnraidView.shares,
    ]);
    expect(UnraidView.of(ServiceTab.docker), isEmpty);
  });

  test('Array is the tab root and Shares is its own query', () {
    expect(UnraidView.array.location, ServiceRoutes.unraidStorage);
    expect(
      UnraidView.shares.location,
      '${ServiceRoutes.unraidStorage}?view=shares',
    );
  });

  test('an absent or unknown view is the first one', () {
    expect(UnraidView.fromQuery(ServiceTab.storage, null), UnraidView.array);
    expect(
      UnraidView.fromQuery(ServiceTab.storage, 'no-such-view'),
      UnraidView.array,
    );
    expect(
      UnraidView.fromQuery(ServiceTab.storage, 'shares'),
      UnraidView.shares,
    );
    expect(UnraidView.fromQuery(ServiceTab.docker, 'shares'), isNull);
  });

  test('the bar carries Storage and System, not Array and Shares', () {
    expect(tabsFor(ServiceKey.unraid), [
      ServiceTab.overview,
      ServiceTab.storage,
      ServiceTab.docker,
      ServiceTab.vms,
      ServiceTab.notifications,
      ServiceTab.system,
    ]);
  });
}
