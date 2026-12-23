import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/repository.dart';
import 'package:gestion_locative/data/sembast_repository.dart';
import 'package:gestion_locative/modules/depenses/logic/duplicates.dart';
import 'package:gestion_locative/modules/depenses/logic/recurring_due.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/depenses/models/expense_category.dart';
import 'package:gestion_locative/modules/depenses/models/recurring_expense.dart';
import 'package:gestion_locative/modules/depenses/recurring_service.dart';
import 'package:sembast/sembast_memory.dart';

// Données fictives.
RecurringExpense _pno({
  String id = 'pno',
  bool automatic = true,
  String reason = 'Avis annuel',
  int day = 5,
}) => RecurringExpense(
  id: id,
  companyId: 'moi',
  supplier: 'Assureur du Forez',
  amountCents: 2000,
  startDate: DateTime(2026, 1, day),
  endDate: DateTime(2026, 3, 31),
  line: const ExpenseLine(
    category: ExpenseCategory.assurancePno,
    buildingId: 'b',
  ),
  payer: PayerKind.entite,
  automatic: automatic,
  noReceiptReason: reason,
);

void main() {
  late Repository<RecurringExpense> models;
  late Repository<Expense> expenses;
  late RecurringService service;
  var closed = <int>{};
  var n = 0;

  setUp(() async {
    closed = {};
    final db = await newDatabaseFactoryMemory().openDatabase('r${n++}');
    models = SembastRepository(db, 'm', RecurringExpense.fromJson);
    expenses = SembastRepository(db, 'e', Expense.fromJson);
    service = RecurringService(
      models: models,
      expenses: expenses,
      isClosed: () async =>
          (_, d) => closed.contains(d.year),
    );
  });

  test('de date à date, une seule fois chacune, puis s’arrête', () async {
    await models.save(_pno());
    expect(await service.run(DateTime(2026, 1, 4)), 0);
    expect(await service.run(DateTime(2026, 2, 5)), 2);
    expect(await service.run(DateTime(2026, 2, 5)), 0);
    expect(await service.run(DateTime(2026, 12, 31)), 1);
    final all = await expenses.getAll();
    expect(all.length, 3);
    expect(all.every((e) => e.state == ExpenseState.validee), isTrue);
    expect(all.every((e) => e.paymentDate == e.invoiceDate), isTrue);
  });

  test('modèle à confirmer : rien n’est créé', () async {
    await models.save(_pno(automatic: false));
    expect(await service.run(DateTime(2026, 12, 31)), 0);
  });

  test('sans justificatif : à compléter', () async {
    await models.save(_pno(reason: ''));
    await service.run(DateTime(2026, 1, 5));
    expect((await expenses.getAll()).single.state, ExpenseState.aCompleter);
  });

  test(
    'changer le jour ou corriger une dépense ne crée pas de double',
    () async {
      await models.save(_pno());
      await service.run(DateTime(2026, 2, 5));
      final first = (await expenses.getAll()).first;
      await expenses.save(first.copyWith(state: ExpenseState.annulee));
      await models.save(_pno(day: 12));
      expect(await service.run(DateTime(2026, 2, 28)), 0);
      expect((await expenses.getById(first.id))!.state, ExpenseState.annulee);
    },
  );

  test('échéance supprimée : elle ne revient pas', () async {
    await models.save(_pno().skip(DateTime(2026, 1, 5)));
    expect(await service.run(DateTime(2026, 1, 31)), 0);
  });

  test('déjà saisie à la main ou exercice clos : attend un avis', () async {
    await models.save(_pno());
    await expenses.save(
      Expense(
        id: 'main',
        companyId: 'moi',
        supplier: 'ASSUREUR DU FOREZ',
        invoiceDate: DateTime(2026, 1, 20),
        paymentDate: DateTime(2026, 1, 20),
        totalCents: 2000,
      ),
    );
    expect(await service.run(DateTime(2026, 2, 28)), 1);
    final held = dueOccurrences(
      [_pno()],
      await expenses.getAll(),
      today: DateTime(2026, 2, 28),
    );
    expect(held.single.date, DateTime(2026, 1, 5));
    expect(held.single.hold, isNotEmpty);
    closed = {2026};
    expect(await service.run(DateTime(2026, 3, 31)), 0);
  });

  test('deux biens, même assureur et même montant : pas un doublon', () async {
    await models.save(_pno());
    await models.save(_pno(id: 'pno2'));
    expect(await service.run(DateTime(2026, 1, 31)), 2);
    expect(duplicatePairs(await expenses.getAll()), isEmpty);
  });
}
