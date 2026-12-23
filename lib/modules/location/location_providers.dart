import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../patrimoine/patrimoine_providers.dart';
import 'models/inspection.dart';
import 'models/lease.dart';
import 'models/rent_payment.dart';
import 'models/tenant.dart';

final tenantRepositoryProvider = typedRepository(tenantType);
final leaseRepositoryProvider = typedRepository(leaseType);
final paymentRepositoryProvider = typedRepository(paymentType);

final inspectionListRepositoryProvider = typedRepository(inspectionListType);
final inspectionRepositoryProvider = typedRepository(inspectionType);

/// Listes de contrôle des lots (id = lot).
final inspectionListsProvider = StreamProvider<List<InspectionList>>(
  (ref) => ref.watch(inspectionListRepositoryProvider).watchAll(),
);

/// États des lieux, le plus récent d'abord.
final inspectionsProvider = StreamProvider<List<Inspection>>(
  (ref) => ref
      .watch(inspectionRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.date.compareTo(a.date))),
);

final tenantsProvider = StreamProvider<List<Tenant>>(
  (ref) => ref
      .watch(tenantRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort(
            (a, b) => a.displayName.toLowerCase().compareTo(
              b.displayName.toLowerCase(),
            ),
          ),
      ),
);

final leasesProvider = StreamProvider<List<Lease>>(
  (ref) => ref
      .watch(leaseRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.startDate.compareTo(a.startDate))),
);

final paymentsProvider = StreamProvider<List<RentPayment>>(
  (ref) => ref
      .watch(paymentRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort((a, b) {
            final c = (b.year * 100 + b.month).compareTo(
              a.year * 100 + a.month,
            );
            return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
          }),
      ),
);

/// Baux des lots du périmètre (société sélectionnée).
final scopedLeasesProvider = Provider<AsyncValue<List<Lease>>>((ref) {
  final ids = ref.watch(scopedPropertyIdsProvider);
  return ref
      .watch(leasesProvider)
      .whenData(
        (l) => ids == null
            ? l
            : l.where((x) => ids.contains(x.propertyId)).toList(),
      );
});

/// Paiements des lots du périmètre.
final scopedPaymentsProvider = Provider<AsyncValue<List<RentPayment>>>((ref) {
  final ids = ref.watch(scopedPropertyIdsProvider);
  return ref
      .watch(paymentsProvider)
      .whenData(
        (l) => ids == null
            ? l
            : l.where((x) => ids.contains(x.propertyId)).toList(),
      );
});
