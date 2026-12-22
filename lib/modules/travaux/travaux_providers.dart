import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../depenses/depenses_providers.dart';
import '../depenses/logic/expense_views.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/patrimoine_providers.dart';
import 'models/work_expense.dart';
import 'models/work_project.dart';
import 'models/work_task.dart';

final workProjectRepositoryProvider = typedRepository(workProjectType);
final workTaskRepositoryProvider = typedRepository(workTaskType);
final workExpenseRepositoryProvider = typedRepository(workExpenseType);

final workProjectsProvider = StreamProvider<List<WorkProject>>(
  (ref) => ref
      .watch(workProjectRepositoryProvider)
      .watchAll()
      .map((l) => l..sort((a, b) => b.createdAt.compareTo(a.createdAt))),
);

/// Tâches, dans l'ordre du planning (début, puis création).
final workTasksProvider = StreamProvider<List<WorkTask>>(
  (ref) => ref
      .watch(workTaskRepositoryProvider)
      .watchAll()
      .map(
        (l) => l
          ..sort((a, b) {
            final s = (a.startDate ?? DateTime(9999)).compareTo(
              b.startDate ?? DateTime(9999),
            );
            return s != 0 ? s : a.createdAt.compareTo(b.createdAt);
          }),
      ),
);

/// Devis enregistrés, et anciennes factures (avant le module Dépenses).
final storedWorkExpensesProvider = StreamProvider<List<WorkExpense>>(
  (ref) => ref.watch(workExpenseRepositoryProvider).watchAll(),
);

/// Devis et factures des chantiers. Les factures sont des dépenses
/// (`workExpensesView`) : les modifier passe par le module Dépenses.
final workExpensesProvider = Provider<AsyncValue<List<WorkExpense>>>((ref) {
  final expenses = ref.watch(expensesProvider);
  final stored = ref.watch(storedWorkExpensesProvider);
  if (expenses.value == null) {
    return expenses.whenData((_) => const <WorkExpense>[]);
  }
  return stored.whenData((l) => workExpensesView(expenses.value!, l));
});

/// Chantiers des immeubles du périmètre (société choisie).
final scopedWorkProjectsProvider = Provider<AsyncValue<List<WorkProject>>>((
  ref,
) {
  final buildings = ref.watch(scopedBuildingsProvider).value;
  final ids = buildings?.map((b) => b.id).toSet();
  return ref
      .watch(workProjectsProvider)
      .whenData(
        (l) => ids == null
            ? l
            : l.where((p) => ids.contains(p.buildingId)).toList(),
      );
});

final workProjectProvider = Provider.family<WorkProject?, String>(
  (ref, id) => (ref.watch(workProjectsProvider).value ?? const <WorkProject>[])
      .where((p) => p.id == id)
      .firstOrNull,
);

final projectsOfBuildingProvider = Provider.family<List<WorkProject>, String>(
  (ref, id) => (ref.watch(workProjectsProvider).value ?? const <WorkProject>[])
      .where((p) => p.buildingId == id)
      .toList(),
);

final tasksOfProjectProvider = Provider.family<List<WorkTask>, String>(
  (ref, id) => (ref.watch(workTasksProvider).value ?? const <WorkTask>[])
      .where((t) => t.projectId == id)
      .toList(),
);

final expensesOfProjectProvider = Provider.family<List<WorkExpense>, String>(
  (ref, id) => (ref.watch(workExpensesProvider).value ?? const <WorkExpense>[])
      .where((e) => e.projectId == id)
      .toList(),
);

/// Budget d'un chantier (prévu : budget du chantier, sinon somme des
/// budgets des tâches).
final projectBudgetProvider = Provider.family<WorkBudget, String>((ref, id) {
  final p = ref.watch(workProjectProvider(id));
  final tasks = ref.watch(tasksOfProjectProvider(id));
  final planned =
      p?.budgetCents ?? tasks.fold<int>(0, (s, t) => s + (t.budgetCents ?? 0));
  return WorkBudget(
    plannedCents: planned,
    expenses: ref.watch(expensesOfProjectProvider(id)),
  );
});

/// Avancement moyen des tâches (0 à 1), null sans tâche.
final projectProgressProvider = Provider.family<double?, String>((ref, id) {
  final tasks = ref.watch(tasksOfProjectProvider(id));
  if (tasks.isEmpty) return null;
  return tasks.fold<int>(0, (s, t) => s + t.progress) / (tasks.length * 100);
});

/// Immeuble d'un chantier (pour l'affichage).
final buildingOfProjectProvider = Provider.family<Building?, String>((ref, id) {
  final p = ref.watch(workProjectProvider(id));
  return p == null ? null : ref.watch(buildingProvider(p.buildingId));
});

/// Budget cumulé des chantiers d'un immeuble : prévu, devis acceptés
/// (engagé), devis en attente. Sert aux travaux envisagés d'un projet.
typedef WorksSummary = ({
  int count,
  int plannedCents,
  int committedCents,
  int pendingQuotesCents,
});

final buildingWorksSummaryProvider = Provider.family<WorksSummary, String>((
  ref,
  id,
) {
  var planned = 0, committed = 0, pending = 0;
  final projects = ref.watch(projectsOfBuildingProvider(id));
  for (final p in projects) {
    final b = ref.watch(projectBudgetProvider(p.id));
    planned += b.plannedCents;
    committed += b.committedCents;
    pending += b.pendingQuotesCents;
  }
  return (
    count: projects.length,
    plannedCents: planned,
    committedCents: committed,
    pendingQuotesCents: pending,
  );
});
