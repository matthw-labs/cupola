import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/proxmox/presentation/pve_provider.dart';
import 'package:cupola/features/proxmox/presentation/widgets/pve_page_parts.dart';

/// What one read of Proxmox says, with the wait and the failure around it. A
/// read that fails after one that did not keeps what it had, and says so.
class PveRead extends ConsumerWidget {
  const PveRead({
    super.key,
    required this.query,
    required this.consequence,
    required this.builder,
    this.waiting = 3,
    this.onFailure,
  });

  final PveQuery query;

  /// What is missing when it fails: `the disks are not shown`.
  final String consequence;
  final List<Widget> Function(BuildContext context, Object? body) builder;

  /// How many rows stand in while it is on its way.
  final int waiting;

  /// Says a failure in its own way, or null for the usual one. A read that
  /// fails because the thing is not set up is not a fault.
  final Widget? Function(Object error)? onFailure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(pveReadProvider(query));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (read.hasError)
          onFailure?.call(read.error!) ??
              PveFailure(
                error: read.error,
                consequence: read.hasValue
                    ? 'this is from the last read'
                    : consequence,
                onRetry: () => ref.invalidate(pveReadProvider(query)),
              ),
        if (read.hasValue)
          ...builder(context, read.value)
        else if (!read.hasError)
          ListRowsShimmer(count: waiting),
      ],
    );
  }
}
