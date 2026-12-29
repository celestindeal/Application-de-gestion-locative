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

/// Étape d'une piste, ou « En attente ».
StatusText opportunityStatusText(Opportunity o) => o.isOnHold
    ? const StatusText('En attente', tone: AppTone.neutral)
    : StatusText(o.status.label, tone: opportunityTone(o.status));

/// Un cash-flow négatif se signale ; positif, il se lit en vert.
AppTone cashflowTone(int cents) => cents < 0 ? AppTone.bad : AppTone.ok;

/// Une simulation dans une liste : coût, rendements, cash-flow.
class SimulationRow extends StatelessWidget {
  const SimulationRow({
    super.key,
    required this.simulation,
    this.detail,
    this.first = false,
    this.chosen = false,
    this.menu,
  });
  final Simulation simulation;

  /// Piste de rattachement, si la liste en mélange plusieurs.
  final String? detail;
  final bool first;

  /// Scénario retenu pour le projet.
  final bool chosen;

  /// Actions sur la ligne.
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final r = simulation.result;
    final cf = r.monthlyCashflowAfterTax;
    return AppListRow(
      first: first,
      title: simulation.name,
      subtitle: [
        if (chosen) 'Retenu',
        ?detail,
        '${moneyShort(simulation.inputs.totalCostCents)} tout compris',
        'brut ${Pct.ratio(r.grossYield)}',
        'net ${Pct.ratio(r.netYield)}',
        'TRI ${Pct.ratio(r.irr)}',
      ].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AmountText(
            '${Money.format(cf)}/mois',
            style: context.text.titleSmall?.copyWith(
              color: cashflowTone(cf).color(context),
            ),
          ),
          ?menu,
        ],
      ),
      onTap: () => context.go('/prospection/simulations/${simulation.id}'),
    );
  }
}

/// Scénarios d'un projet : les ouvrir, retenir celui qui fait foi, décliner
/// une idée en variante.
class ScenarioList extends ConsumerWidget {
  const ScenarioList({super.key, required this.simulations, this.opportunity});
  final List<Simulation> simulations;
  final Opportunity? opportunity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = opportunity;
    return Column(
      children: [
        for (final (i, s) in simulations.indexed)
          SimulationRow(
            simulation: s,
            first: i == 0,
            chosen: s.id == o?.mainSimulationId,
            menu: AppMenuButton<String>(
              onSelected: (v) => switch (v) {
                'retenir' =>
                  ref
                      .read(opportunityRepositoryProvider)
                      .save(o!.copyWith(mainSimulationId: s.id)),
                _ => createVariant(context, ref, s),
              },
              items: [
                if (o != null && s.id != o.mainSimulationId)
                  AppMenuItem(
                    value: 'retenir',
                    icon: AppIcons.check,
                    label: 'Retenir ce scénario',
                  ),
                AppMenuItem(
                  value: 'variante',
                  icon: AppIcons.copy,
                  label: 'Créer une variante',
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Copie un scénario sous un autre nom (« Colocation », « 3 studios »…) et
/// l'ouvre.
Future<void> createVariant(
  BuildContext context,
  WidgetRef ref,
  Simulation from,
) async {
  final name = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Nouvelle variante'),
      content: SizedBox(
        width: AppSize.reading,
        child: AppTextField(
          controller: name,
          label: 'Idée à tester',
          hint: 'Ex. Meublé, colocation, division en trois studios',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Créer'),
        ),
      ],
    ),
  );
  final text = name.text.trim();
  name.dispose();
  if (ok != true) return;
  final copy = from.duplicate(
    id: const Uuid().v4(),
    name: text.isEmpty ? null : text,
  );
  await ref.read(simulationRepositoryProvider).save(copy);
  if (context.mounted) context.go('/prospection/simulations/${copy.id}');
}

/// Crée une simulation pré-remplie et l'ouvre : prix de la piste (offre,
/// sinon prix affiché), loyers actuels, chiffrage des travaux envisagés. Prêt
/// et fiscalité viennent de la dernière simulation du projet, sinon de la
/// dernière tout court : des pistes comparées le sont à conditions égales.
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
  final all = await ref.read(simulationRepositoryProvider).getAll()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  if (!context.mounted) return;
  final model =
      (all
                  .where(
                    (s) => buildingId != null && s.buildingId == buildingId,
                  )
                  .firstOrNull ??
              all.firstOrNull)
          ?.inputs ??
      const RentabilityInputs(regime: TaxRegime.sciIs);
  final sim = Simulation(
    id: const Uuid().v4(),
    name: o == null && building == null
        ? 'Simulation rapide'
        : 'Scénario ${o?.offerPriceCents != null ? 'offre' : 'prix affiché'}',
    opportunityId: o?.id,
    buildingId: buildingId,
    workProjectIds: works == 0
        ? const []
        : [
            for (final p in ref.read(projectsOfBuildingProvider(buildingId!)))
              p.id,
          ],
    inputs: RentabilityInputs(
      loanRatePct: model.loanRatePct,
      loanYears: model.loanYears,
      loanInsurancePct: model.loanInsurancePct,
      loanDeferral: model.loanDeferral,
      drawnSharePct: model.drawnSharePct,
      vacancyPct: model.vacancyPct,
      managementPct: model.managementPct,
      regime: model.regime,
      marginalTaxPct: model.marginalTaxPct,
      rentIndexPct: model.rentIndexPct,
      chargesIndexPct: model.chargesIndexPct,
      appreciationPct: model.appreciationPct,
      holdYears: model.holdYears,
      landSharePct: model.landSharePct,
      resaleFeesPct: model.resaleFeesPct,
      prepaymentPenaltyPct: model.prepaymentPenaltyPct,
      // En SCI à l'IS : revendre quand l'impôt commence.
      resaleAtFirstTax: true,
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
