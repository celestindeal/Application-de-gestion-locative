import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/finance/cost_basis.dart';
import '../acquisition/acquisition_providers.dart';
import '../acquisition/models/acquisition.dart';
import '../financement/financement_providers.dart';
import '../financement/models/loan.dart';
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import '../travaux/travaux_providers.dart';
import 'models/building.dart';
import 'models/property.dart';
import 'patrimoine_providers.dart';

/// Coût de revient d'un lot, avec la façon dont il a été établi.
class LotCost {
  const LotCost({
    required this.cost,
    required this.share,
    required this.bySurface,
    required this.ownPurchase,
  });

  final CostBasis cost;

  /// Quote-part du lot dans les coûts communs de l'immeuble (0 à 1).
  final double share;

  /// Répartition au prorata des surfaces (sinon à parts égales).
  final bool bySurface;

  /// Prix d'achat propre au lot (sinon quote-part du prix de l'immeuble).
  final bool ownPurchase;
}

/// Travaux facturés et engagés d'un ensemble de chantiers.
CostBasis worksCost(
  Iterable<WorkProject> projects,
  List<WorkExpense> expenses,
) {
  var invoiced = 0, committed = 0;
  for (final p in projects) {
    final b = WorkBudget(
      expenses: expenses.where((e) => e.projectId == p.id).toList(),
    );
    invoiced += b.invoicedCents;
    committed += b.uninvoicedCommittedCents;
  }
  return CostBasis(worksCents: invoiced, worksCommittedCents: committed);
}

/// Coût d'achat (prix, frais, frais bancaires) d'un immeuble, hors travaux.
///
/// Prix : celui de l'immeuble, sinon celui du suivi d'achat, sinon la somme
/// des prix des lots (lots achetés séparément, anciens « biens »).
/// Frais : ceux de l'immeuble, sinon notaire + agence du suivi d'achat.
CostBasis purchaseCost({
  required Building building,
  required List<Property> lots,
  Acquisition? acquisition,
  List<Loan> loans = const [],
}) {
  final lotPrices = lots
      .map((l) => l.purchasePriceCents)
      .whereType<int>()
      .toList();
  final purchase =
      building.purchasePriceCents ??
      acquisition?.priceCents ??
      (lotPrices.isEmpty ? 0 : lotPrices.reduce((a, b) => a + b));
  final acqFees = acquisition == null
      ? null
      : (acquisition.agencyFeesCents ?? 0) + (acquisition.notaryFeesCents ?? 0);
  return CostBasis(
    purchaseCents: purchase,
    feesCents: building.acquisitionCostsCents ?? acqFees ?? 0,
    loanFeesCents: loans.fold(0, (s, l) => s + l.feesCents),
  );
}

/// Coût de revient d'un lot : son prix d'achat s'il en a un (sinon sa
/// quote-part du prix de l'immeuble), sa quote-part des frais et des travaux
/// communs, et les travaux qui le concernent seul.
LotCost lotCost({
  required Property lot,
  required List<Property> lots,
  required CostBasis buildingPurchase,
  required List<WorkProject> projects,
  required List<WorkExpense> expenses,
}) {
  final alloc = allocationShares({for (final l in lots) l.id: l.surface});
  final share = alloc.shares[lot.id] ?? 1.0;
  final common = worksCost(
    projects.where((p) => p.propertyId == null),
    expenses,
  );
  final own = worksCost(
    projects.where((p) => p.propertyId == lot.id),
    expenses,
  );
  var cost = (buildingPurchase + common).share(share) + own;
  final ownPrice = lot.purchasePriceCents;
  if (ownPrice != null) cost = cost.copyWith(purchaseCents: ownPrice);
  return LotCost(
    cost: cost,
    share: share,
    bySurface: alloc.bySurface,
    ownPurchase: ownPrice != null,
  );
}

/// Achat, frais et frais bancaires d'un immeuble (hors travaux).
final buildingPurchaseCostProvider = Provider.family<CostBasis, String>((
  ref,
  id,
) {
  final b = ref.watch(buildingProvider(id));
  if (b == null) return CostBasis.zero;
  return purchaseCost(
    building: b,
    lots: ref.watch(lotsOfBuildingProvider(id)),
    acquisition: ref.watch(acquisitionOfBuildingProvider(id)),
    loans: ref.watch(loansOfBuildingProvider(id)),
  );
});

/// Coût de revient réel d'un immeuble : achat + frais + travaux facturés
/// (tous ses chantiers) + frais bancaires.
final buildingCostProvider = Provider.family<CostBasis, String>((ref, id) {
  final expenses =
      ref.watch(workExpensesProvider).value ?? const <WorkExpense>[];
  return ref.watch(buildingPurchaseCostProvider(id)) +
      worksCost(ref.watch(projectsOfBuildingProvider(id)), expenses);
});

/// Coût de revient réel d'un lot (null si le lot est introuvable).
final lotCostProvider = Provider.family<LotCost?, String>((ref, id) {
  final all = ref.watch(propertiesProvider).value ?? const <Property>[];
  final lot = all.where((p) => p.id == id).firstOrNull;
  if (lot == null) return null;
  final expenses =
      ref.watch(workExpensesProvider).value ?? const <WorkExpense>[];
  final buildingId = lot.buildingId;
  if (buildingId == null) {
    return lotCost(
      lot: lot,
      lots: [lot],
      buildingPurchase: CostBasis.zero,
      projects: const [],
      expenses: expenses,
    );
  }
  return lotCost(
    lot: lot,
    lots: ref.watch(lotsOfBuildingProvider(buildingId)),
    buildingPurchase: ref.watch(buildingPurchaseCostProvider(buildingId)),
    projects: ref.watch(projectsOfBuildingProvider(buildingId)),
    expenses: expenses,
  );
});
