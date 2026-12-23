/// The servers the virtualization pages draw, told apart as real ones are: by
/// the methods they have. TrueNAS 25.04.0 has Incus alone, 25.10 has the
/// classic VMs beside it, 27 has the classic VMs and containers of its own.
library;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;

import 'package:cupola/core/capability/capability_scope.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/presentation/truenas_provider.dart';

import '../test_helpers/capability_overrides.dart';
import '../test_helpers/fixtures.dart';
import '../test_helpers/settings_scope.dart';
import 'truenas_world.dart';

const _pool = {'pool': 'tank', 'state': 'INITIALIZED'};
const _noPool = {'pool': null, 'state': 'NO_POOL'};

/// An Incus VM and an Incus container.
const _incus = [
  {
    'id': 'debian',
    'name': 'debian',
    'type': 'VM',
    'status': 'STOPPED',
    'cpu': 2,
    'memory': 4294967296,
    'autostart': false,
    'image': {'os': 'Debian', 'release': '13'},
  },
  {
    'id': 'devbox',
    'name': 'devbox',
    'type': 'CONTAINER',
    'status': 'RUNNING',
    'cpu': 1,
    'memory': 1073741824,
    'autostart': true,
    'image': {'os': 'Alpine', 'release': '3.21'},
  },
];

/// 25.10 with two classic VMs, and no pool ever chosen for Incus.
Map<String, Object?> classicVmsWorld() => {
  'system.version': 'TrueNAS-25.10.10',
  'virt.global.config': _noPool,
  'virt.instance.query': <Object>[],
  'vm.query': jsonFixtureList('truenas/vm_query_25_10.json'),
  'vm.get_memory_usage': 4294967296,
};

/// 25.10 with the classic VMs and one Incus made on 25.04.0.
Map<String, Object?> mixedVmsWorld() => {
  ...classicVmsWorld(),
  'virt.global.config': _pool,
  'virt.instance.query': _incus,
};

/// 25.04.0, where every VM is an Incus one.
Map<String, Object?> incusWorld() => {
  'system.version': 'TrueNAS-25.04.0',
  'virt.global.config': _pool,
  'virt.instance.query': _incus,
};

/// 27: no `virt.*`.
Map<String, Object?> world27() => {
  'system.version': 'TrueNAS-27.0.1',
  'vm.query': jsonFixtureList('truenas/vm_query_25_10.json'),
  'vm.get_memory_usage': 4294967296,
  'container.query': jsonFixtureList('truenas/container_query_27.json'),
};

/// One scene's server, which answers `Method not found` to a virtualization
/// method it was not given, throws an [Exception] it was, and leaves a call
/// answered with a [Completer] waiting.
class _VirtBackend extends TrueNasCatalogBackend {
  _VirtBackend(this.world);

  final Map<String, Object?> world;

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async {
    if (!world.containsKey(method)) {
      if (RegExp(r'^(virt|vm|container)\.').hasMatch(method)) {
        throw const TrueNasRpcException(
          'Method not found',
          unknownMethod: true,
        );
      }
      return trueNasWorld[method];
    }
    final answer = world[method];
    if (answer is Exception) throw answer;
    if (answer is Completer<Object?>) return answer.future;
    if (answer is List && params.isNotEmpty) {
      final id = ((params.first as List).first as List).last;
      return [
        for (final row in answer)
          if ((row as Map)['id'] == id) row,
      ];
    }
    return answer;
  }
}

/// What every scene shares: a configured NAS. The key's grant is the scene's,
/// since a container takes one override of a provider.
Future<List<Override>> virtSceneBase() =>
    settingsScopeOverrides(configured: const [ServiceKey.truenas]);

/// [world] as the server of one scene, read with a key that holds [grant].
List<Override> virtSceneWorld(
  Map<String, Object?> world, {
  CapabilityGrant grant = const CapabilityGrant.readWrite(),
}) => [
  truenasClientProvider.overrideWithValue(_VirtBackend(world)),
  capabilityOverride({trueNasConnectionId: grant}),
];
