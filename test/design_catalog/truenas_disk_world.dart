/// The server the Disks view, the disk page and the pool page's scrub card
/// draw: one RAIDZ2 pool `tank` of three disks, two disks in no pool, one
/// pool scan (or none), the alerts and temperatures a scene names.
///
/// Each scene builds its own [diskWorld] and passes it to
/// [trueNasSceneOverrides]; nothing here is written.

library;

/// A scan of `tank` in progress, 42% through, with two hours to go and no
/// errors so far.
const scrubbingScan = {
  'function': 'SCRUB',
  'state': 'SCANNING',
  'percentage': 42.0,
  'total_secs_left': 7200,
  'errors': 0,
  'pause': false,
};

/// A scrub that finished on Sunday 7 December 2025, 3 am UTC. TrueNAS reports
/// a finished scan above 100 (101 live), which the page must never print.
const finishedScan = {
  'function': 'SCRUB',
  'state': 'FINISHED',
  'percentage': 101.0,
  'end_time': {'\$date': 1765076400000},
  'errors': 0,
  'pause': false,
};

/// The same scrub, paused where it was.
const pausedScan = {
  'function': 'SCRUB',
  'state': 'SCANNING',
  'percentage': 42.0,
  'errors': 0,
  'pause': true,
};

Map<String, Object?> _member(String disk, {int checksumErrors = 0}) => {
  'disk': disk,
  'status': 'ONLINE',
  'stats': {
    'read_errors': 0,
    'write_errors': 0,
    'checksum_errors': checksumErrors,
  },
};

Map<String, Object?> _disk({
  required String name,
  required int sizeBytes,
  required String type,
  required String? pool,
  String? model,
  String? serial,
  String hddStandby = '30',
  int? rotationRate,
}) => {
  'identifier': name,
  'name': name,
  'serial': serial,
  'size': sizeBytes,
  'model': model,
  'type': type,
  'rotationrate': rotationRate,
  'pool': pool,
  'description': '',
  'hddstandby': hddStandby,
};

/// The scene's server. [scan] is the pool's scan (null for none), [errors]
/// the alerts on the server, [checksumErrorsOnSdb] what ZFS counted on sdb,
/// and [temperatures] the readings (a null one is a disk with none). A
/// reading is a number, or on 25.10 `[temp, critical]`, the threshold the
/// release reports with it. [systemVersion] is the server's release: 25.10
/// by default, where the thresholds are read.
Map<String, Object?> diskWorld({
  Map<String, Object?>? scan,
  String vdevStatus = 'ONLINE',
  List<Map<String, Object?>> alerts = const [],
  int checksumErrorsOnSdb = 0,
  String systemVersion = 'TrueNAS-SCALE-25.10.9',
  Map<String, Object?> temperatures = const {
    'sdb': 34,
    'sdc': 36,
    'sde': 33,
    'nvme0n1': 41,
    'sdd': 29,
  },
  Map<String, Object?> ranges = const {
    'sdb': {'min': 29, 'max': 38, 'avg': 33.4},
    'sdc': {'min': 31, 'max': 39, 'avg': 35.2},
    'sde': {'min': 28, 'max': 36, 'avg': 32.1},
    'nvme0n1': {'min': 36, 'max': 45, 'avg': 40.6},
    'sdd': {'min': 27, 'max': 31, 'avg': 29.0},
  },
}) => {
  'system.version': systemVersion,
  'pool.query': [
    {
      'id': 1,
      'name': 'tank',
      'status': 'ONLINE',
      'healthy': true,
      'size': 47960000000000,
      'allocated': 34300000000000,
      'free': 12400000000000,
      'scan': ?scan,
      'topology': {
        'data': [
          {
            'type': 'RAIDZ2',
            'status': vdevStatus,
            'children': [
              _member('sdb', checksumErrors: checksumErrorsOnSdb),
              _member('sdc'),
              _member('sde'),
            ],
          },
        ],
      },
    },
  ],
  'disk.query': [
    _disk(
      name: 'sdb',
      sizeBytes: 4000787030016,
      type: 'HDD',
      pool: 'tank',
      model: 'WDC WD40EFRX',
      serial: 'ZL2PQR7T',
      rotationRate: 5400,
    ),
    _disk(
      name: 'sdc',
      sizeBytes: 4000787030016,
      type: 'HDD',
      pool: 'tank',
      model: 'WDC WD40EFRX',
      serial: 'ZL2PQR8A',
      hddStandby: 'ALWAYS ON',
      rotationRate: 5400,
    ),
    _disk(
      name: 'sde',
      sizeBytes: 4000787030016,
      type: 'HDD',
      pool: 'tank',
      model: 'WDC WD40EFRX',
      serial: 'ZL2PQR9C',
      rotationRate: 5400,
    ),
    _disk(
      name: 'nvme0n1',
      sizeBytes: 2000398934016,
      type: 'SSD',
      pool: null,
      model: 'Samsung SSD 980 PRO',
      serial: 'S6B0NX0T',
      hddStandby: 'ALWAYS ON',
    ),
    _disk(
      name: 'sdd',
      sizeBytes: 2000398934016,
      type: 'HDD',
      pool: null,
      model: 'WDC WD20EARS',
      serial: 'WD-WCAVY1',
    ),
  ],
  'disk.temperatures': temperatures,
  'disk.temperature_agg': ranges,
  'alert.list': alerts,
};

/// An uncorrectable-error alert for [disk], as TrueNAS formats it.
Map<String, Object?> uncorrectableAlert(String disk, int errors) => {
  'uuid': 'ue-$disk',
  'level': 'CRITICAL',
  'klass': 'UncorrectableErrors',
  'formatted':
      '$errors uncorrectable ${errors == 1 ? 'error' : 'errors'} reported '
      'for $disk.',
  'dismissed': false,
  'args': {'ue': errors, 'name': disk},
};
