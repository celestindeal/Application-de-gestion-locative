import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../../domain/finance/rentability.dart';
import '../../patrimoine/models/building.dart';
import '../../travaux/travaux_providers.dart';
import '../models/opportunity.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';

/// Sens d'une étape de piste.
AppTone opportunityTone(OpportunityStatus s) => switch (s) {
  OpportunityStatus.offre || OpportunityStatus.compromis => AppTone.warn,
  OpportunityStatus.acquis => AppTone.ok,
  _ => AppTone.neutral,
};

/// Un cash-flow négatif se signale ; positif, il se lit en vert.
AppTone cashflowTone(int cents) => cents < 0 ? AppTone.bad : AppTone.ok;

/// Une simulation dans une liste : coût, rendements, cash-flow.
class SimulationRow extends StatelessWidget {
  const SimulationRow({
    super.key,
    required this.simulation,
    this.detail,
    this.first = false,
  });
  final Simulation simulation;

  /// Piste de rattachement, si la liste en mélange plusieurs.
  final String? detail;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final r = simulation.result;
    final cf = r.monthlyCashflowAfterTax;
    return AppListRow(
      first: first,
      title: simulation.name,
      subtitle: [
        ?detail,
        '${moneyShort(simulation.inputs.totalCostCents)} tout compris',
        'brut ${Pct.ratio(r.grossYield)}',
        'net ${Pct.ratio(r.netYield)}',
        'TRI ${Pct.ratio(r.irr)}',
      ].join(' · '),
      trailing: AmountText(
        '${Money.format(cf)}/mois',
        style: context.text.titleSmall?.copyWith(
          color: cashflowTone(cf).color(context),
        ),
      ),
      onTap: () => context.go('/prospection/simulations/${simulation.id}'),
    );
  }
}

/// Crée une simulation pré-remplie et l'ouvre : prix de la piste (offre,
/// sinon prix affiché), loyers actuels, budget des travaux envisagés.
Future<void> openNewSimulation(
  BuildContext context,
  WidgetRef ref, {
  Opportunity? opportunity,
  Building? building,
}) async {
  final o = opportunity;
  final buildingId = building?.id ?? o?.buildingId;
  final works = buildingId == null
      ? 0
      : ref.read(buildingWorksSummaryProvider(buildingId)).plannedCents;
  final sim = Simulation(
    id: const Uuid().v4(),
    name: o == null && building == null
        ? 'Simulation rapide'
        : 'Scénario ${o?.offerPriceCents != null ? 'offre' : 'prix affiché'}',
    opportunityId: o?.id,
    buildingId: buildingId,
    inputs: RentabilityInputs(
      priceCents:
          o?.offerPriceCents ??
          o?.askingPriceCents ??
          building?.purchasePriceCents ??
          0,
      notaryFeesCents: building?.acquisitionCostsCents,
      worksCents: works,
      monthlyRentCents: o?.currentRentCents ?? 0,
    ),
  );
  await ref.read(simulationRepositoryProvider).save(sim);
  if (context.mounted) context.go('/prospection/simulations/${sim.id}');
}
