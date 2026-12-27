import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/ui/ui.dart';
import '../acquisition/acquisition_providers.dart';
import '../acquisition/models/acquisition.dart';
import '../location/letting.dart';
import '../location/location_providers.dart';
import '../location/models/lease.dart';
import '../location/models/rent_payment.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/models/property.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../patrimoine/ui/building_style.dart';
import '../prospection/prospection_providers.dart';
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import '../travaux/models/work_task.dart';
import '../travaux/travaux_providers.dart';
import 'logic/task_items.dart';
import 'taches_providers.dart';

/// Ce que l'application déduit de ses données : prochains jalons d'achat,
/// tâches de chantier en retard ou qui démarrent dans les [days] jours,
/// factures de travaux à payer.
final followUpProvider = Provider.autoDispose.family<List<TaskItem>, int>((
  ref,
  days,
) {
  // Immeubles du périmètre et projets en cours (jalons d'achat).
  final byId = {
    for (final b in [
      ...ref.watch(scopedBuildingsProvider).value ?? const <Building>[],
      ...ref.watch(projectBuildingsProvider),
    ])
      b.id: b,
  };
  final projectById = {
    for (final p
        in ref.watch(scopedWorkProjectsProvider).value ?? const <WorkProject>[])
      p.id: p,
  };
  final today = DateUtils.dateOnly(DateTime.now());
  final limit = DateUtils.addDaysToDate(today, days);

  return [
    for (final a
        in ref.watch(acquisitionsProvider).value ?? const <Acquisition>[])
      if ((byId[a.buildingId], a.nextStep) case (final b?, final next?))
        // Déjà au patrimoine : une étape sans date est un oubli de saisie, pas
        // une chose à faire.
        if ((b.isProject, a.expectedDate(next.kind))
            case (final project, final date) when project || date != null)
          TaskItem(
            icon: AppIcons.purchase,
            title: 'Prochaine étape : ${next.kind.label}',
            subtitle: b.name,
            domain: TaskDomain.prospection,
            route: buildingPath(b, tab: 'achat'),
            date: date,
            late: date != null && date.isBefore(today),
          ),
    for (final t in ref.watch(workTasksProvider).value ?? const <WorkTask>[])
      if (projectById[t.projectId] case final p?)
        if (p.status != WorkProjectStatus.termine && !t.done)
          if (t.isLateAt(today))
            TaskItem(
              icon: AppIcons.works,
              late: true,
              title: '${t.name} : en retard',
              subtitle: '${p.name} · ${t.progress} %',
              domain: TaskDomain.travaux,
              route: '/travaux/${p.id}',
              date: t.endDate,
            )
          else if (t.startDate != null &&
              !t.startDate!.isBefore(today) &&
              !t.startDate!.isAfter(limit))
            TaskItem(
              icon: AppIcons.works,
              title: '${t.name} : démarrage',
              subtitle: p.name,
              domain: TaskDomain.travaux,
              route: '/travaux/${p.id}',
              date: t.startDate,
            ),
    for (final e
        in ref.watch(workExpensesProvider).value ?? const <WorkExpense>[])
      if (projectById[e.projectId] case final p?)
        if (e.status == ExpenseStatus.aPayer)
          TaskItem(
            icon: AppIcons.invoice,
            late: e.dueDate != null && e.dueDate!.isBefore(today),
            title: 'Facture à payer : ${Money.format(e.amountCents)}',
            subtitle: '${e.label} · ${p.name}',
            domain: TaskDomain.travaux,
            route: '/travaux/${p.id}?onglet=devis',
            date: e.dueDate,
          ),
  ];
});

/// Loyers à encaisser (une ligne par mois) et lots à relouer.
final lettingTasksProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  final lots = {
    for (final p in ref.watch(propertiesProvider).value ?? const <Property>[])
      p.id: p,
  };
  final rents = lateRents(
    leases: ref.watch(scopedLeasesProvider).value ?? const <Lease>[],
    payments: ref.watch(scopedPaymentsProvider).value ?? const <RentPayment>[],
    today: DateTime.now(),
  );
  final months = <(int, int), List<LateRent>>{};
  for (final r in rents) {
    months.putIfAbsent((r.year, r.month), () => []).add(r);
  }
  return [
    for (final MapEntry(key: (year, month), value: list) in months.entries)
      TaskItem(
        icon: AppIcons.letting,
        late: true,
        title:
            '${list.length == 1 ? 'Loyer' : '${list.length} loyers'} à '
            'encaisser : '
            '${Money.format(list.fold(0, (s, r) => s + r.remainingCents))}',
        subtitle:
            '${Dates.monthYearCapitalized(year, month)} · ${{for (final r in list) lots[r.lease.propertyId]?.name ?? 'Lot'}.join(', ')}',
        domain: TaskDomain.location,
        route: '/location',
        date: list
            .map((r) => r.dueDate)
            .reduce((a, b) => a.isBefore(b) ? a : b),
      ),
    for (final i in ref.watch(lettingPrioritiesProvider))
      if (!i.relet)
        TaskItem(
          icon: AppIcons.lot,
          title: i.lot.name == i.building.name
              ? 'Relouer ${i.lot.name}'
              : 'Relouer ${i.lot.name} · ${i.building.name}',
          subtitle: i.need == LettingNeed.ending
              ? 'Le bail se termine'
              : i.endDate == null
              ? 'Vide, jamais loué'
              : 'Vide depuis le '
                    '${Dates.day(DateUtils.addDaysToDate(i.endDate!, 1))}',
          domain: TaskDomain.location,
          route: '/lots/${i.lot.id}',
          date: i.need == LettingNeed.ending ? i.endDate : null,
        ),
  ];
});

/// Tâches écrites par l'utilisateur et pas encore faites, dans le périmètre.
final ownTasksProvider = Provider.autoDispose<List<TaskItem>>((ref) {
  final place = ref.watch(notePlaceProvider);
  final now = DateTime.now();
  return [
    for (final n in ref.watch(scopedNotesProvider))
      if (n.isOpen)
        () {
          final p = place(n.target);
          return TaskItem(
            icon: AppIcons.todo,
            title: n.headline,
            subtitle: p.label,
            domain: p.domain,
            route: p.route ?? '/taches',
            date: n.dueDate,
            late: n.isLateAt(now),
            note: n,
          );
        }(),
  ];
});

/// Tout ce qui reste à faire, écrit ou déduit : l'onglet *À faire*.
final allTasksProvider = Provider.autoDispose<List<TaskItem>>(
  (ref) => [
    ...ref.watch(ownTasksProvider),
    ...ref.watch(lettingTasksProvider),
    ...ref.watch(followUpProvider(30)),
  ],
);
