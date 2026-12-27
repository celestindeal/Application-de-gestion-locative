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
import '../models/property.dart';
import '../cost_basis_providers.dart';
import '../patrimoine_providers.dart';
import 'cost_breakdown_card.dart';
import '../../taches/models/project_note.dart';
import '../../taches/ui/notes_section.dart';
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

    return PageContent(
      top: AppSpace.xl,
      spacing: context.sectionGap,
      children: [
        MetricsLine([
          Metric(
            'Lots',
            '${stats.lotCount}',
            caption: '${stats.occupied} loué${stats.occupied > 1 ? 's' : ''}',
          ),
          Metric('Occupation', stats.occupancyLabel),
          Metric(
            'Loyers mensuels',
            Money.format(stats.monthlyTotalCents),
            caption: '${Money.format(stats.monthlyRentCents)} hors charges',
          ),
          Metric(
            'Rendement brut',
            grossYield == null
                ? '—'
                : '${(grossYield * 100).toStringAsFixed(1).replaceAll('.', ',')} %',
            caption: cost.totalCents == 0
                ? "Renseignez le prix d'achat"
                : cost.worksCents > 0
                ? 'Sur ${moneyShort(cost.totalCents)}, travaux compris'
                : 'Sur ${moneyShort(cost.totalCents)} (achat + frais)',
          ),
        ]),
        SideBySide(
          left: [
            AppSection(
              title: 'Informations',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (b.status != BuildingStatus.vendu) ...[
                    AppSteps(lifecycleSteps, current: lifecycleIndex(b.status)),
                    const SizedBox(height: AppSpace.m),
                  ],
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
          ],
          right: [
            NotesSection(NoteTarget.building(b.id)),
            CostBreakdownCard(cost: cost),
          ],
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
    final project = building.isProject;
    // Pendant un projet, les lots se modifient depuis la page du projet.
    final base = project
        ? '/prospection/projets/${building.id}/lot'
        : '/patrimoine/${building.id}/lot';
    void add() => context.go('$base/nouveau');

    if (lots.isEmpty) {
      return EmptyState(
        icon: AppIcons.lot,
        title: 'Aucun lot',
        message: project
            ? 'Décrivez les lots du projet (type, surface, loyer visé) : '
                  'ils rejoindront le patrimoine à l’achat.'
            : 'Ajoutez les appartements, parkings ou locaux de cet immeuble.',
        action: FilledButton(
          onPressed: add,
          child: const Text('Ajouter un lot'),
        ),
      );
    }
    return PageContent(
      children: [
        AppSection(
          title: '${lots.length} lot${lots.length > 1 ? 's' : ''}',
          action: OutlinedButton.icon(
            onPressed: add,
            icon: const Icon(AppIcons.add),
            label: const Text('Ajouter un lot'),
          ),
          child: Column(
            children: [
              for (final (i, p) in lots.indexed)
                _LotRow(
                  lot: p,
                  first: i == 0,
                  project: project,
                  leases: leases.where((l) => l.propertyId == p.id).toList(),
                  tenants: tenants,
                  onTap: () =>
                      context.go(project ? '$base/${p.id}' : '/lots/${p.id}'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LotRow extends StatelessWidget {
  const _LotRow({
    required this.lot,
    required this.first,
    required this.project,
    required this.leases,
    required this.tenants,
    required this.onTap,
  });
  final Property lot;
  final bool first;
  final bool project;

  /// Baux de ce lot.
  final List<Lease> leases;
  final List<Tenant> tenants;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = leases.where((l) => l.isActive).firstOrNull;
    final names = active == null
        ? ''
        : active.tenantIds
              .map(
                (id) =>
                    tenants.where((t) => t.id == id).firstOrNull?.displayName,
              )
              .whereType<String>()
              .join(', ');
    // Lot vide : depuis quand, et s'il est déjà reloué.
    final next = leases.where((l) => l.isUpcoming).toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final ended = leases.where((l) => l.isEnded).toList()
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
    return AppListRow(
      first: first,
      icon: propertyIcon(lot.type),
      title: lot.name,
      subtitle: [
        [
          lot.type.label,
          surfaceLabel(lot.surface),
          if (lot.furnished) 'meublé',
        ].where((s) => s.isNotEmpty).join(' · '),
        if (second.isNotEmpty) second,
      ].join('\n'),
      trailing: project
          ? const Icon(AppIcons.chevron)
          : active == null
          ? const StatusText('Vacant', tone: AppTone.bad)
          : AmountStack(Money.format(active.totalCents), detail: 'par mois'),
      onTap: onTap,
    );
  }
}
