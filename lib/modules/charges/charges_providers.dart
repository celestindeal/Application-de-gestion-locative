import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../depenses/depenses_providers.dart';
import '../depenses/logic/expense_views.dart';
import '../financement/financement_providers.dart';
import '../location/location_providers.dart';
import '../location/models/lease.dart';
import '../location/models/rent_payment.dart';
import '../patrimoine/cost_basis_providers.dart';
import '../patrimoine/models/property.dart';
import '../patrimoine/patrimoine_providers.dart';
import 'annual_analysis.dart';
import 'models/charge.dart';

final chargeRepositoryProvider = typedRepository(chargeType);

/// Anciennes charges (avant le module Dépenses), jamais modifiées.
final storedChargesProvider = StreamProvider<List<Charge>>(
  (ref) => ref.watch(chargeRepositoryProvider).watchAll(),
);

/// Charges payées, les plus récentes d'abord : lues dans les dépenses
/// (`chargesView`), pour les bilans et les dossiers.
final chargesProvider = Provider<AsyncValue<List<Charge>>>((ref) {
  final expenses = ref.watch(expensesProvider);
  final stored = ref.watch(storedChargesProvider);
  if (expenses.value == null) {
    return expenses.whenData((_) => const <Charge>[]);
  }
  return stored.whenData((l) => chargesView(expenses.value!, l));
});

final chargesOfBuildingProvider = Provider.family<List<Charge>, String>(
  (ref, id) => (ref.watch(chargesProvider).value ?? const <Charge>[])
      .where((c) => c.buildingId == id)
      .toList(),
);

/// Bilan annuel d'un immeuble : tous ses lots, toutes ses charges.
final buildingAnalysisProvider =
    Provider.family<AnnualAnalysis, ({String id, int year})>((ref, a) {
      final lotIds = ref
          .watch(lotsOfBuildingProvider(a.id))
          .map((l) => l.id)
          .toSet();
      final payments =
          ref.watch(paymentsProvider).value ?? const <RentPayment>[];
      final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
      return AnnualAnalysis.compute(
        year: a.year,
        payments: payments.where((p) => lotIds.contains(p.propertyId)),
        leases: leases.where((l) => lotIds.contains(l.propertyId)),
        charges: ref.watch(chargesOfBuildingProvider(a.id)),
        loans: ref.watch(loansOfBuildingProvider(a.id)),
        cost: ref.watch(buildingCostProvider(a.id)),
      );
    });

/// Bilan annuel d'un lot : ses loyers et charges propres, plus sa
/// quote-part des charges communes et des emprunts de l'immeuble.
final lotAnalysisProvider =
    Provider.family<AnnualAnalysis?, ({String id, int year})>((ref, a) {
      final all = ref.watch(propertiesProvider).value ?? const <Property>[];
      final lot = all.where((p) => p.id == a.id).firstOrNull;
      final lc = ref.watch(lotCostProvider(a.id));
      if (lot == null || lc == null) return null;
      final payments =
          ref.watch(paymentsProvider).value ?? const <RentPayment>[];
      final leases = ref.watch(leasesProvider).value ?? const <Lease>[];
      final buildingId = lot.buildingId;
      final charges = buildingId == null
          ? const <Charge>[]
          : ref.watch(chargesOfBuildingProvider(buildingId));
      return AnnualAnalysis.compute(
        year: a.year,
        payments: payments.where((p) => p.propertyId == lot.id),
        leases: leases.where((l) => l.propertyId == lot.id),
        charges: charges.where((c) => c.propertyId == lot.id),
        sharedCharges: charges.where((c) => c.propertyId == null),
        loans: buildingId == null
            ? const []
            : ref.watch(loansOfBuildingProvider(buildingId)),
        share: lc.share,
        cost: lc.cost,
      );
    });
