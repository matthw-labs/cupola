import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:cupola/core/app_animation.dart';
import 'package:cupola/core/app_spacing.dart';
import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/utils/byte_format.dart';
import 'package:cupola/core/utils/dot_separator.dart';
import 'package:cupola/core/utils/percent_format.dart';
import 'package:cupola/core/utils/unit_space.dart';
import 'package:cupola/core/widgets/page_title.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/connection_presentation.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/unraid/domain/models/unraid_models.dart';
import 'package:cupola/features/unraid/domain/unraid_alerts.dart';
import 'package:cupola/features/unraid/domain/unraid_array_words.dart';
import 'package:cupola/features/unraid/presentation/unraid_provider.dart';
import 'package:cupola/features/unraid/presentation/widgets/unraid_info_row.dart';

/// One array slot, opened from its row: what the array says about it, and the
/// drive's own facts from `Query.disk(id)`.
///
/// The two reads are different types, which is why the page holds both: an
/// `ArrayDisk` carries the slot's state, filesystem use and reported errors,
/// while the SMART verdict, the serial number and the interface live on the
/// `Disk` the slot's `id` points at. Neither is inferred from the other, and a
/// fact one of them did not send reads `—`.
///
/// It resolves from the id alone, so a deep link or a restored window draws
/// the same page as a tap on the row.
class UnraidDiskScreen extends ConsumerWidget {
  const UnraidDiskScreen({super.key, required this.diskId});

  final String diskId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isConfigured = ref
        .watch(currentSettingsProvider)
        .isServiceConfigured(ServiceKey.unraid);
    final array = ref.watch(unraidArrayProvider);
    final slot = array.value?.drives
        .where((disk) => disk.id == diskId)
        .firstOrNull;
    final title = slot == null ? 'Disk' : unraidSlotName(slot.name);

    return AmbientScaffold(
      accent: ServiceKey.unraid.accent,
      appBar: GlassAppBar.inPage(pageTitle: title),
      body: SafeArea(
        bottom: false,
        child: isConfigured
            ? _DiskBody(diskId: diskId, slot: slot, array: array)
            : NotConfiguredPlaceholder.forService(ServiceKey.unraid),
      ),
    );
  }
}

class _DiskBody extends ConsumerWidget {
  const _DiskBody({
    required this.diskId,
    required this.slot,
    required this.array,
  });

  final String diskId;
  final UnraidDisk? slot;
  final AsyncValue<UnraidArray> array;

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(unraidArrayProvider);
    ref.invalidate(unraidDiskProvider(diskId));
    await Future<void>.delayed(AppAnimation.durationMd);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drive = ref.watch(unraidDiskProvider(diskId));
    final disk = slot;

