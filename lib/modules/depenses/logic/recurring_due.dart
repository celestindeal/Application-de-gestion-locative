import '../../../core/format.dart';
import '../models/expense.dart';
import '../models/recurring_expense.dart';
import 'text_match.dart';

/// Échéance passée, ni enregistrée ni ignorée. [hold] : pourquoi une échéance
/// automatique attend quand même un avis (vide : rien ne s'y oppose).
typedef DueRecurring = ({RecurringExpense model, DateTime date, String hold});

/// Échéances à traiter au jour [today]. [isClosed] : l'exercice de cette date
/// est clos pour l'entité.
List<DueRecurring> dueOccurrences(
  Iterable<RecurringExpense> models,
  List<Expense> expenses, {
  required DateTime today,
  bool Function(String companyId, DateTime date)? isClosed,
}) {
  String month(DateTime d) => Dates.isoDate(d).substring(0, 7);
  final ids = {for (final e in expenses) e.id};
  // Une échéance au plus par mois : changer le jour du modèle ne doit pas
  // enregistrer une seconde fois les mois passés.
  final done = {
    for (final e in expenses)
      if (e.recurringId case final id?) (id, month(e.invoiceDate)),
  };
  // Un autre modèle ne compte pas : deux biens peuvent coûter autant.
  final typed = [
    for (final e in expenses)
      if (!e.isCancelled && e.recurringId == null) e,
  ];
  return [
    for (final m in models)
      for (final d in m.occurrences(today))
        if (!ids.contains(m.expenseIdFor(d)) &&
            !done.contains((m.id, month(d))) &&
            !m.skipped.any((s) => s.startsWith(month(d))))
          (
            model: m,
            date: d,
            hold: isClosed?.call(m.companyId, d) ?? false
                ? 'exercice clos'
                : typed.any(
                    (e) =>
                        e.companyId == m.companyId &&
                        e.totalCents == m.amountCents &&
                        month(e.effectiveDate) == month(d) &&
                        similarSupplier(e.title, m.supplier),
                  )
                ? 'déjà saisie ce mois-ci ?'
                : '',
          ),
  ]..sort((a, b) => a.date.compareTo(b.date));
}
