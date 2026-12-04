import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../location/location_providers.dart';
import '../../location/models/lease.dart';
import '../../location/models/tenant.dart';
import '../models/building.dart';
import '../patrimoine_providers.dart';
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
    final cost = b.totalCostCents;
    final grossYield = cost == null || cost == 0 || stats.monthlyRentCents == 0
        ? null
        : stats.monthlyRentCents * 12 / cost;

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
              caption: cost == null
                  ? "Renseignez le prix d'achat"
                  : 'Loyers HC annuels / coût total',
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
              InfoRow(
                'Prix net vendeur',
                b.purchasePriceCents == null
                    ? ''
                    : Money.format(b.purchasePriceCents!),
              ),
              InfoRow(
                'Frais d\'acquisition',
                b.acquisitionCostsCents == null
                    ? ''
                    : Money.format(b.acquisitionCostsCents!),
              ),
              InfoRow('Coût total', cost == null ? '' : Money.format(cost)),
              InfoRow('Notes', b.notes),
            ],
          ),
        ),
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
    void add() => context.go('/patrimoine/${building.id}/lot/nouveau');

    if (lots.isEmpty) {
      return EmptyState(
        icon: Icons.door_front_door_outlined,
        title: 'Aucun lot',
        message:
            'Ajoutez les appartements, parkings ou locaux de cet immeuble.',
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
                      if (names.isNotEmpty) names,
                    ].join('\n'),
                  ),
                  isThreeLine: names.isNotEmpty,
                  trailing: active == null
                      ? const StatusChip('Vacant', color: AppTokens.travaux)
                      : Text(
                          '${Money.format(active.totalCents)}/mois',
                          style: theme.textTheme.labelLarge,
                        ),
                  onTap: () => context.go('/lots/${p.id}'),
                ),
              );
            },
          ),
      ],
    );
  }
}
