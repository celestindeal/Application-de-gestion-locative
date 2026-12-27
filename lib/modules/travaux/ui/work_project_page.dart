import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/format.dart';
import '../../../core/ui/ui.dart';
import '../../annuaire/annuaire_providers.dart';
import '../../annuaire/models/contact.dart';
import '../../patrimoine/ui/building_style.dart';
import '../../depenses/depenses_providers.dart';
import '../../depenses/expense_migration.dart';
import '../../depenses/models/expense.dart';
import '../../depenses/ui/expense_links.dart';
import '../models/work_expense.dart';
import '../models/work_project.dart';
import '../models/work_task.dart';
import '../travaux_providers.dart';
import 'estimate_tab.dart';
import 'gantt_chart.dart';
import 'task_editor.dart';
import '../../taches/models/project_note.dart';
import '../../taches/ui/note_dialog.dart';
import '../../taches/ui/notes_section.dart';
import 'work_projects_page.dart';

/// Fiche chantier : chiffres clés, chiffrage, planning, devis et factures,
/// budget, notes.
class WorkProjectPage extends ConsumerWidget {
  const WorkProjectPage({super.key, required this.projectId, this.tab});
  final String projectId;
  final String? tab;

  static const _tabs = ['chiffrage', 'planning', 'devis', 'budget', 'notes'];

