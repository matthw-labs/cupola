import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/providers/provider_retry.dart';
import 'package:cupola/features/truenas/domain/models/service_item.dart';
import 'package:cupola/features/truenas/domain/truenas_words.dart';
import 'package:cupola/features/truenas/presentation/truenas_actions.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

/// All system services: the share banners' running state and the System ›
/// Services screen read this one provider.
final truenasServicesProvider =
    FutureProvider.autoDispose<List<TrueNasServiceItem>>((ref) async {
      ref.watch(truenasClientProvider);
      return ref.watch(truenasSystemApiProvider).getServices();
    }, retry: noProviderRetry);

/// Starts or stops the service [name] (its TrueNAS id, `cifs`). The one path
/// every start and stop of a service takes, from a share's banner and from
/// the Services screen alike.
///
/// Starting interrupts nothing, so it is one tap. Stopping a service
/// interrupts every client of it, but the toggle is how it is undone at once,
/// so it stays one tap too: the banner and the row both name the service in
/// the toggle's label.
Future<bool> setTrueNasServiceRunning(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required bool start,
}) {
  final label = serviceNameWord(name);
  return runTrueNasAction(
    context,
    ref,
    action: () {
      final api = ref.read(truenasSystemApiProvider);
      return start ? api.startService(name) : api.stopService(name);
    },
    successMessage: start ? 'Started $label' : 'Stopped $label',
    failureMessage: start ? 'Could not start $label' : 'Could not stop $label',
    invalidate: [truenasServicesProvider],
  );
}
