import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../annuaire/annuaire_providers.dart';
import '../../annuaire/models/contact.dart';
import '../../patrimoine/ui/building_style.dart';
import '../models/work_expense.dart';
import '../models/work_project.dart';
import '../models/work_task.dart';
import '../travaux_providers.dart';
import 'gantt_chart.dart';
import 'task_editor.dart';
import 'work_projects_page.dart';

/// Fiche chantier : chiffres clés, planning, devis et factures, budget.
class WorkProjectPage extends ConsumerWidget {
  const WorkProjectPage({super.key, required this.projectId, this.tab});
  final String projectId;
  final String? tab;

  static const _tabs = ['planning', 'devis', 'budget'];

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    WorkProject p,
  ) async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer le chantier ?',
      message: '« ${p.name} », ses tâches, devis et factures seront supprimés.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    for (final t in ref.read(tasksOfProjectProvider(p.id))) {
      await ref.read(workTaskRepositoryProvider).delete(t.id);
    }
    for (final e in ref.read(expensesOfProjectProvider(p.id))) {
      await ref.read(workExpenseRepositoryProvider).delete(e.id);
    }
    final building = ref.read(buildingOfProjectProvider(p.id));
    await ref.read(workProjectRepositoryProvider).delete(p.id);
    if (!context.mounted) return;
    context.go(
      building == null ? '/travaux' : buildingPath(building, tab: 'travaux'),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(workProjectProvider(projectId));
    if (p == null) {
      return PageScaffold(
        title: 'Chantier',
        breadcrumbs: const [('Travaux', '/travaux')],
        body: ref.watch(workProjectsProvider).isLoading
            ? const Center(child: CircularProgressIndicator())
            : const EmptyState(
                icon: Icons.search_off,
                title: 'Chantier introuvable',
              ),
      );
    }
    final building = ref.watch(buildingOfProjectProvider(p.id));
    final budget = ref.watch(projectBudgetProvider(p.id));
    final progress = ref.watch(projectProgressProvider(p.id));
    final index = _tabs.indexOf(tab ?? '');
    final theme = Theme.of(context);

    return DefaultTabController(
      key: ValueKey(tab),
      length: _tabs.length,
      initialIndex: index < 0 ? 0 : index,
      child: PageScaffold(
        title: p.name,
        maxWidth: double.infinity,
        // Travaux envisagés d'un projet : ils restent dans Prospection
        // jusqu'à l'achat.
        breadcrumbs: [
          if (building?.isProject ?? false)
            ('Prospection', '/prospection')
          else
            ('Travaux', '/travaux'),
          if (building != null)
            (building.name, buildingPath(building, tab: 'travaux')),
        ],
        actions: [
          PopupMenuButton<WorkProjectStatus>(
            tooltip: "Changer l'étape",
            onSelected: (s) => ref
                .read(workProjectRepositoryProvider)
                .save(p.copyWith(status: s)),
            itemBuilder: (_) => [
              for (final s in WorkProjectStatus.values)
                CheckedPopupMenuItem(
                  value: s,
                  checked: s == p.status,
                  child: Text(s.label),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: StatusChip(p.status.label, color: projectColor(p.status)),
            ),
          ),
          IconButton(
            tooltip: 'Modifier',
            onPressed: () => context.go('/travaux/${p.id}/modifier'),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Supprimer',
            onPressed: () => _delete(context, ref, p),
            icon: const Icon(Icons.delete_outline),
          ),
        ],
        bottom: const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(icon: Icon(Icons.view_timeline_outlined), text: 'Planning'),
            Tab(
              icon: Icon(Icons.request_quote_outlined),
              text: 'Devis et factures',
            ),
            Tab(icon: Icon(Icons.savings_outlined), text: 'Budget'),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: StatGrid(
                children: [
                  StatCard(
                    label: 'Budget prévu',
                    value: budget.plannedCents == 0
                        ? '—'
                        : moneyShort(budget.plannedCents),
                    icon: Icons.savings_outlined,
                    caption: budget.plannedCents == 0
                        ? 'À définir'
                        : budget.overrunCents > 0
                        ? 'Dépassé de ${moneyShort(budget.overrunCents)}'
                        : 'Marge ${moneyShort(-budget.overrunCents)}',
                    color: budget.plannedCents > 0 && budget.overrunCents > 0
                        ? theme.colorScheme.error
                        : null,
                  ),
                  StatCard(
                    label: 'Engagé',
                    value: moneyShort(budget.committedCents),
                    icon: Icons.handshake_outlined,
                    color: AppTokens.travaux,
                    caption: budget.pendingQuotesCents == 0
                        ? 'devis acceptés + factures'
                        : '+ ${moneyShort(budget.pendingQuotesCents)} de devis en attente',
                    progress: budget.plannedCents == 0
                        ? null
                        : (budget.committedCents / budget.plannedCents).clamp(
                            0,
                            1,
                          ),
                  ),
                  StatCard(
                    label: 'Payé',
                    value: moneyShort(budget.paidCents),
                    icon: Icons.paid_outlined,
                    color: AppTokens.location,
                    caption:
                        'reste ${moneyShort(budget.remainingToPayCents)} à payer',
                  ),
                  StatCard(
                    label: 'Avancement',
                    value: progress == null
                        ? '—'
                        : '${(progress * 100).round()} %',
                    icon: Icons.timelapse,
                    progress: progress,
                    caption: p.endDate == null
                        ? 'Fin non planifiée'
                        : 'Fin prévue ${Dates.day(p.endDate!)}',
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _PlanningTab(project: p),
                  _ExpensesTab(project: p),
                  _BudgetTab(project: p),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanningTab extends ConsumerWidget {
  const _PlanningTab({required this.project});
  final WorkProject project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(tasksOfProjectProvider(project.id));
    final contacts = ref.watch(contactsProvider).value ?? const <Contact>[];
    final dated = tasks
        .where((t) => t.startDate != null && t.endDate != null)
        .toList();
    final add = FilledButton.tonalIcon(
      onPressed: () => editTask(context, ref, projectId: project.id),
      icon: const Icon(Icons.add),
      label: const Text('Ajouter une tâche'),
    );
    if (tasks.isEmpty) {
      return EmptyState(
        icon: Icons.view_timeline_outlined,
        title: 'Planning vide',
        message:
            'Découpez le chantier en tâches (démolition, plomberie, '
            'électricité, peinture…) avec dates, artisan et budget.',
        action: add,
      );
    }
    return LayoutBuilder(
      builder: (context, c) => ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        children: [
          Align(alignment: Alignment.centerRight, child: add),
          const SizedBox(height: 8),
          if (c.maxWidth >= 700 && dated.isNotEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: GanttChart(
                  tasks: dated,
                  onTap: (t) =>
                      editTask(context, ref, projectId: project.id, task: t),
                ),
              ),
            ),
          for (final t
              in c.maxWidth >= 700
                  ? tasks.where((t) => !dated.contains(t))
                  : tasks)
            _TaskTile(
              task: t,
              contact: contacts.where((x) => x.id == t.contactId).firstOrNull,
              onTap: () =>
                  editTask(context, ref, projectId: project.id, task: t),
            ),
        ],
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    required this.contact,
    required this.onTap,
  });
  final WorkTask task;
  final Contact? contact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final theme = Theme.of(context);
    final late = t.isLateAt(DateTime.now());
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        onTap: onTap,
        leading: Icon(
          t.done ? Icons.check_circle : Icons.construction_outlined,
          color: t.done
              ? AppTokens.location
              : late
              ? theme.colorScheme.error
              : AppTokens.travaux,
        ),
        title: Text(t.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (t.trade.isNotEmpty) t.trade,
                if (contact != null) contact!.displayName,
                if (t.startDate != null || t.endDate != null)
                  '${t.startDate == null ? '?' : Dates.day(t.startDate!)} → '
                      '${t.endDate == null ? '?' : Dates.day(t.endDate!)}',
                if (t.budgetCents != null) moneyShort(t.budgetCents!),
              ].join(' · '),
              style: late ? TextStyle(color: theme.colorScheme.error) : null,
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: t.progress / 100,
              minHeight: 4,
              color: t.done ? AppTokens.location : AppTokens.travaux,
              borderRadius: BorderRadius.circular(2),
            ),
          ],
        ),
        trailing: Text('${t.progress} %'),
      ),
    );
  }
}

