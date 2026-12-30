import 'package:flutter_test/flutter_test.dart';

import 'package:cupola/core/network/connection_failure.dart';
import 'package:cupola/core/network/write_outcome.dart';
import 'package:cupola/features/truenas/data/truenas_ws_client.dart';
import 'package:cupola/features/truenas/data/virt_api.dart';
import 'package:cupola/features/truenas/domain/models/virt_instance.dart';
import 'package:cupola/features/truenas/presentation/virt/truenas_virt_screen.dart';

import '../../test_helpers/fixtures.dart';

/// A [TrueNasWsClient] that records every RPC instead of opening a socket. A
/// method with no answer is one this release does not have. An answer that is
/// an [Exception] is thrown, and a function is asked each time.
class _RecordingClient extends TrueNasWsClient {
  _RecordingClient(this.responses)
    : super(baseUrl: 'https://nas.local', apiKey: 'key');

  final Map<String, Object?> responses;
  final List<String> methods = [];
  final List<List<dynamic>> params = [];

  Object? _answer(String method, List<dynamic> params) {
    methods.add(method);
    this.params.add(params);
    if (!responses.containsKey(method)) {
      throw const TrueNasRpcException('Method not found', unknownMethod: true);
    }
    final answer = responses[method];
    if (answer is Exception) throw answer;
    return answer is Object? Function() ? answer() : answer;
  }

  @override
  Future<dynamic> call(
    String method, [
    List<dynamic> params = const [],
    Duration? timeout,
  ]) async => _answer(method, params);

  @override
  Future<dynamic> callJob(
    String method, [
    List<dynamic> params = const [],
    TrueNasJobProgress? onProgress,
    Duration timeout = const Duration(minutes: 5),
    Duration pollInterval = const Duration(seconds: 1),
  ]) async => _answer(method, params);
}

const _incusVm = {
  'id': 'win11',
  'name': 'win11',
  'type': 'VM',
  'status': 'RUNNING',
};
const _incusContainer = {
  'id': 'alpine',
  'name': 'alpine',
  'type': 'CONTAINER',
  'status': 'STOPPED',
};

/// Rows written from the schemas at TS-25.10.10 and TS-27.0.1, not captured
/// from a server.
List<dynamic> get _vms => jsonFixtureList('truenas/vm_query_25_10.json');
List<dynamic> get _containers =>
    jsonFixtureList('truenas/container_query_27.json');

Map<String, Object?> _libvirtRow(int id, String state) => {
  'id': id,
  'name': 'guest',
  'status': {'state': state},
};

