import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/ui.dart';
import '../../../domain/finance/rentability.dart';
import '../../patrimoine/models/building.dart';
import '../../travaux/travaux_providers.dart';
import '../models/opportunity.dart';
import '../models/simulation.dart';
import '../prospection_providers.dart';

/// Couleur d'une étape de piste.
Color opportunityColor(OpportunityStatus s) => switch (s) {
  OpportunityStatus.repere => AppTokens.neutral,
  OpportunityStatus.visite => AppTokens.prospection,
  OpportunityStatus.analyse => AppTokens.prospection,
  OpportunityStatus.offre => AppTokens.acquisition,
  OpportunityStatus.compromis => AppTokens.acquisition,
  OpportunityStatus.acquis => AppTokens.location,
  OpportunityStatus.abandonne => const Color(0xFF9E9E9E),
};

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