class _ExpensesTab extends ConsumerWidget {
  const _ExpensesTab({required this.project});
  final WorkProject project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expenses = ref.watch(expensesOfProjectProvider(project.id));
    final contacts = ref.watch(contactsProvider).value ?? const <Contact>[];
    final tasks = ref.watch(tasksOfProjectProvider(project.id));
    final taskOrder = {for (var i = 0; i < tasks.length; i++) tasks[i].id: i};
    // Devis regroupés par tâche, pour comparer les offres côte à côte.
    final quotes = expenses.where((e) => e.isQuote).toList()
      ..sort((a, b) {
        final ta = taskOrder[a.taskId] ?? 9999,
            tb = taskOrder[b.taskId] ?? 9999;
        return ta != tb
            ? ta.compareTo(tb)
            : a.amountCents.compareTo(b.amountCents);
      });
    final invoices = expenses.where((e) => !e.isQuote).toList();
    final base = '/travaux/${project.id}/depenses';
    Widget tile(WorkExpense e) => _ExpenseTile(
      expense: e,
      contact: contacts.where((c) => c.id == e.contactId).firstOrNull,
      task: tasks.where((t) => t.id == e.taskId).firstOrNull,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => context.go('$base/nouvelle?type=devis'),
              icon: const Icon(Icons.request_quote_outlined),
              label: const Text('Ajouter un devis'),
            ),
            FilledButton.tonalIcon(
              onPressed: () => context.go('$base/nouvelle?type=facture'),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Ajouter une facture'),
            ),
          ],
        ),
        if (expenses.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Enregistrez les devis reçus pour les comparer, acceptez-les, '
              'puis suivez les factures et leur paiement.',
              textAlign: TextAlign.center,
            ),
          ),
        if (quotes.isNotEmpty) const SectionTitle('Devis'),
        for (final e in quotes) tile(e),
        if (invoices.isNotEmpty) const SectionTitle('Factures'),
        for (final e in invoices) tile(e),
      ],
    );
  }
}

