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
import '../travaux/models/work_expense.dart';
import '../travaux/models/work_project.dart';
import '../travaux/models/work_task.dart';
import '../travaux/travaux_providers.dart';

/// Un élément à suivre sur l'Accueil.
class _Item {
  const _Item({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.route,
    this.date,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String route;
  final DateTime? date;
}

/// « À suivre » : prochains jalons d'achat, tâches de chantier en retard ou
/// qui démarrent, factures de travaux à payer. Masqué s'il n'y a rien.
class UpcomingCard extends ConsumerWidget {
  const UpcomingCard({super.key});

  static const _maxItems = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    final theme = Theme.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final soon = DateUtils.addDaysToDate(today, 7);

    final items = <_Item>[
      for (final a in acquisitions)
        if (byId[a.buildingId] != null && a.nextStep != null)
          () {
            final next = a.nextStep!;
            final date = a.expectedDate(next.kind);
            return _Item(
              icon: Icons.handshake_outlined,
              color: AppTokens.acquisition,
              title: next.kind.label,
              subtitle: [
                byId[a.buildingId]!.name,
                if (date != null) '${Dates.day(date)} (${relativeDays(date)})',
              ].join(' · '),
              route: buildingPath(byId[a.buildingId]!, tab: 'achat'),
              date: date,
            );
          }(),
      for (final t in tasks)
        if (projectById[t.projectId] case final p?)
          if (p.status != WorkProjectStatus.termine && !t.done)
            if (t.isLateAt(today))
              _Item(
                icon: Icons.construction_outlined,
                color: theme.colorScheme.error,
                title: '${t.name} : en retard',
                subtitle:
                    '${p.name} · fin prévue ${Dates.day(t.endDate!)} · ${t.progress} %',
                route: '/travaux/${p.id}',
                date: t.endDate,
              )
            else if (t.startDate != null &&
                !t.startDate!.isBefore(today) &&
                !t.startDate!.isAfter(soon))
              _Item(
                icon: Icons.construction_outlined,
                color: AppTokens.travaux,
                title: '${t.name} : démarrage',
                subtitle:
                    '${p.name} · ${Dates.day(t.startDate!)} (${relativeDays(t.startDate!)})',
                route: '/travaux/${p.id}',
                date: t.startDate,
              ),
      for (final e in expenses)
        if (projectById[e.projectId] case final p?)
          if (e.status == ExpenseStatus.aPayer)
            _Item(
              icon: Icons.receipt_long_outlined,
              color: e.dueDate != null && e.dueDate!.isBefore(today)
                  ? theme.colorScheme.error
                  : AppTokens.acquisition,
              title: 'Facture à payer : ${Money.format(e.amountCents)}',
              subtitle: [
                e.label,
                p.name,
                if (e.dueDate != null) 'avant le ${Dates.day(e.dueDate!)}',
              ].join(' · '),
              route: '/travaux/${p.id}?onglet=devis',
              date: e.dueDate,
            ),
    ]..sort((a, b) => (a.date ?? DateTime(9999)).compareTo(b.date ?? DateTime(9999)));

    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SectionCard(
        title: 'À suivre',
        trailing: items.length > _maxItems
            ? Text('+ ${items.length - _maxItems}')
            : null,
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          children: [
            for (final i in items.take(_maxItems))
              ListTile(
                dense: true,
                leading: Icon(i.icon, color: i.color),
                title: Text(i.title),
                subtitle: Text(i.subtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go(i.route),
              ),
          ],
        ),
      ),
    );
  }
}
