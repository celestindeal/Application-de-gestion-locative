import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../prospection/prospection_providers.dart';
import '../societes/models/company.dart';
import '../societes/societes_providers.dart';
import 'models/loan.dart';
import 'models/loan_operation.dart';

final loanRepositoryProvider = typedRepository(loanType);
final loanOperationRepositoryProvider = typedRepository(loanOperationType);

/// Échéances et déblocages réels, du plus ancien au plus récent.
final loanOperationsProvider = StreamProvider<List<LoanOperation>>(
  (ref) => ref
      .watch(loanOperationRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => a.date.compareTo(b.date))),
);

/// Emprunts, du plus récent au plus ancien.
final loansProvider = StreamProvider<List<Loan>>(
  (ref) => ref
      .watch(loanRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.startDate.compareTo(a.startDate))),
);

/// Emprunts de la société choisie dans la navigation (nom propre : sans
/// société ou rattachés au nom propre), sans ceux des projets abandonnés.
final scopedLoansProvider = Provider<AsyncValue<List<Loan>>>((ref) {
  final scope = ref.watch(scopeProvider);
  final abandoned = ref.watch(abandonedBuildingIdsProvider);
  return ref
      .watch(loansProvider)
      .whenData(
        (l) => l
            .where(
              (x) =>
                  !abandoned.contains(x.buildingId) &&
                  (scope == null ||
                      x.companyId == scope ||
                      (x.companyId == null && scope == Company.personalId)),
            )
            .toList(),
      );
});

final loanProvider = Provider.family<Loan?, String>(
  (ref, id) => (ref.watch(loansProvider).value ?? const <Loan>[])
      .where((l) => l.id == id)
      .firstOrNull,
);

final loansOfBuildingProvider = Provider.family<List<Loan>, String>(
  (ref, id) => (ref.watch(loansProvider).value ?? const <Loan>[])
      .where((l) => l.buildingId == id)
      .toList(),
);
