import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../charges/ui/annual_analysis_card.dart';
import '../../location/location_providers.dart';
import '../../location/models/lease.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/cost_basis_providers.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../patrimoine/ui/cost_breakdown_card.dart';
import '../../patrimoine/ui/building_style.dart';
import '../project_service.dart';
import '../prospection_providers.dart';
import 'prospection_actions.dart';

/// Onglet « Rentabilité » de la fiche immeuble : prévisionnel (simulations)
/// comparé au réel (baux en cours, prix d'achat).
class BuildingRentabilityTab extends ConsumerWidget {
  const BuildingRentabilityTab({super.key, required this.building});
  final Building building;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = building;
    final sims = ref.watch(simulationsOfBuildingProvider(b.id));
    final lots = ref.watch(lotsOfBuildingProvider(b.id));
    final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
    final stats = OccupancyStats(lots, leases);
    final basis = ref.watch(buildingCostProvider(b.id));
    final cost = basis.totalCents == 0 ? null : basis.totalCents;
    final realYield = basis.grossYield(stats.monthlyRentCents);
    final plan = sims.firstOrNull?.result;
    final theme = Theme.of(context);

    String delta(int real, int planned) {
      if (planned == 0) return '';
      final d = real - planned;
      return '${d >= 0 ? '+' : ''}${moneyShort(d)} vs prévu';
    }

    final simsCard = SectionCard(
      title: 'Simulations (prévisionnel)',
      trailing: TextButton.icon(
        onPressed: () => openNewSimulation(
          context,
          ref,
          building: b,
          opportunity: ref.read(opportunityOfBuildingProvider(b.id)),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Simuler'),
      ),
      padding: const EdgeInsets.only(bottom: 8),
      child: sims.isEmpty
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                b.isProject
                    ? 'Aucune simulation. Le budget des travaux envisagés est '
                          'repris dans chaque nouvelle simulation.'
                    : 'Aucune simulation rattachée. Celles du projet y restent '
                          'attachées après l\'achat.',
              ),
            )
          : Column(
              children: [
                for (final s in sims)
                  Builder(
                    builder: (context) {
                      final r = s.result;
                      final cf = r.monthlyCashflowAfterTax;
                      return ListTile(
                        leading: const Icon(Icons.calculate_outlined),
                        title: Text(s.name),
                        subtitle: Text(
                          'brut ${Pct.ratio(r.grossYield)} · '
                          'net ${Pct.ratio(r.netYield)} · '
                          'TRI ${Pct.ratio(r.irr)}',
                        ),
                        trailing: Text(
                          '${Money.format(cf)}/mois',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cf >= 0
                                ? AppTokens.location
                                : theme.colorScheme.error,
                          ),
                        ),
                        onTap: () =>
                            context.go('/prospection/simulations/${s.id}'),
                      );
                    },
                  ),
              ],
            ),
    );

    if (b.isProject) {
      // Avant l'achat, pas de réel : le prévisionnel du scénario principal.
      return ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        children: [
          if (plan != null)
            StatGrid(
              children: [
                StatCard(
                  label: 'Coût total prévu',
                  value: moneyShort(plan.inputs.totalCostCents),
                  icon: Icons.account_balance_wallet_outlined,
                  caption:
                      'dont ${moneyShort(plan.inputs.worksCents)} de travaux',
                ),
                StatCard(
                  label: 'Rendement brut prévu',
                  value: Pct.ratio(plan.grossYield),
                  icon: Icons.percent,
                  color: AppTokens.acquisition,
                  caption: 'Net ${Pct.ratio(plan.netYield)}',
                ),
                StatCard(
                  label: 'Cash-flow prévu',
                  value: '${moneyShort(plan.monthlyCashflowAfterTax)}/mois',
                  icon: Icons.trending_up,
                  color: AppTokens.location,
                  caption: 'Après impôt, an 1',
                ),
                StatCard(
                  label: 'TRI',
                  value: Pct.ratio(plan.irr),
                  icon: Icons.show_chart,
                  caption: '« ${sims.first.name} »',
                ),
              ],
            ),
          if (plan != null) const SizedBox(height: 12),
          simsCard,
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        StatGrid(
          children: [
            StatCard(
              label: 'Loyers réels',
              value: '${moneyShort(stats.monthlyRentCents)}/mois',
              icon: Icons.payments_outlined,
              color: AppTokens.location,
              caption: plan == null
                  ? '${stats.occupied}/${stats.lotCount} lots loués'
                  : delta(stats.monthlyRentCents, plan.inputs.monthlyRentCents),
            ),
            StatCard(
              label: 'Rendement brut réel',
              value: Pct.ratio(realYield),
              icon: Icons.percent,
              color: AppTokens.location,
              caption: plan == null
                  ? 'Sur le coût de revient'
                  : 'Prévu ${Pct.ratio(plan.grossYield)}',
            ),
            StatCard(
              label: 'Coût de revient réel',
              value: cost == null ? '—' : moneyShort(cost),
              icon: Icons.account_balance_wallet_outlined,
              caption: plan == null || cost == null
                  ? 'Achat, frais et travaux'
                  : delta(cost, plan.inputs.totalCostCents),
            ),
            StatCard(
              label: 'Cash-flow prévu',
              value: plan == null
                  ? '—'
                  : '${moneyShort(plan.monthlyCashflowAfterTax)}/mois',
              icon: Icons.trending_up,
              color: AppTokens.acquisition,
              caption: plan == null ? 'Aucune simulation' : 'Après impôt, an 1',
            ),
          ],
        ),
        const SizedBox(height: 12),
        CostBreakdownCard(
          cost: basis,
          note: plan == null
              ? null
              : 'Prévu dans « ${sims.first.name} » : '
                    '${moneyShort(plan.inputs.totalCostCents)} dont '
                    '${moneyShort(plan.inputs.worksCents)} de travaux.',
        ),
        AnnualAnalysisCard.building(buildingId: b.id),
        simsCard,
      ],
    );
  }
}
