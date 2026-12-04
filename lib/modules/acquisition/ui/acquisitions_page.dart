import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../acquisition_providers.dart';
import '../models/acquisition.dart';
import 'acquisition_actions.dart';

/// Achats en cours (et terminés) des immeubles du périmètre.
class AcquisitionsPage extends ConsumerWidget {
  const AcquisitionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buildings = ref.watch(scopedBuildingsProvider);
    final acquisitions =
        ref.watch(acquisitionsProvider).value ?? const <Acquisition>[];
    return PageScaffold(
      title: 'Acquisitions',
      body: AsyncView(
        value: buildings,
        builder: (list) {
          final byId = {for (final b in list) b.id: b};
          final mine = acquisitions
              .where((a) => byId.containsKey(a.buildingId))
              .toList();
          final ongoing = mine.where((a) => !a.completed).toList()
            ..sort((x, y) => _nextDate(x).compareTo(_nextDate(y)));
          final done = mine.where((a) => a.completed).toList();
          final untracked = list
              .where(
                (b) =>
                    b.status == BuildingStatus.acquisition &&
                    !mine.any((a) => a.buildingId == b.id),
              )
              .toList();
          if (ongoing.isEmpty && done.isEmpty && untracked.isEmpty) {
            return EmptyState(
              icon: Icons.handshake_outlined,
              title: 'Aucun achat en cours',
              message:
                  "Depuis une piste, « On l'achète » crée l'immeuble et "
                  "démarre le suivi : compromis, prêt, acte…",
              action: FilledButton.icon(
                onPressed: () => context.go('/prospection'),
                icon: const Icon(Icons.travel_explore),
                label: const Text('Voir la prospection'),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
            children: [
              if (ongoing.isNotEmpty) const SectionTitle('En cours'),
              for (final a in ongoing)
                _AcquisitionTile(acquisition: a, building: byId[a.buildingId]!),
              for (final b in untracked)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  child: ListTile(
                    leading: const Icon(Icons.domain),
                    title: Text(b.name),
                    subtitle: const Text(
                      "Étape Acquisition, suivi non démarré",
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () async {
                        await startAcquisition(ref, b);
                        if (context.mounted) {
                          context.go('/patrimoine/${b.id}?onglet=achat');
                        }
                      },
                      child: const Text('Démarrer'),
                    ),
                  ),
                ),
              if (done.isNotEmpty) const SectionTitle('Terminées'),
              for (final a in done)
                _AcquisitionTile(acquisition: a, building: byId[a.buildingId]!),
            ],
          );
        },
      ),
    );
  }

  static DateTime _nextDate(Acquisition a) {
    final n = a.nextStep;
    return (n == null ? null : a.expectedDate(n.kind)) ?? DateTime(9999);
  }
}

class _AcquisitionTile extends StatelessWidget {
  const _AcquisitionTile({required this.acquisition, required this.building});
  final Acquisition acquisition;
  final Building building;

  @override
  Widget build(BuildContext context) {
    final a = acquisition;
    final next = a.nextStep;
    final date = next == null ? null : a.expectedDate(next.kind);
    final theme = Theme.of(context);
    final late =
        date != null && date.isBefore(DateUtils.dateOnly(DateTime.now()));
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(
          a.completed ? Icons.verified_outlined : Icons.handshake_outlined,
          color: a.completed ? AppTokens.location : AppTokens.acquisition,
        ),
        title: Text(building.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              a.completed
                  ? 'Acte signé le ${Dates.day(a.step(AcquisitionStepKind.acte).doneDate!)}'
                  : '${next!.kind.label}'
                        '${date == null ? '' : ' · ${Dates.day(date)} (${relativeDays(date)})'}',
              style: late ? TextStyle(color: theme.colorScheme.error) : null,
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: a.doneCount / a.steps.length,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
              color: AppTokens.acquisition,
            ),
          ],
        ),
        trailing: a.priceCents == null ? null : Text(moneyShort(a.priceCents!)),
        onTap: () => context.go('/patrimoine/${building.id}?onglet=achat'),
      ),
    );
  }
}