  static NoteTarget _target(WorkProject p) =>
      NoteTarget.of(NoteSubject.chantier, p.id, buildingId: p.buildingId);

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    WorkProject p,
  ) async {
    final ok = await confirmDialog(
      context,
      title: 'Supprimer le chantier ?',
      message:
          '« ${p.name} », ses tâches et ses devis seront supprimés. '
          'Les factures restent dans Dépenses, sans chantier.',
      confirmLabel: 'Supprimer',
      destructive: true,
    );
    if (!ok) return;
    for (final t in ref.read(tasksOfProjectProvider(p.id))) {
      await ref.read(workTaskRepositoryProvider).delete(t.id);
    }
    for (final e in ref.read(expensesOfProjectProvider(p.id))) {
      // Une facture reste une dépense réelle : on la détache.
      if (await detachInvoice(ref.read(expenseRepositoryProvider), e.id)) {
        continue;
      }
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
            ? const AppLoading()
            : const EmptyState(
                icon: AppIcons.notFound,
                title: 'Chantier introuvable',
              ),
      );
    }
    final building = ref.watch(buildingOfProjectProvider(p.id));
    final budget = ref.watch(projectBudgetProvider(p.id));
    final progress = ref.watch(projectProgressProvider(p.id));
    final index = _tabs.indexOf(tab ?? '');

    return DefaultTabController(
      // Recréé quand l'immeuble est connu : l'onglet par défaut en dépend.
      key: ValueKey('$tab|${building?.isProject}'),
      length: _tabs.length,
      // Avant l'achat on chiffre, ensuite on suit le planning.
      initialIndex: index >= 0
          ? index
          : _tabs.indexOf(
              building?.isProject ?? false ? 'chiffrage' : 'planning',
            ),
      child: PageScaffold(
        title: p.name,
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
          NoteAction(_target(p)),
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
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.s),
              child: Row(
                children: [
                  StatusText(p.status.label, tone: projectTone(p.status)),
                  const SizedBox(width: AppSpace.xs),
                  const Icon(AppIcons.expand),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Modifier',
            onPressed: () => context.go('/travaux/${p.id}/modifier'),
            icon: const Icon(AppIcons.edit),
          ),
          IconButton(
            tooltip: 'Supprimer',
            onPressed: () => _delete(context, ref, p),
            icon: const Icon(AppIcons.delete),
          ),
        ],
        header: Padding(
          padding: const EdgeInsets.only(top: AppSpace.m),
          child: MetricsLine([
            Metric(
              'Budget prévu',
              budget.plannedCents == 0 ? '—' : moneyShort(budget.plannedCents),
              caption: budget.plannedCents == 0
                  ? 'À définir'
                  : budget.overrunCents > 0
                  ? 'Dépassé de ${moneyShort(budget.overrunCents)}'
                  : 'Marge ${moneyShort(-budget.overrunCents)}',
              tone: budget.plannedCents > 0 && budget.overrunCents > 0
                  ? AppTone.bad
                  : AppTone.neutral,
            ),
            Metric(
              'Engagé',
              moneyShort(budget.committedCents),
              caption: budget.pendingQuotesCents == 0
                  ? 'devis acceptés + factures'
                  : '+ ${moneyShort(budget.pendingQuotesCents)} de devis en attente',
            ),
            Metric(
              'Payé',
              moneyShort(budget.paidCents),
              caption:
                  'reste ${moneyShort(budget.remainingToPayCents)} à payer',
            ),
            Metric(
              'Avancement',
              progress == null ? '—' : '${(progress * 100).round()} %',
              caption: p.endDate == null
                  ? 'Fin non planifiée'
                  : 'Fin prévue ${Dates.day(p.endDate!)}',
            ),
          ]),
        ),
        tabs: const [
          'Chiffrage',
          'Planning',
          'Devis et factures',
          'Budget',
          'Notes',
        ],
        body: TabBarView(
          children: [
            EstimateTab(project: p),
            _PlanningTab(project: p),
            _ExpensesTab(project: p),
            _BudgetTab(project: p),
            PageContent(children: [NotesSection(_target(p))]),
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
    void edit([WorkTask? t]) =>
        editTask(context, ref, projectId: project.id, task: t);
    if (tasks.isEmpty) {
      return EmptyState(
        icon: AppIcons.date,
        title: 'Planning vide',
        message:
            'Découpez le chantier en tâches (démolition, plomberie, '
            'électricité, peinture…) avec dates, artisan et budget.',
        action: FilledButton(
          onPressed: edit,
          child: const Text('Ajouter une tâche'),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final gantt = box.maxWidth >= AppSize.narrowContent && dated.isNotEmpty;
        final listed = gantt
            ? tasks.where((t) => !dated.contains(t)).toList()
            : tasks;
        return PageContent(
          children: [
            AppSection(
              title: '${tasks.length} tâche${tasks.length > 1 ? 's' : ''}',
              action: OutlinedButton.icon(
                onPressed: edit,
                icon: const Icon(AppIcons.add),
                label: const Text('Ajouter une tâche'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (gantt) ...[
                    GanttChart(tasks: dated, onTap: edit),
                    const SizedBox(height: AppSpace.l),
                  ],
                  for (final (i, t) in listed.indexed)
                    _TaskTile(
                      task: t,
                      first: i == 0,
                      contact: contacts
                          .where((x) => x.id == t.contactId)
                          .firstOrNull,
                      onTap: () => edit(t),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    required this.first,
    required this.contact,
    required this.onTap,
  });
  final WorkTask task;
  final bool first;
  final Contact? contact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = task;
    final late = t.isLateAt(DateTime.now());
    final tone = t.done
        ? AppTone.ok
        : late
        ? AppTone.bad
        : AppTone.neutral;
    return AppListRow(
      first: first,
      onTap: onTap,
      leading: Icon(
        t.done ? AppIcons.done : AppIcons.todo,
        color: tone.color(context),
      ),
      title: t.name,
      subtitle: [
        if (t.trade.isNotEmpty) t.trade,
        if (contact != null) contact!.displayName,
        if (t.startDate != null || t.endDate != null)
          '${t.startDate == null ? '?' : Dates.day(t.startDate!)} → '
              '${t.endDate == null ? '?' : Dates.day(t.endDate!)}',
        if (t.budgetCents != null) moneyShort(t.budgetCents!),
      ].join(' · '),
      subtitleTone: late ? AppTone.bad : AppTone.neutral,
      below: AppProgress(t.progress / 100, tone: tone),
      trailing: AmountText('${t.progress} %'),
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
    void addQuote() => context.go('$base/nouvelle?type=devis');
    void addInvoice() => context.go(
      expenseFormUrl(
        workProjectId: project.id,
        returnTo: '/travaux/${project.id}?onglet=devis',
      ),
    );
    if (expenses.isEmpty) {
      return EmptyState(
        icon: AppIcons.quote,
        title: 'Aucun devis ni facture',
        message:
            'Enregistrez les devis reçus pour les comparer, acceptez-les, '
            'puis suivez les factures et leur paiement.',
        action: Wrap(
          spacing: AppSpace.s,
          runSpacing: AppSpace.s,
          alignment: WrapAlignment.center,
          children: [
            FilledButton(
              onPressed: addQuote,
              child: const Text('Ajouter un devis'),
            ),
            OutlinedButton(
              onPressed: addInvoice,
              child: const Text('Ajouter une facture'),
            ),
          ],
        ),
      );
    }
    Widget section(
      String title,
      String addLabel,
      VoidCallback add,
      String none,
      List<WorkExpense> list,
    ) => AppSection(
      title: title,
      action: OutlinedButton.icon(
        onPressed: add,
        icon: const Icon(AppIcons.add),
        label: Text(addLabel),
      ),
      child: list.isEmpty
          ? AppHint(none)
          : Column(
              children: [
                for (final (i, e) in list.indexed)
                  _ExpenseTile(
                    expense: e,
                    first: i == 0,
                    contact: contacts
                        .where((c) => c.id == e.contactId)
                        .firstOrNull,
                    task: tasks.where((t) => t.id == e.taskId).firstOrNull,
                  ),
              ],
            ),
    );
    return PageContent(
      spacing: context.sectionGap,
      children: [
        section(
          'Devis',
          'Ajouter un devis',
          addQuote,
          'Aucun devis enregistré.',
          quotes,
        ),
        section(
          'Factures',
          'Ajouter une facture',
          addInvoice,
          'Aucune facture enregistrée.',
          invoices,
        ),
      ],
    );
  }
}

class _ExpenseTile extends ConsumerWidget {
  const _ExpenseTile({
    required this.expense,
    required this.first,
    this.contact,
    this.task,
  });
  final WorkExpense expense;
  final bool first;
  final Contact? contact;
  final WorkTask? task;

  static AppTone _tone(ExpenseStatus s) => switch (s) {
    ExpenseStatus.enAttente || ExpenseStatus.aPayer => AppTone.warn,
    ExpenseStatus.accepte || ExpenseStatus.paye => AppTone.ok,
    ExpenseStatus.refuse => AppTone.neutral,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = expense;
    final base = '/travaux/${e.projectId}/depenses';
    final here = '/travaux/${e.projectId}?onglet=devis';
    final asExpense = (ref.watch(expensesProvider).value ?? const <Expense>[])
        .where((x) => x.id == e.id)
        .firstOrNull;
    void setStatus(ExpenseStatus s) => asExpense == null
        ? ref.read(workExpenseRepositoryProvider).save(e.copyWith(status: s))
        : ref
              .read(expenseRepositoryProvider)
              .save(withPayment(asExpense, paid: s == ExpenseStatus.paye));
    final overdue =
        e.status == ExpenseStatus.aPayer &&
        e.dueDate != null &&
        e.dueDate!.isBefore(DateUtils.dateOnly(DateTime.now()));
    final wide = MediaQuery.sizeOf(context).width >= AppSize.narrowContent;
    final status = StatusText(e.status.label, tone: _tone(e.status));
    return AppListRow(
      first: first,
      onTap: () => context.go(
        asExpense == null
            ? '$base/${e.id}'
            : expenseFormUrl(expenseId: e.id, returnTo: here),
      ),
      title: e.label,
      subtitle: [
        if (contact != null) contact!.displayName,
        if (task != null) task!.name,
        Dates.day(e.date),
        if (e.status == ExpenseStatus.aPayer && e.dueDate != null)
          'échéance ${Dates.day(e.dueDate!)}',
      ].join(' · '),
      subtitleTone: overdue ? AppTone.bad : AppTone.neutral,
      below: wide ? null : status,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (wide) SizedBox(width: AppSize.statusColumn, child: status),
          SizedBox(
            width: wide ? AppSize.amountColumn : null,
            child: AmountText(
              Money.format(e.amountCents),
              style: context.text.titleSmall,
            ),
          ),
          const SizedBox(width: AppSpace.s),
          AppMenuButton<String>(
            onSelected: (v) => switch (v) {
              'accepter' => setStatus(ExpenseStatus.accepte),
              'refuser' => setStatus(ExpenseStatus.refuse),
              'attente' => setStatus(ExpenseStatus.enAttente),
              'payer' => setStatus(ExpenseStatus.paye),
              'impaye' => setStatus(ExpenseStatus.aPayer),
              'facturer' => context.go(
                expenseFormUrl(
                  workProjectId: e.projectId,
                  quoteId: e.id,
                  returnTo: here,
                ),
              ),
              _ => null,
            },
            items: [
              if (e.isQuote) ...[
                if (e.status != ExpenseStatus.accepte)
                  AppMenuItem(
                    value: 'accepter',
                    icon: AppIcons.check,
                    label: 'Accepter',
                  ),
                if (e.status != ExpenseStatus.refuse)
                  AppMenuItem(
                    value: 'refuser',
                    icon: AppIcons.close,
                    label: 'Refuser',
                  ),
                if (e.status != ExpenseStatus.enAttente)
                  AppMenuItem(
                    value: 'attente',
                    icon: AppIcons.undo,
                    label: 'Remettre en attente',
                  ),
                if (e.status == ExpenseStatus.accepte)
                  AppMenuItem(
                    value: 'facturer',
                    icon: AppIcons.invoice,
                    label: 'Saisir la facture',
                  ),
              ] else if (e.status == ExpenseStatus.aPayer)
                AppMenuItem(
                  value: 'payer',
                  icon: AppIcons.check,
                  label: 'Marquer payée',
                )
              else
                AppMenuItem(
                  value: 'impaye',
                  icon: AppIcons.undo,
                  label: 'Marquer à payer',
                ),
            ],
          ),
        ],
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
        icon: AppIcons.charges,
        title: 'Rien à ventiler',
        message:
            'Le budget par corps de métier apparaît avec les tâches, '
            'devis et factures.',
      );
    }
    final total = ref.watch(projectBudgetProvider(project.id));
    return PageContent(
      children: [
        AppSection(
          title: 'Budget par corps de métier',
          child: AppDataTable(
            columns: const [
              'Corps de métier',
              'Prévu',
              'Engagé',
              'Payé',
              'Devis en attente',
            ],
            rows: [
              for (final r in rows)
                [
                  AppCell(r.trade),
                  AppCell(r.planned == 0 ? '—' : Money.format(r.planned)),
                  AppCell(
                    Money.format(r.budget.committedCents),
                    tone: r.planned > 0 && r.budget.committedCents > r.planned
                        ? AppTone.bad
                        : AppTone.neutral,
                  ),
                  AppCell(Money.format(r.budget.paidCents)),
                  AppCell(Money.format(r.budget.pendingQuotesCents)),
                ],
              if (project.budgetCents == null && project.contingencyPct > 0)
                [
                  AppCell(
                    'Imprévus (${Pct.toInput(project.contingencyPct)} %)',
                  ),
                  AppCell(
                    Money.format(
                      project.contingencyCents(
                        tasks.fold(0, (s, t) => s + (t.budgetCents ?? 0)),
                      ),
                    ),
                  ),
                  const AppCell('—'),
                  const AppCell('—'),
                  const AppCell('—'),
                ],
              [
                const AppCell('Total', strong: true),
                AppCell(
                  total.plannedCents == 0
                      ? '—'
                      : Money.format(total.plannedCents),
                  strong: true,
                ),
                AppCell(Money.format(total.committedCents), strong: true),
                AppCell(Money.format(total.paidCents), strong: true),
                AppCell(Money.format(total.pendingQuotesCents), strong: true),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpace.m),
        const AppHint(
          'Prévu : budget des tâches (le total reprend le budget du chantier '
          "s'il est renseigné). Engagé : devis acceptés et factures, sans "
          'double compte quand une facture découle d\'un devis.',
        ),
      ],
    );
  }
}
