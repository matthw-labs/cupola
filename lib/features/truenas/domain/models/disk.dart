import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// The days of disk temperature the page's range reads. TrueNAS keeps seven
/// days of per-second history and `disk.temperature_agg` clamps to seven, so a
/// longer label would promise history the server does not hold.
const truenasTemperatureDays = 7;

/// A disk from `disk.query` (with `extra.pools`). Temperature is not on it:
/// `disk.temperatures` reads that apart.
class TrueNasDisk {
  /// TrueNAS's own id for the disk, as `disk.query` gives it.
  final String identifier;

  /// The device name as the kernel gives it: `sda`, `nvme0n1`.
  final String name;
  final String? serial;
  final int? sizeBytes;
  final String? model;

  /// `HDD`, `SSD`, or empty when the server gave none.
  final String type;

  /// The spin speed in RPM, null for an SSD.
  final int? rotationRate;

  /// The pool the disk is in, or null when it is in none.
  final String? pool;
  final String? description;

  /// TrueNAS's spin-down setting: `ALWAYS ON`, or the minutes idle before the
  /// disk sleeps (`30`). Empty when the server gave none.
  final String hddStandby;

  const TrueNasDisk({
    required this.identifier,
    required this.name,
    this.serial,
    this.sizeBytes,
    this.model,
    this.type = '',
    this.rotationRate,
    this.pool,
    this.description,
    this.hddStandby = '',
  });

  /// Whether the disk belongs to a pool. A disk in none is backlog, never a
  /// fault: it is free to be added.
  bool get inPool => pool != null && pool!.isNotEmpty;

  factory TrueNasDisk.fromJson(Map<String, dynamic> json) {
    final pool = stringOrNull(json['pool']);
    return TrueNasDisk(
      identifier:
          stringOrNull(json['identifier']) ?? stringOrNull(json['name']) ?? '',
      name: stringOrNull(json['name']) ?? '',
      serial: stringOrNull(json['serial']),
      sizeBytes: intOrNull(json['size']),
      model: stringOrNull(json['model']),
      type: stringOrNull(json['type']) ?? '',
      rotationRate: intOrNull(json['rotationrate']),
      pool: pool == null || pool.isEmpty ? null : pool,
      description: stringOrNull(json['description']),
      hddStandby: stringOrNull(json['hddstandby']) ?? '',
    );
  }
}

/// A disk's temperature now, and the critical threshold TrueNAS reports for
/// it. [critical] is null when the release gives none (25.04, or a disk that
/// reports no threshold): such a disk is never hot, because nothing sets the
/// line for it.
class TrueNasDiskTemperature {
  final double? celsius;
  final double? critical;

  const TrueNasDiskTemperature({this.celsius, this.critical});

  /// At or above the disk's own critical threshold. A disk with no reading or
  /// no threshold is never hot.
  bool get isHot {
    final now = celsius;
    final crit = critical;
    return now != null && crit != null && now >= crit;
  }
}

/// The lowest, highest and mean temperature a disk read over
/// [truenasTemperatureDays], each null when the server gave none.
class TrueNasTemperatureRange {
  final double? min;
  final double? max;
  final double? avg;

  const TrueNasTemperatureRange({this.min, this.max, this.avg});
}

/// Orders disk names the way a person counts them: `sda` before `sdb`, and
/// `nvme0n1` before `nvme10n1` (a run of digits compares as a number, not as
/// text). Equal names compare as zero.
int compareDiskNames(String a, String b) {
  final pattern = RegExp(r'\d+|\D+');
  final left = pattern.allMatches(a).map((m) => m.group(0)!).toList();
  final right = pattern.allMatches(b).map((m) => m.group(0)!).toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i];
    final y = right[i];
    final xNum = int.tryParse(x);
    final yNum = int.tryParse(y);
    final order = xNum != null && yNum != null
        ? xNum.compareTo(yNum)
        : x.compareTo(y);
    if (order != 0) return order;
  }
  return left.length.compareTo(right.length);
}
