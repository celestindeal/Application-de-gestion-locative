import '../../charges/models/charge.dart';
import '../../travaux/models/work_expense.dart';
import '../models/expense.dart';

/// Vues des dépenses pour les écrans qui raisonnent en charges d'exploitation
/// ou en factures de chantier. Chaque dépense n'existe qu'une fois : une
/// facture de chantier compte dans les travaux, pas dans les charges.
///
/// Un ancien élément pas encore repris reste visible tel quel ; repris, il est
/// remplacé par sa dépense (reconnue à `legacyId`), même annulée.

Set<String> _legacyIds(Iterable<Expense> expenses, String type) => {
  for (final e in expenses)
    if (e.legacyType == type) e.legacyId,
};

/// Rubrique d'une ligne dans les bilans, null si elle n'y figure pas.
ChargeCategory? chargeGroup(Expense e, ExpenseLine l) => l.category == null
    // Ancienne charge « Autre », en attente d'une catégorie.
    ? (e.legacyType == 'charge' ? ChargeCategory.autre : null)
    : l.category!.group;

/// Charges payées, par immeuble et par rubrique.
List<Charge> chargesView(List<Expense> expenses, List<Charge> legacy) {
  final done = _legacyIds(expenses, 'charge');
  return [
    for (final e in expenses)
      if (!e.isCancelled && e.paymentDate != null && e.workProjectId == null)
        for (final (i, l) in e.lines.indexed)
          if (l.buildingId != null && chargeGroup(e, l) != null)
            Charge(
              id: i == 0 ? e.id : '${e.id}#$i',
              buildingId: l.buildingId!,
              propertyId: l.propertyId,
              category: chargeGroup(e, l)!,
              label: e.label,
              amountCents: l.amountCents,
              date: e.paymentDate!,
              notes: e.notes,
              createdAt: e.createdAt,
            ),
    ...legacy.where((c) => !done.contains(c.id)),
  ]..sort((a, b) => b.date.compareTo(a.date));
}

/// Devis, et factures de chantier issues des dépenses.
List<WorkExpense> workExpensesView(
  List<Expense> expenses,
  List<WorkExpense> stored,
) {
  final done = _legacyIds(expenses, 'facture');
  return [
    for (final e in expenses)
      if (!e.isCancelled && e.workProjectId != null)
        WorkExpense(
          id: e.id,
          projectId: e.workProjectId!,
          label: e.label.isEmpty ? e.title : e.label,
          kind: ExpenseKind.facture,
          status: e.paymentDate == null
              ? ExpenseStatus.aPayer
              : ExpenseStatus.paye,
          taskId: e.taskId,
          contactId: e.contactId,
          amountCents: e.totalCents,
          date: e.invoiceDate,
          dueDate: e.dueDate,
          reference: e.invoiceNumber,
          quoteId: e.quoteId,
          notes: e.notes,
          createdAt: e.createdAt,
        ),
    ...stored.where((w) => !done.contains(w.id)),
  ]..sort((a, b) => b.date.compareTo(a.date));
}
