import 'package:cupola/core/utils/dynamic_map_utils.dart';

/// System overview from `system.info`.
class TrueNasSystemInfo {
  final String? version;
  final String? hostname;
  final int? uptimeSeconds;
  final int? cores;
  final int? physmemBytes;
  final double? loadAvg1m;
  final String? model;

  const TrueNasSystemInfo({
    this.version,
    this.hostname,
    this.uptimeSeconds,
    this.cores,
    this.physmemBytes,
    this.loadAvg1m,
    this.model,
  });

  factory TrueNasSystemInfo.fromJson(Map<String, dynamic> json) {
    final loadavg = json['loadavg'];
    double? load1;
    if (loadavg is List && loadavg.isNotEmpty) load1 = doubleOrNull(loadavg[0]);
    return TrueNasSystemInfo(
      version: stringOrNull(json['version']),
      hostname: stringOrNull(json['hostname']),
      uptimeSeconds: doubleOrNull(json['uptime_seconds'])?.round(),
      cores: intOrNull(json['cores']),
      physmemBytes: intOrNull(json['physmem']),
      loadAvg1m: load1,
      model: stringOrNull(json['model']),
    );
  }
}