class _ExpenseTile extends ConsumerWidget {
  const _ExpenseTile({required this.expense, this.contact, this.task});
  final WorkExpense expense;
  final Contact? contact;
  final WorkTask? task;

  static Color _color(ExpenseStatus s) => switch (s) {
    ExpenseStatus.enAttente => AppTokens.prospection,
    ExpenseStatus.accepte => AppTokens.travaux,
    ExpenseStatus.refuse => AppTokens.neutral,
    ExpenseStatus.aPayer => AppTokens.acquisition,
    ExpenseStatus.paye => AppTokens.location,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = expense;
    final theme = Theme.of(context);
    final base = '/travaux/${e.projectId}/depenses';
    void setStatus(ExpenseStatus s) =>
        ref.read(workExpenseRepositoryProvider).save(e.copyWith(status: s));
    final overdue =
        e.status == ExpenseStatus.aPayer &&
        e.dueDate != null &&
        e.dueDate!.isBefore(DateUtils.dateOnly(DateTime.now()));
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        onTap: () => context.go('$base/${e.id}'),
        leading: Icon(
          e.isQuote
              ? Icons.request_quote_outlined
              : Icons.receipt_long_outlined,
        ),
        title: Text(e.label),
        subtitle: Text(
          [
            if (contact != null) contact!.displayName,
            if (task != null) task!.name,
            Dates.day(e.date),
            if (e.status == ExpenseStatus.aPayer && e.dueDate != null)
              'échéance ${Dates.day(e.dueDate!)}',
          ].join(' · '),
          style: overdue ? TextStyle(color: theme.colorScheme.error) : null,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  Money.format(e.amountCents),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                StatusChip(e.status.label, color: _color(e.status)),
              ],
            ),
            PopupMenuButton<String>(
              onSelected: (v) => switch (v) {
                'accepter' => setStatus(ExpenseStatus.accepte),
                'refuser' => setStatus(ExpenseStatus.refuse),
                'attente' => setStatus(ExpenseStatus.enAttente),
                'payer' => setStatus(ExpenseStatus.paye),
                'impaye' => setStatus(ExpenseStatus.aPayer),
                'facturer' => context.go('$base/nouvelle?devis=${e.id}'),
                _ => null,
              },
              itemBuilder: (_) => [
                if (e.isQuote) ...[
                  if (e.status != ExpenseStatus.accepte)
                    const PopupMenuItem(
                      value: 'accepter',
                      child: Text('Accepter'),
                    ),
                  if (e.status != ExpenseStatus.refuse)
                    const PopupMenuItem(
                      value: 'refuser',
                      child: Text('Refuser'),
                    ),
                  if (e.status != ExpenseStatus.enAttente)
                    const PopupMenuItem(
                      value: 'attente',
                      child: Text('Remettre en attente'),
                    ),
                  if (e.status == ExpenseStatus.accepte)
                    const PopupMenuItem(
                      value: 'facturer',
                      child: Text('Saisir la facture'),
                    ),
                ] else if (e.status == ExpenseStatus.aPayer)
                  const PopupMenuItem(
                    value: 'payer',
                    child: Text('Marquer payée'),
                  )
                else
                  const PopupMenuItem(
                    value: 'impaye',
                    child: Text('Marquer à payer'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BudgetTab extends ConsumerWidget {
  const _BudgetTab({required this.project});
  final WorkProject project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(tasksOfProjectProvider(project.id));
    final expenses = ref.watch(expensesOfProjectProvider(project.id));
    final tradeOf = {
      for (final t in tasks) t.id: t.trade.isEmpty ? t.name : t.trade,
    };
    final trades = <String>{
      ...tradeOf.values,
      if (expenses.any((e) => !tradeOf.containsKey(e.taskId))) 'Sans tâche',
    };
    String tradeFor(WorkExpense e) => tradeOf[e.taskId] ?? 'Sans tâche';
    final rows = [
      for (final tr in trades)
        (
          trade: tr,
          planned: tasks
              .where((t) => (t.trade.isEmpty ? t.name : t.trade) == tr)
              .fold<int>(0, (s, t) => s + (t.budgetCents ?? 0)),
          budget: WorkBudget(
            expenses: expenses.where((e) => tradeFor(e) == tr).toList(),
          ),
        ),
    ];
    if (rows.isEmpty) {
      return const EmptyState(
        icon: Icons.savings_outlined,
        title: 'Rien à ventiler',
        message:
            'Le budget par corps de métier apparaît avec les tâches, '
            'devis et factures.',
      );
    }
    final total = ref.watch(projectBudgetProvider(project.id));
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        Card(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 24,
              columns: const [
                DataColumn(label: Text('Corps de métier')),
                DataColumn(label: Text('Prévu'), numeric: true),
                DataColumn(label: Text('Engagé'), numeric: true),
                DataColumn(label: Text('Payé'), numeric: true),
                DataColumn(label: Text('Devis en attente'), numeric: true),
              ],
              rows: [
                for (final r in rows)
                  DataRow(
                    cells: [
                      DataCell(Text(r.trade)),
                      DataCell(
                        Text(r.planned == 0 ? '—' : Money.format(r.planned)),
                      ),
                      DataCell(
                        Text(
                          Money.format(r.budget.committedCents),
                          style:
                              r.planned > 0 &&
                                  r.budget.committedCents > r.planned
                              ? TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                )
                              : null,
                        ),
                      ),
                      DataCell(Text(Money.format(r.budget.paidCents))),
                      DataCell(Text(Money.format(r.budget.pendingQuotesCents))),
                    ],
                  ),
                DataRow(
                  cells: [
                    const DataCell(
                      Text(
                        'Total',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(
                      Text(
                        total.plannedCents == 0
                            ? '—'
                            : Money.format(total.plannedCents),
                      ),
                    ),
                    DataCell(Text(Money.format(total.committedCents))),
                    DataCell(Text(Money.format(total.paidCents))),
                    DataCell(Text(Money.format(total.pendingQuotesCents))),
                  ],
                ),
              ],
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Prévu : budget des tâches (le total reprend le budget du chantier '
            "s'il est renseigné). Engagé : devis acceptés et factures, sans "
            'double compte quand une facture découle d\'un devis.',
          ),
        ),
      ],
    );
  }
}
