import 'package:flutter/material.dart' hide Simulation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/ui.dart';
import '../../../domain/finance/rentability.dart';
import '../../acquisition/ui/acquisition_actions.dart';
import '../../patrimoine/models/building.dart';
import '../../patrimoine/patrimoine_providers.dart';
import '../../societes/models/company.dart';
import '../../societes/societes_providers.dart';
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

/// Crée une simulation pré-remplie et l'ouvre.
Future<void> openNewSimulation(
  BuildContext context,
  WidgetRef ref, {
  Opportunity? opportunity,
  Building? building,
}) async {
  final o = opportunity;
  final sim = Simulation(
    id: const Uuid().v4(),
    name: o == null && building == null
        ? 'Simulation rapide'
        : 'Scénario ${o?.offerPriceCents != null ? 'offre' : 'prix affiché'}',
    opportunityId: o?.id,
    buildingId: building?.id,
    inputs: RentabilityInputs(
      priceCents:
          o?.offerPriceCents ??
          o?.askingPriceCents ??
          building?.purchasePriceCents ??
          0,
      notaryFeesCents: building?.acquisitionCostsCents,
      monthlyRentCents: o?.currentRentCents ?? 0,
    ),
  );
  await ref.read(simulationRepositoryProvider).save(sim);
  if (context.mounted) context.go('/prospection/simulations/${sim.id}');
}

/// « On l'achète » : crée l'immeuble (étape Acquisition) à partir de la
/// piste, y rattache les simulations, et passe la piste en « Compromis ».
Future<void> convertToBuilding(
  BuildContext context,
  WidgetRef ref,
  Opportunity o,
) async {
  final companies = await ref.read(companyRepositoryProvider).getAll();
  if (!context.mounted) return;
  String? companyId = ref.read(scopeProvider) ?? companies.firstOrNull?.id;
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (dialog, setState) => AlertDialog(
        title: const Text("Lancer l'acquisition"),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Un immeuble « ${o.title} » est créé à l\'étape Acquisition, '
                'avec les simulations de la piste comme prévisionnel.',
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: companyId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Société acquéreuse',
                  border: OutlineInputBorder(),
                ),
                items: [
                  if (companies.isEmpty)
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Nom propre'),
                    ),
                  for (final c in companies)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => setState(() => companyId = v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text("Créer l'immeuble"),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  if (companyId == null) {
    companyId = Company.personalId;
    await ref
        .read(companyRepositoryProvider)
        .save(
          Company(
            id: Company.personalId,
            name: 'Nom propre',
            kind: CompanyKind.personal,
          ),
        );
  }
  final building = Building(
    id: const Uuid().v4(),
    name: o.title,
    companyId: companyId!,
    status: BuildingStatus.acquisition,
    address: o.address,
    postalCode: o.postalCode,
    city: o.city,
    purchasePriceCents: o.offerPriceCents ?? o.askingPriceCents,
    notes: [
      if (o.url.isNotEmpty) 'Annonce : ${o.url}',
      o.notes,
    ].where((s) => s.isNotEmpty).join('\n'),
  );
  await ref.read(buildingRepositoryProvider).save(building);
  final sims = ref.read(simulationsOfOpportunityProvider(o.id));
  for (final s in sims) {
    await ref
        .read(simulationRepositoryProvider)
        .save(s.copyWith(buildingId: building.id));
  }
  await ref
      .read(opportunityRepositoryProvider)
      .save(
        o.copyWith(
          buildingId: building.id,
          status: o.status.index < OpportunityStatus.compromis.index
              ? OpportunityStatus.compromis
              : null,
        ),
      );
  await startAcquisition(ref, building);
  if (!context.mounted) return;
  showMessage(context, "Immeuble créé : suivez l'achat étape par étape");
  context.go('/patrimoine/${building.id}?onglet=achat');
}
