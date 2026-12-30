import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/features/truenas/data/truenas_api_base.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';

/// A command TrueNAS took and an instance did not carry out, or that TrueNAS
/// refused with a reason worth reading (no memory left to start a VM): the
/// sentence is the answer, so it is kept for the screen.
class TrueNasInstanceFailure extends TrueNasException
    implements HasFailureDetail, ServiceRefusedWrite {
  const TrueNasInstanceFailure(super.message);

  @override
  String get failureDetail => message;
}

/// Virtualization: the containers and the VMs of whichever subsystems the
/// server has (see [TrueNasVirtSource]).
///
/// Every call takes the app's id and is routed by [trueNasVirtRef], so no
/// screen chooses between `virt.instance.*`, `vm.*` and `container.*`.
class TrueNasVirtApi extends TrueNasApiBase {
  const TrueNasVirtApi(super.client);

  /// How long a stop or a restart outside Incus may take: a guest is given its
  /// own `shutdown_timeout`, 300 seconds at the most, before the job ends.
  static const _shutdownWait = Duration(minutes: 6);

  /// How long a start may go unanswered: it is not a job outside Incus, so the
  /// call itself waits for the guest to be up.
  static const _startWait = Duration(minutes: 1);

  /// Incus's own setup, or null on a release without Incus.
  Future<TrueNasVirtGlobalConfig?> getGlobalConfig() async {
    try {
      return await fetchObject(
        'virt.global.config',
        TrueNasVirtGlobalConfig.fromJson,
      );
    } on TrueNasRpcException catch (e) {
      if (e.unknownMethod) return null;
      rethrow;
    }
  }

  /// The instances of a given [type] (`CONTAINER` or `VM`).
  ///
  /// The VMs are the classic ones and Incus's together: from 25.04.2 a server
  /// can carry both, and neither needs the other (a classic VM exists with no
  /// Incus pool). The containers are Incus's, or `container.*` where Incus is
  /// gone, asked only then.
  ///
  /// A subsystem that fails leaves the other's rows standing and is named in
  /// [TrueNasVirtListing.missed]. This throws only when none answered.
  Future<TrueNasVirtListing> getInstances(String type) async {
    final reads = <_Read>[];
    if (type.toUpperCase() == 'VM') {
      reads.addAll(
        await Future.wait([
          _read(TrueNasVirtSource.vm, type),
          _read(TrueNasVirtSource.incus, type),
        ]),
      );
    } else {
      final incus = await _read(TrueNasVirtSource.incus, type);
      reads.add(incus);
      if (incus.isAbsent) {
        reads.add(await _read(TrueNasVirtSource.container, type));
      }
    }
    final there = reads.where((read) => !read.isAbsent).toList();
    if (there.every((read) => read.error != null)) {
      final failed = there.isEmpty ? reads.first : there.first;
      Error.throwWithStackTrace(failed.error!, failed.stack!);
    }
    return TrueNasVirtListing(
      [for (final read in there) ...read.rows],
      sources: {for (final read in there) read.source},
      missed: {for (final read in there) read.source: ?read.error},
    );
  }

  Future<_Read> _read(TrueNasVirtSource source, String type) async {
    try {
      final rows = await queryList(_queryOf(source), _parserOf(source));
      return _Read(source, [
        for (final row in rows)
          if (row.type.toUpperCase() == type.toUpperCase()) row,
      ]);
    } catch (error, stack) {
      return _Read(source, const [], error: error, stack: stack);
    }
  }

  static String _queryOf(TrueNasVirtSource source) => switch (source) {
    TrueNasVirtSource.incus => 'virt.instance.query',
    TrueNasVirtSource.vm => 'vm.query',
    TrueNasVirtSource.container => 'container.query',
  };

  static TrueNasVirtInstance Function(Map<String, dynamic>) _parserOf(
    TrueNasVirtSource source,
  ) => switch (source) {
    TrueNasVirtSource.incus => TrueNasVirtInstance.fromJson,
    TrueNasVirtSource.vm => TrueNasVirtInstance.fromVm,
    TrueNasVirtSource.container => TrueNasVirtInstance.fromContainer,
  };

  Future<TrueNasVirtInstance?> getInstance(String id) {
    final ref = trueNasVirtRef(id);
    return queryFirst(_queryOf(ref.source), _parserOf(ref.source), [
      [
        ['id', '=', ref.wire],
      ],
    ]);
  }

  /// The devices of an Incus instance. The others carry theirs in
  /// [TrueNasVirtInstance.devices].
  Future<List<TrueNasVirtDevice>> getDevices(String id) =>
      queryList('virt.instance.device_list', TrueNasVirtDevice.fromJson, [id]);

  /// The memory a running classic VM holds on the NAS, in bytes, or null when
  /// TrueNAS gave no figure.
  Future<int?> getMemoryUsage(String id) async {
    final raw = await client.call('vm.get_memory_usage', [
      trueNasVirtRef(id).wire,
    ]);
    // libvirt's figure is absent for a guest that is not up, and the
    // middleware sends that as a zero.
    return raw is int && raw > 0 ? raw : null;
  }

  Future<dynamic> start(String id) {
    final (:source, :wire) = trueNasVirtRef(id);
    if (source == TrueNasVirtSource.incus) {
      return client.callJob('virt.instance.start', [wire]);
    }
    return _saying(
      () => client.call('${source.name}.start', [wire], _startWait),
    );
  }

