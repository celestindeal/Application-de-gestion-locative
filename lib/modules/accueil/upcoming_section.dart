import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/format.dart';
import '../../core/ui/ui.dart';
import '../acquisition/acquisition_providers.dart';
import '../acquisition/models/acquisition.dart';
import '../acquisition/ui/acquisition_actions.dart';
import '../patrimoine/models/building.dart';
import '../patrimoine/patrimoine_providers.dart';
import '../patrimoine/ui/building_style.dart';
import '../prospection/prospection_providers.dart';
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import '../travaux/models/work_task.dart';
import '../travaux/travaux_providers.dart';

/// Un élément à suivre sur l'Accueil.
class UpcomingItem {
  const UpcomingItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
    this.date,
    this.late = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
  final DateTime? date;
  final bool late;
}

/// « À suivre » : prochains jalons d'achat, tâches de chantier en retard ou
/// qui démarrent, factures de travaux à payer, choses à faire du carnet.
final upcomingItemsProvider = Provider.autoDispose<List<UpcomingItem>>((ref) {
  // Immeubles du périmètre et projets en cours (jalons d'achat).
  final buildings = [
    ...ref.watch(scopedBuildingsProvider).value ?? const <Building>[],
    ...ref.watch(projectBuildingsProvider),
  ];
  final byId = {for (final b in buildings) b.id: b};
  final acquisitions =
      ref.watch(acquisitionsProvider).value ?? const <Acquisition>[];
  final projects =
      ref.watch(scopedWorkProjectsProvider).value ?? const <WorkProject>[];
  final projectById = {for (final p in projects) p.id: p};
  final tasks = ref.watch(workTasksProvider).value ?? const <WorkTask>[];
  final expenses =
      ref.watch(workExpensesProvider).value ?? const <WorkExpense>[];
  final today = DateUtils.dateOnly(DateTime.now());
  final soon = DateUtils.addDaysToDate(today, 7);

  return <UpcomingItem>[
    for (final n in ref.watch(activeNotesProvider))
      if (n.isOpen &&
          n.dueDate != null &&
          !n.dueDate!.isAfter(soon) &&
          (n.buildingId == null || byId[n.buildingId] != null))
        UpcomingItem(
          icon: AppIcons.todo,
          title: n.headline,
          subtitle: byId[n.buildingId]?.name ?? 'Carnet de prospection',
          route: byId[n.buildingId] == null
              ? '/prospection?onglet=carnet'
              : buildingPath(byId[n.buildingId]!, tab: 'projet'),
          date: n.dueDate,
          late: n.isLateAt(today),
        ),
    for (final a in acquisitions)
      if (byId[a.buildingId] != null && a.nextStep != null)
        () {
          final next = a.nextStep!;
          final date = a.expectedDate(next.kind);
          return UpcomingItem(
            icon: AppIcons.purchase,
            title: next.kind.label,
            subtitle: byId[a.buildingId]!.name,
            route: buildingPath(byId[a.buildingId]!, tab: 'achat'),
            date: date,
            late: date != null && date.isBefore(today),
          );
        }(),
    for (final t in tasks)
      if (projectById[t.projectId] case final p?)
        if (p.status != WorkProjectStatus.termine && !t.done)
          if (t.isLateAt(today))
            UpcomingItem(
              icon: AppIcons.works,
              late: true,
              title: '${t.name} : en retard',
              subtitle: '${p.name} · ${t.progress} %',
              route: '/travaux/${p.id}',
              date: t.endDate,
            )
          else if (t.startDate != null &&
              !t.startDate!.isBefore(today) &&
              !t.startDate!.isAfter(soon))
            UpcomingItem(
              icon: AppIcons.works,
              title: '${t.name} : démarrage',
              subtitle: p.name,
              route: '/travaux/${p.id}',
              date: t.startDate,
            ),
    for (final e in expenses)
      if (projectById[e.projectId] case final p?)
        if (e.status == ExpenseStatus.aPayer)
          UpcomingItem(
            icon: AppIcons.invoice,
            late: e.dueDate != null && e.dueDate!.isBefore(today),
            title: 'Facture à payer : ${Money.format(e.amountCents)}',
            subtitle: '${e.label} · ${p.name}',
            route: '/travaux/${p.id}?onglet=devis',
            date: e.dueDate,
          ),
  ]..sort(
    (a, b) => (a.date ?? DateTime(9999)).compareTo(b.date ?? DateTime(9999)),
  );
});

/// Section « À suivre ». Masquée s'il n'y a rien.
class UpcomingSection extends ConsumerWidget {
  const UpcomingSection({super.key});

  static const _maxItems = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(upcomingItemsProvider);
    if (items.isEmpty) return const SizedBox.shrink();
    return AppSection(
      title: 'À suivre',
      trailing: items.length > _maxItems
          ? Text('+ ${items.length - _maxItems}', style: context.text.bodySmall)
          : null,
      child: Column(
        children: [
          for (final (n, i) in items.take(_maxItems).indexed)
            AppListRow(
              first: n == 0,
              icon: i.icon,
              title: i.title,
              subtitle: i.subtitle,
              trailing: i.date == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        AmountText(Dates.day(i.date!)),
                        AmountText(
                          relativeDays(i.date!),
                          style: context.text.bodySmall?.copyWith(
                            color: i.late ? context.colors.bad : null,
                          ),
                        ),
                      ],
                    ),
              onTap: () => context.go(i.route),
            ),
        ],
      ),
    );
  }
}