    return RefreshIndicator(
      onRefresh: () => _refresh(ref),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.l,
          AppSpacing.gutter,
          FloatingNavBarMetrics.getScrollViewBottomPadding(context),
        ),
        children: [
          PageTitle.flush(disk == null ? 'Disk' : unraidSlotName(disk.name)),
          if (array.hasError)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.l),
              child: InlineErrorRetry(
                message: sectionFailureMessage(
                  ServiceKey.unraid,
                  array.error!,
                  consequence: 'the slot is not shown',
                ),
                error: array.error!,
                service: ServiceKey.unraid,
                onRetry: () => ref.invalidate(unraidArrayProvider),
              ),
            ),
          if (disk == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.x2l),
              child: Text(
                array.isLoading
                    ? 'Reading the slot'
                    : 'This disk is not in the array.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else ...[
            if (_faultSentences(disk).isNotEmpty) ...[
              _FaultCard(disk: disk),
              const SizedBox(height: AppSpacing.l),
            ],
            const SectionHeader.flush(title: 'Slot', showChevron: false),
            const SizedBox(height: AppSpacing.m),
            AppCard.surfaceOutlined(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UnraidInfoRow(
                    label: 'Slot',
                    value: unraidSlotName(disk.name),
                  ),
                  UnraidInfoRow(
                    label: 'State',
                    value: disk.status.isEmpty
                        ? null
                        : unraidDiskStatusWords(disk.status),
                  ),
                  UnraidInfoRow(
                    label: 'Size',
                    value: disk.sizeKilobytes == null
                        ? null
                        : formatBytes(disk.sizeKilobytes! * 1024),
                  ),
                  UnraidInfoRow(
                    label: 'Device',
                    value: disk.device.isEmpty ? null : disk.device,
                    machine: true,
                  ),
                  UnraidInfoRow(label: 'Used', value: _filesystemWord(disk)),
                  UnraidInfoRow(
                    label: 'Free',
                    value: disk.fsFreeKilobytes == null
                        ? null
                        : formatBytes(disk.fsFreeKilobytes! * 1024),
                  ),
                  UnraidInfoRow(
                    label: 'Temperature',
                    value: disk.temp == null
                        ? (drive.value?.temperature == null
                              ? null
                              : withUnit(
                                  drive.value!.temperature!.toStringAsFixed(0),
                                  '°C',
                                ))
                        : withUnit('${disk.temp}', '°C'),
                    valueColor: disk.warm
                        ? statusToneColor(
                            Theme.of(context).colorScheme,
                            StatusTone.warning,
                          )
                        : null,
                  ),
                  UnraidInfoRow(
                    label: 'Reported errors',
                    value: disk.numErrors == null ? null : '${disk.numErrors}',
                    valueColor: disk.hasErrors
                        ? statusToneColor(
                            Theme.of(context).colorScheme,
                            StatusTone.warning,
                          )
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.gutter),
            const SectionHeader.flush(title: 'Drive', showChevron: false),
            const SizedBox(height: AppSpacing.m),
            AppCard.surfaceOutlined(
              child: drive.when(
                data: (physical) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    UnraidInfoRow(
                      label: 'Model',
                      value: physical.name.isEmpty ? null : physical.name,
                    ),
                    UnraidInfoRow(
                      label: 'Vendor',
                      value: physical.vendor.isEmpty ? null : physical.vendor,
                    ),
                    UnraidInfoRow(
                      label: 'Serial',
                      value: physical.serial.isEmpty ? null : physical.serial,
                      machine: true,
                    ),
                    UnraidInfoRow(
                      label: 'Type',
                      value: _driveTypeWord(physical),
                    ),
                    UnraidInfoRow(
                      label: 'SMART',
                      value: unraidSmartWord(physical.smartStatus),
                    ),
                    UnraidInfoRow(
                      label: 'Spinning',
                      value: switch (physical.isSpinning) {
                        true => 'Yes',
                        false => 'No',
                        null => null,
                      },
                    ),
                  ],
                ),
                loading: () => const ListRowsShimmer(count: 3),
                error: (error, _) => InlineErrorRetry(
                  message: sectionFailureMessage(
                    ServiceKey.unraid,
                    error,
                    consequence: 'the drive is not shown',
                  ),
                  error: error,
                  service: ServiceKey.unraid,
                  onRetry: () => ref.invalidate(unraidDiskProvider(diskId)),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// `62% · 1.2 TB of 1.8 TB`, or null when the slot reported no filesystem
  /// (a parity drive) or no figures this page could divide.
  static String? _filesystemWord(UnraidDisk disk) {
    final used = disk.fsUsedKilobytes;
    final total = disk.fsSizeKilobytes;
    final fraction = disk.fsUsedFraction;
    if (used == null || total == null || fraction == null) return null;
    return [
      formatPercent(fraction * 100),
      '${formatBytes(used * 1024)} of ${formatBytes(total * 1024)}',
    ].join(dotSeparator);
  }

  /// `HDD · SATA`: the kind of drive and the bus it is on, each dropped when
  /// the server did not name it.
  static String? _driveTypeWord(UnraidPhysicalDisk disk) {
    final parts = [
      if (disk.type.isNotEmpty) disk.type,
      if (disk.interfaceType.isNotEmpty && disk.interfaceType != 'UNKNOWN')
        disk.interfaceType,
    ];
    return parts.isEmpty ? null : parts.join(dotSeparator);
  }
}

/// The sentences an amber opening card carries: the array's flag, the errors
/// the drive reported, and a temperature over the warning threshold.
List<String> _faultSentences(UnraidDisk disk) => [
  if (disk.flagged)
    'The array has flagged this slot: '
        '${unraidDiskStatusWords(disk.status).toLowerCase()}.',
  if (disk.hasErrors)
    'The drive has reported ${disk.numErrors} unrecoverable '
        '${disk.numErrors == 1 ? 'error' : 'errors'}.',
  if (disk.warm)
    'It is at ${withUnit('${disk.temp}', '°C')}, at or above the '
        '${withUnit('${UnraidDisk.warmThresholdCelsius}', '°C')} warning '
        'threshold.',
];

/// The errors and a flag as one amber card, drawn like TrueNAS's disk fault
/// card: the glyph in the tone, the sentences in ink.
class _FaultCard extends StatelessWidget {
  const _FaultCard({required this.disk});

  final UnraidDisk disk;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amber = statusToneColor(
      theme.colorScheme,
      StatusTone.warning,
      surface: theme.colorScheme.surface,
    );
    return AppCard.surfaceOutlined(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Symbols.warning_amber_rounded,
            size: DesignTokens.sizeIcon,
            color: amber,
          ),
          const SizedBox(width: AppSpacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, sentence) in _faultSentences(
                  disk,
                ).indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.xs),
                  Text(sentence, style: theme.textTheme.bodyMedium),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
