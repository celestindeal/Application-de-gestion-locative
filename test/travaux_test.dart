import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_task.dart';

WorkExpense _e(
  String id,
  ExpenseKind kind,
  ExpenseStatus status,
  int amount, {
  String? quoteId,
}) => WorkExpense(
  id: id,
  projectId: 'p',
  label: id,
  kind: kind,
  status: status,
  amountCents: amount,
  quoteId: quoteId,
);

void main() {
  test('budget : prévu, engagé, payé, sans double compte devis/facture', () {
    final b = WorkBudget(
      plannedCents: 100000,
      expenses: [
        _e('d1', ExpenseKind.devis, ExpenseStatus.accepte, 40000),
        _e('d2', ExpenseKind.devis, ExpenseStatus.accepte, 30000),
        _e('d3', ExpenseKind.devis, ExpenseStatus.enAttente, 20000),
        _e('d4', ExpenseKind.devis, ExpenseStatus.refuse, 99000),
        // Facture du devis d1 (acompte payé) : d1 n'est plus compté.
        _e('f1', ExpenseKind.facture, ExpenseStatus.paye, 41000, quoteId: 'd1'),
        _e('f2', ExpenseKind.facture, ExpenseStatus.aPayer, 5000),
      ],
    );
    expect(b.committedCents, 30000 + 41000 + 5000);
    expect(b.paidCents, 41000);
    expect(b.pendingQuotesCents, 20000);
    expect(b.remainingToPayCents, 35000);
    expect(b.overrunCents, 76000 - 100000);
  });

  test("le statut suit le type (une facture n'est jamais « acceptée »)", () {
    final f = _e('f', ExpenseKind.facture, ExpenseStatus.accepte, 1);
    expect(f.status, ExpenseStatus.aPayer);
    final back = WorkExpense.fromJson(f.toJson());
    expect(back.kind, ExpenseKind.facture);
    expect(back.status, ExpenseStatus.aPayer);
  });

  test('tâche en retard', () {
    final t = WorkTask(
      id: 't',
      projectId: 'p',
      name: 'Peinture',
      endDate: DateTime(2026, 3, 10),
    );
    expect(t.isLateAt(DateTime(2026, 3, 10, 18)), isFalse);
    expect(t.isLateAt(DateTime(2026, 3, 11)), isTrue);
    expect(t.copyWith(progress: 100).isLateAt(DateTime(2026, 4)), isFalse);
  });
}
