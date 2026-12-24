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
import '../logic/comparison.dart';
import '../models/search_mandate.dart';
import '../project_service.dart';
import '../prospection_providers.dart';
import 'compare_view.dart';
import 'project_analysis.dart';
import 'prospection_actions.dart';

/// Onglet « Rentabilité » de la fiche immeuble. Avant l'achat, l'analyse :
/// prix à ne pas dépasser, sensibilité, comparaison des scénarios. Ensuite, le
/// prévisionnel comparé au réel (baux en cours, prix d'achat).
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
    final o = ref.watch(opportunityOfBuildingProvider(b.id));
    String delta(int real, int planned) {
      if (planned == 0) return '';
      final d = real - planned;
      return '${d >= 0 ? '+' : ''}${moneyShort(d)} vs prévu';
    }

    final simulations = AppSection(
      title: b.isProject ? 'Scénarios' : 'Simulations (prévisionnel)',
      action: TextButton.icon(
        onPressed: () =>
            openNewSimulation(context, ref, building: b, opportunity: o),
        icon: const Icon(AppIcons.add),
        label: const Text('Simuler'),
      ),
      child: sims.isEmpty
          ? AppHint(
              b.isProject
                  ? 'Simulez une première idée : vous verrez le prix à ne pas '
                        'dépasser et ce qui pèse le plus. Le chiffrage des '
                        'travaux est repris automatiquement.'
                  : 'Aucune simulation rattachée. Celles du projet y restent '
                        'attachées après l\'achat.',
            )
          : ScenarioList(simulations: sims, opportunity: o),
    );

    if (b.isProject) {
      // Avant l'achat, pas de réel : l'analyse du scénario retenu (sinon le
      // dernier modifié).
      final main = sims.firstOrNull;
      final search =
          (ref.watch(searchesProvider).value ?? const <SearchMandate>[])
              .where((s) => s.id == o?.searchId)
              .firstOrNull;
      return PageContent(
        top: AppSpace.xl,
        spacing: context.sectionGap,
        children: [
          if (plan != null)
            MetricsLine([
              Metric(
                'Coût total prévu',
                moneyShort(plan.inputs.totalCostCents),
                caption:
                    'dont ${moneyShort(plan.inputs.worksCents)} de travaux',
              ),
              Metric(
                'Rendement brut prévu',
                Pct.ratio(plan.grossYield),
                caption: 'Net ${Pct.ratio(plan.netYield)}',
              ),
              Metric(
                'Cash-flow prévu',
                '${moneyShort(plan.monthlyCashflowAfterTax)}/mois',
                caption: 'Après impôt, an 1',
                tone: _alert(plan.monthlyCashflowAfterTax),
              ),
              Metric(
                'TRI',
                Pct.ratio(plan.irr),
                caption: '« ${sims.first.name} »',
              ),
            ]),
          if (main != null && StaleWorksNotice.applies(ref, main))
            StaleWorksNotice(simulation: main),
          simulations,
          if (sims.length > 1)
            AppSection(
              title: 'Comparer les scénarios',
              child: CompareTable(
                titles: [for (final s in sims) s.name],
                rows: compareScenarios(sims),
                onOpen: (i) =>
                    context.go('/prospection/simulations/${sims[i].id}'),
              ),
            ),
          if (main != null) ...[
            if (main.inputs.priceCents > 0)
              MaxPriceSection(simulation: main, search: search),
            WhatIfSection(simulation: main),
          ],
        ],
      );
    }

    return PageContent(
      top: AppSpace.xl,
      spacing: context.sectionGap,
      children: [
        MetricsLine([
          Metric(
            'Loyers réels',
            '${moneyShort(stats.monthlyRentCents)}/mois',
            caption: plan == null
                ? '${stats.occupied}/${stats.lotCount} lots loués'
                : delta(stats.monthlyRentCents, plan.inputs.monthlyRentCents),
          ),
          Metric(
            'Rendement brut réel',
            Pct.ratio(realYield),
            caption: plan == null
                ? 'Sur le coût de revient'
                : 'Prévu ${Pct.ratio(plan.grossYield)}',
          ),
          Metric(
            'Coût de revient réel',
            cost == null ? '—' : moneyShort(cost),
            caption: plan == null || cost == null
                ? 'Achat, frais et travaux'
                : delta(cost, plan.inputs.totalCostCents),
          ),
          Metric(
            'Cash-flow prévu',
            plan == null
                ? '—'
                : '${moneyShort(plan.monthlyCashflowAfterTax)}/mois',
            caption: plan == null ? 'Aucune simulation' : 'Après impôt, an 1',
            tone: plan == null
                ? AppTone.neutral
                : _alert(plan.monthlyCashflowAfterTax),
          ),
        ]),
        SideBySide(
          left: [AnnualAnalysisCard.building(buildingId: b.id)],
          right: [
            CostBreakdownCard(
              cost: basis,
              note: plan == null
                  ? null
                  : 'Prévu dans « ${sims.first.name} » : '
                        '${moneyShort(plan.inputs.totalCostCents)} dont '
                        '${moneyShort(plan.inputs.worksCents)} de travaux.',
            ),
          ],
        ),
        simulations,
      ],
    );
  }

  /// Dans les chiffres clés, seul un cash-flow négatif prend une couleur.
  static AppTone _alert(int cents) => cents < 0 ? AppTone.bad : AppTone.neutral;
}
