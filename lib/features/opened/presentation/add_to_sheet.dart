import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:cupola/core/generated/design_tokens.g.dart';
import 'package:cupola/core/status/lexicon.dart';
import 'package:cupola/core/widgets/widgets.dart';
import 'package:cupola/features/opened/domain/opened_item.dart';
import 'package:cupola/features/settings/data/settings_provider.dart';
import 'package:cupola/features/settings/domain/service_instance.dart';
import 'package:cupola/features/settings/domain/service_key.dart';
import 'package:cupola/features/settings/domain/settings_model.dart';

/// What the person answered an [AddToSheet] with.
sealed class AddToChoice {
  const AddToChoice();
}

/// Add it to this connection.
final class AddToConnection extends AddToChoice {
  const AddToConnection(this.connection);

  final ServiceInstance connection;
}

/// Set this client up: there is none to add it to yet.
final class AddToSetUp extends AddToChoice {
  const AddToSetUp(this.service);

  final ServiceKey service;
}

/// The connections that can add a download of [kind], in the order of
/// [DownloadKind.clients].
List<ServiceInstance> connectionsFor(
  DownloadKind kind,
  SettingsModel settings,
) => [
  for (final client in kind.clients) ...settings.configuredInstancesOf(client),
];

/// Where to add a download the system opened Cupola with: a row per
/// connection that can take it, as the manual import's picker draws them. When
/// there is none, a row per client that could, dimmed and leading to its
/// setup.
///
/// Public so the design catalog draws the body of the sheet
/// `OpenedItemHost` opens on the root navigator.
class AddToSheet extends ConsumerWidget {
  const AddToSheet({super.key, required this.kind});

  final DownloadKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(currentSettingsProvider);
    final connections = connectionsFor(kind, settings);
    void choose(AddToChoice choice) => Navigator.of(context).pop(choice);

    return SettingsGroupCard(
      children: [
        for (final connection in connections)
          SettingsCard.grouped(
            leading: Icon(connection.service.icon, size: DesignTokens.sizeIcon),
            title: connection.service.title,
            // Its name where there are two of its service, by the app's one
            // rule; nothing where there is nothing to tell apart.
            subtitle: settings.connectionName(connection.id),
            accentColor: connection.service.accent,
            semanticHint: 'opens the form to add it',
            onTap: () => choose(AddToConnection(connection)),
          ),
        if (connections.isEmpty)
          for (final client in kind.clients)
            Opacity(
              opacity: GatedAffordance.dimmedOpacity,
              child: SettingsCard.grouped(
                leading: Icon(client.icon, size: DesignTokens.sizeIcon),
                title: client.title,
                subtitle: StateWord.notSetUp.label,
                accentColor: client.accent,
                semanticHint: 'requires ${client.title}, opens its setup',
                onTap: () => choose(AddToSetUp(client)),
              ),
            ),
      ],
    );
  }
}