  /// Wakes a suspended classic VM, which `vm.start` refuses.
  Future<dynamic> resume(String id) => _saying(
    () => client.call('vm.resume', [trueNasVirtRef(id).wire], _startWait),
  );

  /// Asks the guest to shut down.
  ///
  /// Outside Incus the job ends without an error even when the guest ignored
  /// it, so the state is read back, and a guest still up is a failure here. So
  /// is one whose state TrueNAS cannot read: nobody saw it stop.
  Future<dynamic> stop(String id, {bool force = false}) async {
    final (:source, :wire) = trueNasVirtRef(id);
    if (source == TrueNasVirtSource.incus) {
      return client.callJob('virt.instance.stop', [
        wire,
        {'force': force, 'timeout': -1},
      ]);
    }
    await _saying(
      () => client.callJob(
        '${source.name}.stop',
        [
          wire,
          {'force': force, 'force_after_timeout': false},
        ],
        null,
        _shutdownWait,
      ),
    );
    final after = await getInstance(id);
    if (after == null) return;
    if (after.isRunning) {
      throw const TrueNasInstanceFailure(
        'It was asked to shut down and is still running.',
      );
    }
    if (after.isUnread) {
      throw const TrueNasInstanceFailure(
        'It was asked to shut down, and TrueNAS cannot tell whether it did.',
      );
    }
  }

  /// Restarts an instance. Outside Incus a guest that does not shut down in
  /// its own time is turned off: `vm.restart` does that itself, and
  /// `container.*` has no restart, so it is the stop and the start that
  /// TrueNAS's own page sends.
  Future<dynamic> restart(String id, {bool force = false}) async {
    final (:source, :wire) = trueNasVirtRef(id);
    switch (source) {
      case TrueNasVirtSource.incus:
        return client.callJob('virt.instance.restart', [
          wire,
          {'force': force, 'timeout': -1},
        ]);
      case TrueNasVirtSource.vm:
        return _saying(
          () => client.callJob('vm.restart', [wire], null, _shutdownWait),
        );
      case TrueNasVirtSource.container:
        // Read first, so that asking again after a stop with no start starts
        // it, rather than stopping what is already off.
        if ((await getInstance(id))?.isRunning ?? false) {
          await _saying(
            () => client.callJob(
              'container.stop',
              [
                wire,
                {'force': force, 'force_after_timeout': true},
              ],
              null,
              _shutdownWait,
            ),
          );
        }
        try {
          await start(id);
        } on TrueNasInstanceFailure catch (e) {
          throw TrueNasInstanceFailure(
            'It stopped and did not start again. ${e.message}',
          );
        }
    }
  }

  /// Creates an Incus instance.
  Future<dynamic> create(Map<String, dynamic> payload) =>
      client.callJob('virt.instance.create', [payload]);

  /// Deletes an Incus instance or a 27 container. Never forced: TrueNAS
  /// refuses a container that is running, or whose dataset holds snapshots or
  /// other datasets. Both are said in words of ours, since the server's name
  /// the API's own switches for them.
  Future<dynamic> delete(String id) async {
    final (:source, :wire) = trueNasVirtRef(id);
    if (source == TrueNasVirtSource.incus) {
      return client.callJob('virt.instance.delete', [wire]);
    }
    if (source == TrueNasVirtSource.vm) {
      throw UnsupportedError('Cupola does not delete classic VMs');
    }
    try {
      return await _saying(() => client.callJob('container.delete', [wire]));
    } on TrueNasInstanceFailure catch (e) {
      if (e.message.contains('container_delete.force')) {
        throw const TrueNasInstanceFailure('It is running. Stop it first.');
      }
      if (e.message.contains('container_delete.recursive')) {
        throw const TrueNasInstanceFailure(
          'Its dataset holds snapshots or other datasets. Delete those in '
          'TrueNAS first.',
        );
      }
      rethrow;
    }
  }

  /// Runs [command], keeping the reason TrueNAS gave for turning it down.
  /// Only the server's own answers: a refused key, a missing method and a
  /// connection that dropped are not about the instance, and stay what they
  /// were (after a drop the command may have gone through).
  static Future<T> _saying<T>(Future<T> Function() command) async {
    try {
      return await command();
    } on TrueNasJobException catch (e) {
      throw _said(e);
    } on TrueNasRpcException catch (e) {
      if (e.forbidden ||
          e.unknownMethod ||
          e.reason != ServiceFailureReason.unknown) {
        rethrow;
      }
      throw _said(e);
    }
  }

  /// `[ENOMEM] Cannot guarantee memory…`: the code is the server's own.
  static TrueNasInstanceFailure _said(TrueNasException e) =>
      TrueNasInstanceFailure(
        e.message.replaceFirst(RegExp(r'^\[[A-Z]+\]\s*'), ''),
      );
}

/// What one subsystem answered.
class _Read {
  const _Read(this.source, this.rows, {this.error, this.stack});

  final TrueNasVirtSource source;
  final List<TrueNasVirtInstance> rows;
  final Object? error;
  final StackTrace? stack;

  /// The release has no such subsystem: a version, not a failure.
  bool get isAbsent => switch (error) {
    TrueNasRpcException(:final unknownMethod) => unknownMethod,
    _ => false,
  };
}
