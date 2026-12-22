/// The Stack's card of a manager with many hosts: what it did not read is never
/// inside a total, and a host it did not ask is not one that is off.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/status/media_status.dart';
import 'package:cupola/features/containers/domain/models/managed_container.dart';
import 'package:cupola/features/containers/domain/models/managed_stack.dart';
import 'package:cupola/features/containers/presentation/containers_provider.dart';
import 'package:cupola/features/services/presentation/service_kpi_provider.dart';

final _host = ContainerSnapshot.of(const [], [
  ManagedContainer.fromDocker(
    id: 'web',
    name: 'web',
    state: 'running',
    status: 'Up 3 days',
    project: 'media',
  ),
]);

Map<String, (String, StatusTone?)> _figures(ContainerCensus census) => {
  for (final kpi in containerKpisOf(census)) kpi.label: (kpi.value, kpi.tone),
};

void main() {
  test('past the hosts it reads, every count is a floor', () {
    final figures = _figures(
      ContainerCensus.of(
        List.filled(kContainerCensusHosts, _host),
        hosts: 15,
        asked: kContainerCensusHosts,
      ),
    );

    expect(figures['Stacks'], ('12+', null));
    expect(figures['Containers'], ('12 of 12+', null));
    expect(figures['Faults'], ('0', null));
    expect(figures['Hosts'], ('12 of 15', null));
  });

  test('a host that is off is amber, and the counts are floors too', () {
    final figures = _figures(ContainerCensus.of([_host], hosts: 2));

    expect(figures['Stacks'], ('1+', null));
    expect(figures['Hosts'], ('1 of 2', StatusTone.warning));
  });

  test('with every host read, the figures are totals', () {
    final figures = _figures(ContainerCensus.of([_host, _host], hosts: 2));

    expect(figures['Stacks'], ('2', null));
    expect(figures['Hosts'], ('2 of 2', null));
  });
}