void main() {
  group('the VMs of a server', () {
    test('25.10 with classic VMs and no Incus pool lists the classic ones, '
        'and asks no pool about them', () async {
      final client = _RecordingClient({
        'vm.query': _vms,
        'virt.instance.query': <Object>[],
      });

      final listing = await TrueNasVirtApi(client).getInstances('VM');

      expect(listing.instances.map((i) => i.id), ['vm.1', 'vm.2']);
      expect(listing.isPartial, isFalse);
      expect(client.methods, isNot(contains('virt.global.config')));
    });

    test('25.04.0, where there is no vm.*, lists the Incus ones', () async {
      final client = _RecordingClient({
        'virt.instance.query': [_incusVm, _incusContainer],
      });

      final listing = await TrueNasVirtApi(client).getInstances('VM');

      expect(listing.instances.map((i) => i.id), ['win11']);
      expect(listing.sources, {TrueNasVirtSource.incus});
      expect(listing.isPartial, isFalse);
    });

    test('a server with both lists both, and tells a name from another of the '
        'same name', () async {
      final client = _RecordingClient({
        'vm.query': _vms,
        'virt.instance.query': [_incusVm, _incusContainer],
      });

      final listing = await TrueNasVirtApi(client).getInstances('VM');

      expect(listing.instances.map((i) => (i.id, i.name)), [
        ('vm.1', 'HAOS'),
        ('vm.2', 'win11'),
        ('win11', 'win11'),
      ]);
    });

    test(
      'one subsystem failing leaves the other standing and is named',
      () async {
        const refused = TrueNasRpcException('Not authorized', forbidden: true);
        final client = _RecordingClient({
          'vm.query': refused,
          'virt.instance.query': [_incusVm],
        });

        final listing = await TrueNasVirtApi(client).getInstances('VM');

        expect(listing.instances.map((i) => i.id), ['win11']);
        expect(listing.missed, {TrueNasVirtSource.vm: refused});
      },
    );

    test('nothing answering is a failure, never an empty list', () {
      const gone = TrueNasException('Connection closed');
      final client = _RecordingClient({
        'vm.query': gone,
        'virt.instance.query': gone,
      });

      expect(TrueNasVirtApi(client).getInstances('VM'), throwsA(same(gone)));
    });

    test('the only subsystem there failing is a failure too', () {
      const gone = TrueNasException('Connection closed');
      final client = _RecordingClient({'vm.query': gone});

      expect(TrueNasVirtApi(client).getInstances('VM'), throwsA(same(gone)));
    });
  });

  group('the containers of a server', () {
    test('Incus has them up to 25.10, in the one query', () async {
      final client = _RecordingClient({
        'virt.instance.query': [_incusVm, _incusContainer],
      });

      final listing = await TrueNasVirtApi(client).getInstances('CONTAINER');

      expect(client.methods, ['virt.instance.query']);
      expect(listing.instances.map((i) => i.id), ['alpine']);
    });

    test('27 has them in container.*, asked once Incus is not there', () async {
      final client = _RecordingClient({'container.query': _containers});

      final listing = await TrueNasVirtApi(client).getInstances('CONTAINER');

      expect(client.methods, ['virt.instance.query', 'container.query']);
      expect(listing.instances.map((i) => i.id), [
        'container.1',
        'container.2',
      ]);
      expect(listing.sources, {TrueNasVirtSource.container});
    });

    test('Incus failing is a failure, not a server without it', () async {
      const gone = TrueNasException('Connection closed');
      final client = _RecordingClient({'virt.instance.query': gone});

      await expectLater(
        TrueNasVirtApi(client).getInstances('CONTAINER'),
        throwsA(same(gone)),
      );
      expect(client.methods, ['virt.instance.query']);
    });

    test('27 has no Incus setup to read, which is not a failure', () async {
      expect(
        await TrueNasVirtApi(_RecordingClient({})).getGlobalConfig(),
        isNull,
      );
    });
  });

  group('one instance', () {
    test('is asked of the subsystem its id names, by the wire id', () async {
      final client = _RecordingClient({
        'virt.instance.query': [_incusVm],
        'vm.query': [_vms.first],
        'container.query': [_containers.first],
      });
      final api = TrueNasVirtApi(client);

      expect((await api.getInstance('win11'))?.name, 'win11');
      expect((await api.getInstance('vm.1'))?.name, 'HAOS');
      expect((await api.getInstance('container.1'))?.name, 'web');

      expect(client.methods, [
        'virt.instance.query',
        'vm.query',
        'container.query',
      ]);
      expect(client.params.map((p) => (p.first as List).first), [
        ['id', '=', 'win11'],
        ['id', '=', 1],
        ['id', '=', 1],
      ]);
    });

    test('an unknown id answers null', () async {
      final client = _RecordingClient({'virt.instance.query': <dynamic>[]});

      expect(await TrueNasVirtApi(client).getInstance('ghost'), isNull);
    });
  });

  group('a classic VM read from vm.query', () {
    final haos = TrueNasVirtInstance.fromVm(
      Map<String, dynamic>.from(_vms.first as Map),
    );

    test('counts every CPU the guest sees, and reads MiB as bytes', () {
      expect(haos.cpuCount, 4);
      expect(haos.cpuLayout, (sockets: 1, cores: 2, threads: 2));
      expect(haos.memoryBytes, 4 * 1024 * 1024 * 1024);
      expect(haos.isRunning, isTrue);
      expect(haos.autostart, isTrue);
    });

    test('names its disks by their dataset, and the rest by what they are', () {
      expect(
        haos.devices.map((d) => (d.type, d.name, d.description, d.isDisk)),
        [
          ('Disk', 'tank/vms/haos', 'VirtIO', true),
          ('Network', 'br0', 'VirtIO', false),
          ('USB', '0x10c4:0xea60', '', false),
          ('Display', 'SPICE', '', false),
        ],
      );
    });

    test('a state TrueNAS could not read is unknown, never failed', () {
      final vm = TrueNasVirtInstance.fromVm(_libvirtRow(1, 'ERROR'));
      expect(vm.isUnread, isTrue);
      expect(vm.isRunning, isFalse);
    });
  });

  test('a 27 container with no memory limit has none, not an unknown one', () {
    final [web, dns] = [
      for (final row in _containers)
        TrueNasVirtInstance.fromContainer(
          Map<String, dynamic>.from(row as Map),
        ),
    ];
    expect(web.memoryBytes, 2 * 1024 * 1024 * 1024);
    expect(dns.memoryBytes, isNull);
    expect(web.devices.map((d) => (d.type, d.name, d.description)), [
      ('Network', 'truenasbr0', 'VirtIO'),
      ('Folder', '/mnt/tank/media', 'at /media'),
      ('GPU', 'Intel', '0000:00:02.0'),
    ]);
  });

  group('commands', () {
    test('an Incus instance keeps its own methods', () async {
      final client = _RecordingClient({
        'virt.instance.start': null,
        'virt.instance.stop': null,
        'virt.instance.restart': null,
        'virt.instance.delete': null,
      });
      final api = TrueNasVirtApi(client);

      await api.start('win11');
      await api.stop('win11');
      await api.restart('win11');
      await api.delete('win11');

      expect(client.methods, [
        'virt.instance.start',
        'virt.instance.stop',
        'virt.instance.restart',
        'virt.instance.delete',
      ]);
      expect(client.params.map((p) => p.first), everyElement('win11'));
    });

    test('a classic VM takes vm.*, by its number', () async {
      final client = _RecordingClient({
        'vm.start': null,
        'vm.resume': null,
        'vm.stop': null,
        'vm.query': [_libvirtRow(3, 'STOPPED')],
        'vm.restart': null,
      });
      final api = TrueNasVirtApi(client);

      await api.start('vm.3');
      await api.resume('vm.3');
      await api.stop('vm.3');
      await api.restart('vm.3');

      expect(client.methods, [
        'vm.start',
        'vm.resume',
        'vm.stop',
        'vm.query',
        'vm.restart',
      ]);
      expect(client.params[0], [3]);
      expect(client.params[2], [
        3,
        {'force': false, 'force_after_timeout': false},
      ]);
      expect(client.params[4], [3]);
    });

    test('a stop whose outcome TrueNAS cannot read is not a stop', () async {
      final client = _RecordingClient({
        'vm.stop': null,
        'vm.query': [_libvirtRow(3, 'ERROR')],
      });

      await expectLater(
        TrueNasVirtApi(client).stop('vm.3'),
        throwsA(
          isA<TrueNasInstanceFailure>().having(
            failureDiagnostic,
            'detail',
            'It was asked to shut down, and TrueNAS cannot tell whether it '
                'did.',
          ),
        ),
      );
    });

    test('a stop the guest ignored is a failure that says so', () async {
      final client = _RecordingClient({
        'vm.stop': null,
        'vm.query': [_libvirtRow(3, 'RUNNING')],
      });

      Object? failure;
      try {
        await TrueNasVirtApi(client).stop('vm.3');
      } catch (e) {
        failure = e;
      }

      expect(failure, isA<TrueNasInstanceFailure>());
      expect(
        failureDiagnostic(failure),
        'It was asked to shut down and is still running.',
      );
      // Read back, so nothing is left to guess and Stop can be offered again.
      expect(writeMayHaveLanded(failure!), isFalse);
    });

    test('a refusal keeps the reason, without the code', () async {
      final client = _RecordingClient({
        'vm.start': const TrueNasRpcException(
          '[ENOMEM] Cannot guarantee memory for guest HAOS',
        ),
      });

      await expectLater(
        TrueNasVirtApi(client).start('vm.1'),
        throwsA(
          isA<TrueNasInstanceFailure>().having(
            (e) => e.failureDetail,
            'failureDetail',
            'Cannot guarantee memory for guest HAOS',
          ),
        ),
      );
    });

    test('a dropped connection is never passed off as a refusal: the command '
        'may have gone through', () async {
      const gone = TrueNasException('Connection closed');
      final client = _RecordingClient({'vm.start': gone});

      Object? failure;
      try {
        await TrueNasVirtApi(client).start('vm.1');
      } catch (e) {
        failure = e;
      }

      expect(failure, same(gone));
      expect(writeMayHaveLanded(failure!), isTrue);
    });

    test('a key that may not is still a permission refusal', () {
      const refused = TrueNasRpcException('Not authorized', forbidden: true);
      final client = _RecordingClient({'vm.start': refused});

      expect(TrueNasVirtApi(client).start('vm.1'), throwsA(same(refused)));
    });

    test('27 has no container.restart: a stop that gives up, then a '
        'start', () async {
      final client = _RecordingClient({
        'container.query': [_libvirtRow(1, 'RUNNING')],
        'container.stop': null,
        'container.start': null,
      });

      await TrueNasVirtApi(client).restart('container.1');

      expect(client.methods, [
        'container.query',
        'container.stop',
        'container.start',
      ]);
      expect(client.params[1], [
        1,
        {'force': false, 'force_after_timeout': true},
      ]);
      expect(client.params[2], [1]);
    });

    test('a container that stopped and did not come back says both', () async {
      final client = _RecordingClient({
        'container.query': [_libvirtRow(1, 'RUNNING')],
        'container.stop': null,
        'container.start': const TrueNasRpcException(
          '[EFAULT] Dataset not found',
        ),
      });

      await expectLater(
        TrueNasVirtApi(client).restart('container.1'),
        throwsA(
          isA<TrueNasInstanceFailure>().having(
            (e) => e.failureDetail,
            'failureDetail',
            'It stopped and did not start again. Dataset not found',
          ),
        ),
      );
    });

    test('restarting a container that is off only starts it', () async {
      final client = _RecordingClient({
        'container.query': [_libvirtRow(1, 'STOPPED')],
        'container.start': null,
      });

      await TrueNasVirtApi(client).restart('container.1');

      expect(client.methods, ['container.query', 'container.start']);
    });

    test('a container is deleted unforced, and a refusal reads in words of '
        'ours', () async {
      final client = _RecordingClient({'container.delete': null});
      await TrueNasVirtApi(client).delete('container.2');
      expect(client.params.single, [2]);

      Future<String> refusal(String server) async {
        try {
          await TrueNasVirtApi(
            _RecordingClient({'container.delete': TrueNasJobException(server)}),
          ).delete('container.2');
        } on TrueNasInstanceFailure catch (e) {
          return e.failureDetail;
        }
        return 'no refusal';
      }

      expect(
        await refusal(
          "[ENOTEMPTY] container_delete.recursive: Container 'dns' dataset "
          "'tank/dns' has 2 snapshot(s). Set `recursive` to delete the "
          'container together with them.',
        ),
        'Its dataset holds snapshots or other datasets. Delete those in '
        'TrueNAS first.',
      );
      expect(
        await refusal(
          "[EBUSY] container_delete.force: Container 'dns' is running. Stop "
          'it first, or pass force=True to stop and delete it.',
        ),
        'It is running. Stop it first.',
      );
    });

    test('a classic VM is never deleted from here', () {
      expect(
        TrueNasVirtApi(_RecordingClient({})).delete('vm.1'),
        throwsUnsupportedError,
      );
    });
  });

  group('the memory a VM holds', () {
    test('is a figure in bytes, and a zero is no figure', () async {
      final api = TrueNasVirtApi(
        _RecordingClient({'vm.get_memory_usage': 4294967296}),
      );
      expect(await api.getMemoryUsage('vm.1'), 4294967296);
      expect(
        await TrueNasVirtApi(
          _RecordingClient({'vm.get_memory_usage': 0}),
        ).getMemoryUsage('vm.1'),
        isNull,
      );
    });
  });

  group('the id the app passes around', () {
    test('round-trips a number, and leaves an Incus name alone', () {
      expect(trueNasVirtId(TrueNasVirtSource.vm, 3), 'vm.3');
      expect(trueNasVirtRef('vm.3'), (source: TrueNasVirtSource.vm, wire: 3));
      expect(trueNasVirtRef('container.12'), (
        source: TrueNasVirtSource.container,
        wire: 12,
      ));
      for (final name in ['vm', 'vm-3', 'container', 'web1']) {
        expect(trueNasVirtRef(name), (
          source: TrueNasVirtSource.incus,
          wire: name,
        ));
      }
    });
  });

  group('TrueNasVirtKind', () {
    test('the two old paths open on the pill they used to be a door for', () {
      expect(TrueNasVirtKind.fromWire('VM'), TrueNasVirtKind.vm);
      expect(TrueNasVirtKind.fromWire('vm'), TrueNasVirtKind.vm);
      expect(TrueNasVirtKind.fromWire('CONTAINER'), TrueNasVirtKind.container);
    });

    test('anything unrecognised opens on Containers, never on nothing', () {
      expect(TrueNasVirtKind.fromWire(null), TrueNasVirtKind.container);
      expect(TrueNasVirtKind.fromWire(''), TrueNasVirtKind.container);
    });

    test('the section has exactly two pills', () {
      expect(TrueNasVirtKind.values.map((k) => k.label), ['Containers', 'VMs']);
    });
  });
}
