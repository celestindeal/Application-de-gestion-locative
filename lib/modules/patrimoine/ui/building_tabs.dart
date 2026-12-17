import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../location/letting.dart';
import '../../location/location_providers.dart';
import '../../location/models/lease.dart';
import '../../location/models/tenant.dart';
import '../models/building.dart';
import '../cost_basis_providers.dart';
import '../patrimoine_providers.dart';
import 'cost_breakdown_card.dart';
import 'building_style.dart';

/// Onglet « Synthèse » : chiffres clés et informations de l'immeuble.
class BuildingOverviewTab extends ConsumerWidget {
  const BuildingOverviewTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = building;
    final lots = ref.watch(lotsOfBuildingProvider(b.id));
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final stats = OccupancyStats(lots, leases);
    final cost = ref.watch(buildingCostProvider(b.id));
    final grossYield = cost.grossYield(stats.monthlyRentCents);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        StatGrid(
          children: [
            StatCard(
              label: 'Lots',
              value: '${stats.lotCount}',
              icon: Icons.door_front_door_outlined,
              caption: '${stats.occupied} loués',
            ),
            StatCard(
              label: 'Occupation',
              value: stats.occupancyLabel,
              icon: Icons.pie_chart_outline,
              color: AppTokens.location,
              progress: stats.occupancy,
            ),
            StatCard(
              label: 'Loyers mensuels',
              value: Money.format(stats.monthlyTotalCents),
              icon: Icons.euro,
              caption: '${Money.format(stats.monthlyRentCents)} hors charges',
            ),
            StatCard(
              label: 'Rendement brut',
              value: grossYield == null
                  ? '—'
                  : '${(grossYield * 100).toStringAsFixed(1).replaceAll('.', ',')} %',
              icon: Icons.trending_up,
              color: AppTokens.acquisition,
              caption: cost.totalCents == 0
                  ? "Renseignez le prix d'achat"
                  : cost.worksCents > 0
                  ? 'Sur ${moneyShort(cost.totalCents)}, travaux compris'
                  : 'Sur ${moneyShort(cost.totalCents)} (achat + frais)',
            ),
          ],
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Informations',
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            children: [
              InfoRow('Étape', b.status.label),
              InfoRow('Adresse', b.fullAddress),
              InfoRow('Construction', b.constructionYear?.toString() ?? ''),
              InfoRow('Copropriété', b.coOwnership ? 'Oui' : 'Non'),
              InfoRow(
                "Date d'achat",
                b.purchaseDate == null ? '' : Dates.day(b.purchaseDate!),
              ),
              InfoRow('Notes', b.notes),
            ],
          ),
        ),
        CostBreakdownCard(cost: cost),
      ],
    );
  }
}

/// Onglet « Lots » : les lots de l'immeuble et leur occupation.
class BuildingLotsTab extends ConsumerWidget {
  const BuildingLotsTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lots = ref.watch(lotsOfBuildingProvider(building.id));
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final tenants = ref.watch(tenantsProvider).value ?? const <Tenant>[];
    final theme = Theme.of(context);
    final project = building.isProject;
    // Pendant un projet, les lots se modifient depuis la page du projet.
    final base = project
        ? '/prospection/projets/${building.id}/lot'
        : '/patrimoine/${building.id}/lot';
    void add() => context.go('$base/nouveau');

    if (lots.isEmpty) {
      return EmptyState(
        icon: Icons.door_front_door_outlined,
        title: 'Aucun lot',
        message: project
            ? 'Décrivez les lots du projet (type, surface, loyer visé) : '
                  'ils rejoindront le patrimoine à l’achat.'
            : 'Ajoutez les appartements, parkings ou locaux de cet immeuble.',
        action: FilledButton.icon(
          onPressed: add,
          icon: const Icon(Icons.add),
          label: const Text('Ajouter un lot'),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonalIcon(
            onPressed: add,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter un lot'),
          ),
        ),
        const SizedBox(height: 8),
        for (final p in lots)
          Builder(
            builder: (context) {
              final active = leases
                  .where((l) => l.propertyId == p.id && l.isActive)
                  .firstOrNull;
              final names = active == null
                  ? ''
                  : active.tenantIds
                        .map(
                          (id) => tenants
                              .where((t) => t.id == id)
                              .firstOrNull
                              ?.displayName,
                        )
                        .whereType<String>()
                        .join(', ');
              // Lot vide : depuis quand, et s'il est déjà reloué.
              final own = leases.where((l) => l.propertyId == p.id);
              final next = own.where((l) => l.isUpcoming).toList()
                ..sort((a, b) => a.startDate.compareTo(b.startDate));
              final ended = own.where((l) => l.isEnded).toList()
                ..sort((a, b) => b.endDate!.compareTo(a.endDate!));
              final vacancy = project || active != null
                  ? ''
                  : next.isNotEmpty
                  ? 'Reloué à partir du ${Dates.day(next.first.startDate)}'
                  : ended.isNotEmpty
                  ? 'Libéré le ${Dates.day(ended.first.endDate!)}'
                  : '';
              // Dédit reçu : départ dans le mois, sans bail signé pour la suite.
              final leaving =
                  active?.endDate != null &&
                      next.isEmpty &&
                      !active!.endDate!.isAfter(
                        endingSoonLimit(DateUtils.dateOnly(DateTime.now())),
                      )
                  ? ' · départ le ${Dates.day(active.endDate!)}'
                  : '';
              final second = names.isNotEmpty ? '$names$leaving' : vacancy;
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  leading: CircleAvatar(child: Icon(propertyIcon(p.type))),
                  title: Text(p.name),
                  subtitle: Text(
                    [
                      [
                        p.type.label,
                        surfaceLabel(p.surface),
                        if (p.furnished) 'meublé',
                      ].where((s) => s.isNotEmpty).join(' · '),
                      if (second.isNotEmpty) second,
                    ].join('\n'),
                  ),
                  isThreeLine: second.isNotEmpty,
                  trailing: project
                      ? const Icon(Icons.edit_outlined)
                      : active == null
                      ? const StatusChip('Vacant', color: AppTokens.travaux)
                      : Text(
                          '${Money.format(active.totalCents)}/mois',
                          style: theme.textTheme.labelLarge,
                        ),
                  onTap: () =>
                      context.go(project ? '$base/${p.id}' : '/lots/${p.id}'),
                ),
              );
            },
          ),
      ],
    );
  }
}
