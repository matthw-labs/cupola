/// The oldest Proxmox VE Cupola asks for, in the words the connection form
/// shows. 7 went out of support in July 2024 and names several of the routes
/// used here differently.
const String kPveMinVersion = '8';

/// A Proxmox VE release, `9.3.1`.
class PveVersion implements Comparable<PveVersion> {
  const PveVersion(this.major, this.minor, [this.patch = 0]);

  final int major;
  final int minor;
  final int patch;

  /// Reads `9.3.1`, `8.4` and `pve-manager/9.3.1/abc123`. Null for anything
  /// that is not a version: an unknown release is never treated as an old one.
  static PveVersion? parse(String? text) {
    final match = RegExp(r'(\d+)\.(\d+)(?:[.-](\d+))?').firstMatch(text ?? '');
    if (match == null) return null;
    return PveVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.tryParse(match.group(3) ?? '') ?? 0,
    );
  }

  bool atLeast(int major, [int minor = 0]) =>
      this.major > major || (this.major == major && this.minor >= minor);

  /// Whether Cupola's rooms are written for it.
  bool get isSupported => atLeast(int.parse(kPveMinVersion));

  @override
  int compareTo(PveVersion other) => switch (major.compareTo(other.major)) {
    0 => switch (minor.compareTo(other.minor)) {
      0 => patch.compareTo(other.patch),
      final by => by,
    },
    final by => by,
  };

  @override
  bool operator ==(Object other) =>
      other is PveVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}
