import 'package:flutter/material.dart' show DateUtils;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../annuaire/annuaire_providers.dart';
import '../charges/charges_providers.dart';
import '../comptabilite/comptabilite_providers.dart';
import '../comptabilite/logic/ledger_build.dart';
import '../comptabilite/models/journal_entry.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../societes/models/company.dart';
import '../societes/societes_providers.dart';
import '../travaux/travaux_providers.dart';
import 'expense_migration.dart';
import 'logic/duplicates.dart';
import 'logic/missing_charges.dart';
import 'logic/recurring_due.dart';
import 'models/expense.dart';
import 'models/receipt.dart';
import 'models/recurring_expense.dart';
import 'recurring_service.dart';

final expenseRepositoryProvider = typedRepository(expenseType);
final receiptRepositoryProvider = typedRepository(receiptType);
final recurringRepositoryProvider = typedRepository(recurringExpenseType);
final dismissalRepositoryProvider = typedRepository(checkDismissalType);

/// Dépenses, les plus récentes d'abord.
final expensesProvider = StreamProvider<List<Expense>>(
  (ref) => ref
      .watch(expenseRepositoryProvider)
      .watchAll()
      .map(
        (l) => l..sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate)),
      ),
);

final receiptsProvider = StreamProvider<Map<String, Receipt>>(
  (ref) => ref
      .watch(receiptRepositoryProvider)
      .watchAll()
      .map((l) => {for (final r in l) r.id: r}),
);

final recurringProvider = StreamProvider<List<RecurringExpense>>(
  (ref) => ref
      .watch(recurringRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => a.supplier.compareTo(b.supplier))),
);

final dismissalsProvider = StreamProvider<List<CheckDismissal>>(
  (ref) => ref.watch(dismissalRepositoryProvider).watchAll(),
);

/// Dépenses du périmètre : celles de la société choisie, ou d'un de ses
/// immeubles.
final scopedExpensesProvider = Provider<AsyncValue<List<Expense>>>((ref) {
  final scope = ref.watch(scopeProvider);
  final ids = {
    for (final b in ref.watch(scopedBuildingsProvider).value ?? const []) b.id,
  };
  return ref
      .watch(expensesProvider)
      .whenData(
        (l) => scope == null
            ? l
            : l
                  .where(
                    (e) =>
                        e.companyId == scope ||
                        e.lines.any((x) => ids.contains(x.buildingId)),
                  )
                  .toList(),
      );
});

final expensesOfBuildingProvider = Provider.family<List<Expense>, String>(
  (ref, id) => (ref.watch(expensesProvider).value ?? const <Expense>[])
      .where((e) => e.lines.any((l) => l.buildingId == id))
      .toList(),
);

final toCompleteProvider = Provider<List<Expense>>(
  (ref) => (ref.watch(scopedExpensesProvider).value ?? const <Expense>[])
      .where((e) => e.state == ExpenseState.aCompleter)
      .toList(),
);

/// Exercices clos : aucune dépense ne s'y ajoute sans avis.
bool Function(String, DateTime) _closedCheck(
  List<JournalEntry> entries,
  List<Company> companies,
) => (companyId, date) {
  final company = companies.where((c) => c.id == companyId).firstOrNull;
  if (company == null) return false;
  return closedYears(
    entries,
    companyId,
  ).contains(fiscalYearOf(date, company.fiscalYearEndMonth));
};

/// Échéances récurrentes passées qui attendent l'utilisateur : modèles à
/// confirmer, et automatiques retenues.
final dueRecurringProvider = Provider<List<DueRecurring>>((ref) {
  final scope = ref.watch(scopeProvider);
  final expenses = ref.watch(expensesProvider).value;
  final models = ref.watch(recurringProvider).value;
  final entries = ref.watch(validatedEntriesProvider).value;
  final companies = ref.watch(companiesProvider).value;
  if (expenses == null ||
      models == null ||
      entries == null ||
      companies == null) {
    return const [];
  }
  return dueOccurrences(
    models.where((m) => scope == null || m.companyId == scope),
    expenses,
    today: DateUtils.dateOnly(DateTime.now()),
    isClosed: _closedCheck(entries, companies),
  ).where((d) => !d.model.automatic || d.hold.isNotEmpty).toList();
});

final recurringServiceProvider = Provider<RecurringService>(
  (ref) => RecurringService(
    models: ref.watch(recurringRepositoryProvider),
    expenses: ref.watch(expenseRepositoryProvider),
    isClosed: () async => _closedCheck(
      await ref.read(entryRepositoryProvider).getAll(),
      await ref.read(companyRepositoryProvider).getAll(),
    ),
  ),
);

/// « Il manque peut-être », pour l'année en cours, hors alertes justifiées.
final missingChargesProvider = Provider<List<MissingCharge>>((ref) {
  final buildings = ref.watch(scopedBuildingsProvider).value;
  final expenses = ref.watch(expensesProvider).value;
  final dismissed = ref.watch(dismissalsProvider).value;
  if (buildings == null || expenses == null || dismissed == null) {
    return const [];
  }
  final hidden = {for (final d in dismissed) d.id};
  final today = DateUtils.dateOnly(DateTime.now());
  return [
    for (final m in findMissingCharges(
      year: today.year,
      today: today,
      expenses: expenses,
      buildings: [
        for (final b in buildings)
          (
            id: b.id,
            name: b.name,
            companyId: b.companyId,
            ownedSince: b.purchaseDate,
          ),
      ],
    ))
      if (!hidden.contains(m.id)) m,
  ];
});

/// Identifiant d'une paire de doublons, pour la justifier.
String duplicateId((Expense, Expense) pair) =>
    duplicateKey(pair.$1.id, pair.$2.id);

/// Doublons possibles pas encore écartés.
final duplicatesProvider = Provider<List<(Expense, Expense)>>((ref) {
  final expenses = ref.watch(scopedExpensesProvider).value;
  final dismissed = ref.watch(dismissalsProvider).value;
  if (expenses == null || dismissed == null) return const [];
  final hidden = {for (final d in dismissed) d.id};
  return duplicatePairs(
    expenses,
    receipts: ref.watch(receiptsProvider).value ?? const {},
  ).where((p) => !hidden.contains(duplicateId(p))).toList();
});

final expenseMigrationProvider = Provider<ExpenseMigration>(
  (ref) => ExpenseMigration(
    expenses: ref.watch(expenseRepositoryProvider),
    charges: ref.watch(chargeRepositoryProvider),
    workExpenses: ref.watch(workExpenseRepositoryProvider),
    workProjects: ref.watch(workProjectRepositoryProvider),
    buildings: ref.watch(buildingRepositoryProvider),
    contacts: ref.watch(contactRepositoryProvider),
  ),
);

/// Anciennes charges et factures de chantier pas encore reprises.
final legacyCountProvider = Provider<int>((ref) {
  final expenses = ref.watch(expensesProvider).value;
  final charges = ref.watch(storedChargesProvider).value;
  final works = ref.watch(storedWorkExpensesProvider).value;
  if (expenses == null || charges == null || works == null) return 0;
  final done = {for (final e in expenses) e.legacyId};
  return charges.where((c) => !done.contains(c.id)).length +
      works.where((w) => !w.isQuote && !done.contains(w.id)).length;
});
