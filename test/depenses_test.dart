import 'package:gestion_locative/modules/depenses/expense_export.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/sembast_repository.dart';
import 'package:gestion_locative/domain/compta/allocation.dart';
import 'package:gestion_locative/modules/annuaire/models/contact.dart';
import 'package:gestion_locative/modules/charges/models/charge.dart';
import 'package:gestion_locative/modules/depenses/expense_migration.dart';
import 'package:gestion_locative/modules/depenses/logic/capital_assistant.dart';
import 'package:gestion_locative/modules/depenses/logic/duplicates.dart';
import 'package:gestion_locative/modules/depenses/logic/expense_views.dart';
import 'package:gestion_locative/modules/depenses/logic/facturx.dart';
import 'package:gestion_locative/modules/depenses/logic/journal_import.dart';
import 'package:gestion_locative/modules/depenses/logic/missing_charges.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/depenses/models/expense_category.dart';
import 'package:gestion_locative/modules/depenses/models/receipt.dart';
import 'package:gestion_locative/modules/depenses/models/recurring_expense.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/travaux/models/work_expense.dart';
import 'package:gestion_locative/modules/travaux/models/work_project.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sembast/sembast_memory.dart';

// Données fictives : les vraies restent hors du dépôt (tests/reels/).

Expense _expense(
  String id,
  ExpenseCategory? category,
  int cents,
  DateTime date, {
  String? building = 'lilas',
  String supplier = 'Assureur',
  List<String> receipts = const [],
}) => Expense(
  id: id,
  companyId: 'sci',
  supplier: supplier,
  invoiceDate: date,
  paymentDate: date,
  totalCents: cents,
  lines: [
    ExpenseLine(category: category, buildingId: building, amountCents: cents),
  ],
  receiptIds: receipts,
);

const _buildings = <ExpectedBuilding>[
  (id: 'lilas', name: 'Lilas', companyId: 'sci', ownedSince: null),
  (id: 'gare', name: 'Gare', companyId: 'sci', ownedSince: null),
];

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'fr_FR';
    await initializeDateFormatting('fr_FR');
  });

  group('T1 et T2 : ventilation', () {
    test('taxe foncière : frais de gestion au prorata des cotisations', () {
      final due = allocatePropertyTax([
        (totalCents: 40000, wasteCents: 6000),
        (totalCents: 60000, wasteCents: 9000),
      ], 3001);
      expect(due, [41200, 61801]);
      expect(due.reduce((a, b) => a + b), 103001);
    });

    test('la somme des parts est toujours exacte', () {
      for (final total in [1, 100, 9999, -5698]) {
        for (final w in <List<num>>[
          [1, 1, 1],
          [33.3, 12, 54.7],
          [0, 5],
        ]) {
          expect(allocate(total, w).fold<int>(0, (a, b) => a + b), total);
        }
      }
      expect(allocate(100, [1, 1, 1]), [34, 33, 33]);
      expect(() => allocate(100, [0, 0]), throwsArgumentError);
    });

    test('appel de syndic : ALUR à part, remboursement en moins', () {
      const usual = SyndicCall(
        currentCents: 20000,
        alurCents: 1000,
        recoverableCents: 8000,
      );
      expect(usual.check(21000), isNull);
      expect(usual.alurMovementCents, 1000);
      expect(usual.check(21001), isNotNull);

      const works = SyndicCall(worksCents: 30000, alurRefundCents: 7500);
      expect(works.check(22500), isNull);
      expect(works.alurMovementCents, -7500);
      expect(
        const SyndicCall(currentCents: 100, recoverableCents: 200).check(100),
        isNotNull,
      );
    });
  });

  group('T3 : il manque peut-être', () {
    List<MissingCharge> find(List<Expense> e, DateTime today) =>
        findMissingCharges(
          year: 2026,
          today: today,
          expenses: e,
          buildings: _buildings,
        );
    MissingCharge? of(List<MissingCharge> l, ExpenseCategory c) =>
        l.where((m) => m.category == c).firstOrNull;

    test('mois sans assurance et absence de CFE', () {
      final expenses = [
        for (final m in [1, 4, 5, 6, 7, 8, 9])
          _expense(
            'e$m',
            ExpenseCategory.assuranceEmprunteur,
            1200,
            DateTime(2026, m, 5),
            building: null,
          ),
        for (var m = 1; m <= 9; m++)
          _expense(
            'p$m',
            ExpenseCategory.assurancePno,
            2000,
            DateTime(2026, m, 5),
            building: null,
          ),
      ];
      final missing = find(expenses, DateTime(2026, 12, 31));
      expect(of(missing, ExpenseCategory.assuranceEmprunteur)!.months, [
        2,
        3,
        10,
        11,
        12,
      ]);
      expect(of(missing, ExpenseCategory.assurancePno)!.months, [10, 11, 12]);
      expect(of(missing, ExpenseCategory.cfe), isNotNull);
      // Le 3 décembre, le paiement du 5 n'est pas encore en retard.
      expect(
        of(
          find(expenses, DateTime(2026, 12, 3)),
          ExpenseCategory.assurancePno,
        )!.months,
        [10, 11],
      );
    });

    test('taxe foncière : par immeuble, une fois répartie', () {
      final day = DateTime(2026, 12, 1);
      final one = _expense(
        't',
        ExpenseCategory.taxeFonciere,
        50000,
        DateTime(2026, 10, 10),
      );
      final missing = find([
        one,
      ], day).where((m) => m.category == ExpenseCategory.taxeFonciere);
      expect(missing.single.building!.id, 'gare');
      expect(
        of(
          find([
            _expense(
              't',
              ExpenseCategory.taxeFonciere,
              90000,
              DateTime(2026, 10, 10),
              building: null,
            ),
          ], day),
          ExpenseCategory.taxeFonciere,
        ),
        isNull,
      );
    });

    test('syndic : appels attendus selon l\'année précédente', () {
      final calls = [
        for (final m in [3, 6, 9, 12])
          _expense(
            'a$m',
            ExpenseCategory.syndicCourant,
            30000,
            DateTime(2025, m, 20),
          ),
        _expense(
          'b',
          ExpenseCategory.syndicCourant,
          30000,
          DateTime(2026, 3, 20),
        ),
      ];
      final m = of(
        find(calls, DateTime(2026, 9, 30)),
        ExpenseCategory.syndicCourant,
      )!;
      expect(m.message, contains('1 appel'));
      expect(m.building!.id, 'lilas');
    });
  });

  group('T4 : doublons', () {
    final day = DateTime(2025, 6, 25);
    final a = _expense('a', null, 2004, day, supplier: 'Station Nord');

    test('même entité, montant, fournisseur proche, trois jours', () {
      Expense other(String s, int c, int d) =>
          _expense('b', null, c, DateTime(2025, 6, d), supplier: s);
      expect(findDuplicates(a, [other('STATION  NORD', 2004, 25)]).length, 1);
      expect(findDuplicates(a, [other('Station Nord', 2004, 28)]).length, 1);
      expect(findDuplicates(a, [other('Station Nord', 2004, 29)]), isEmpty);
      expect(findDuplicates(a, [other('Station Nord', 2005, 25)]), isEmpty);
      expect(findDuplicates(a, [other('Boulangerie', 2004, 25)]), isEmpty);
      expect(
        findDuplicates(a, [
          other('Station Nord', 2004, 25).copyWith(state: ExpenseState.annulee),
        ]),
        isEmpty,
      );
    });

    test('même fichier, même si tout le reste diffère', () {
      Receipt r(String id) => Receipt(
        id: id,
        fileName: '$id.pdf',
        mimeType: 'application/pdf',
        sha256: 'abc',
      );
      final x = _expense('x', null, 100, day, receipts: ['r1']);
      final y = _expense(
        'y',
        null,
        200,
        DateTime(2026),
        supplier: 'Autre',
        receipts: ['r2'],
      );
      final receipts = {'r1': r('r1'), 'r2': r('r2')};
      expect(findDuplicates(x, [y], receipts: receipts), [y]);
      expect(duplicatePairs([x, y], receipts: receipts).length, 1);
    });
  });

  test('assistant : remplacement au-dessus du seuil, le choix reste', () {
    final d = DateTime(2026, 7, 1);
    final repair = adviseCapital(
      CapitalAnswer.repair,
      unitCents: 60000,
      date: d,
    )!;
    expect(repair.capitalized, isFalse);
    expect(repair.warning, isNotNull);
    CapitalAdvice? item(int? c) =>
        adviseCapital(CapitalAnswer.equipment, unitCents: c, date: d);
    expect(item(50000)!.capitalized, isFalse);
    expect(item(50001)!.capitalized, isTrue);
    expect(item(null), isNull);
    expect(
      adviseCapital(
        CapitalAnswer.initialEquipment,
        unitCents: 1000,
        date: d,
      )!.capitalized,
      isTrue,
    );
  });

  group('Import du journal', () {
    const names = <BuildingName>[
      (id: 'lilas', text: '12 rue des Lilas Lyon'),
      (id: 'gare', text: 'Immeuble Gambetta Lyon'),
    ];
    const journal =
        'Total\t\t1 234,00\n'
        'Date\tFournisseur\tMontant\tAffectation\tFacture\tRemboursement\n'
        '05/09/2026\tBanque – Intérêts Lilas\t125,33\u00A0€\tCharge\n'
        '05/09/2026\tBanque – Remboursement capitale Lilas\t170,00 €\tNon déductible \n'
        '05/09/2026\tLoyer Lilas\t700,00 €\tRevenue\n'
        '05/09/2026\tAxa – Assurance habitation\t1\u202F024,81 €\tCharge \tContrat Lilas.pdf\n'
        '12/09/2026\t Taxes foncières\t900,00 €\tCharge\n'
        '14/09/2026\tBrico – Travaux\t20,04 €\tImmobilisation\tb.pdf\tRemboursé\n'
        '14/09/2026\tBrico – Travaux\t20,04 €\tImmobilisation\tb.pdf\tRemboursé\n'
        '22/09/2026\tCabinet Dupont\t495,00 €\n'
        '31/02/2026\tDate impossible\t10,00 €\tCharge\n'
        '05/09/2025\tAncien\t10,00 €\tCharge\n';

    JournalImport read() => buildImport(
      parseJournal(journal),
      companyId: 'sci',
      buildings: names,
      year: 2026,
    );

    test('nettoie, écarte prêts et loyers, signale l\'illisible', () {
      final r = read();
      expect(r.loans.length, 2);
      expect(r.revenues.length, 1);
      expect(r.unreadable.single.supplier, 'Date impossible');
      expect(r.expenses.length, 5);
      final axa = r.expenses.first;
      expect(axa.supplier, 'Axa');
      expect(axa.label, 'Assurance habitation');
      expect(axa.totalCents, 102481);
      expect(axa.lines.single.category, ExpenseCategory.assurancePno);
      expect(axa.lines.single.buildingId, 'lilas');
      expect(axa.state, ExpenseState.aCompleter);
      final tax = r.expenses[1];
      expect(tax.supplier, 'Taxes foncières');
      expect(tax.missing, contains('le bien'));
      // Sans affectation : rien n'est deviné.
      expect(r.expenses.last.missing, contains('la catégorie'));
      expect(r.expenses[2].loanClaim, 'Remboursé');
    });

    test('réimporter ne crée rien ; une ligne répétée est signalée', () {
      final a = read().expenses, b = read().expenses;
      expect(a.map((e) => e.id), b.map((e) => e.id));
      expect(a.map((e) => e.id).toSet().length, a.length);
      expect(duplicatePairs(a).length, 1);
    });

    test('fichier CSV avec guillemets', () {
      final rows = parseJournal(
        'Date,Fournisseur,Montant,Affectation\r\n'
        '05/09/2026,"Dupont, ""père""","1 200,50 €",Charge\r\n',
      );
      expect(rows.single.supplier, 'Dupont, "père"');
      expect(rows.single.amountCents, 120050);
    });
  });

  test('Factur-X : XML compressé lu dans le PDF', () {
    const xml = '''
<rsm:CrossIndustryInvoice xmlns:rsm="r" xmlns:ram="a" xmlns:udt="u">
<rsm:ExchangedDocument><ram:ID>F-42</ram:ID><ram:IssueDateTime>
<udt:DateTimeString format="102">20260903</udt:DateTimeString></ram:IssueDateTime>
</rsm:ExchangedDocument><ram:SellerTradeParty><ram:Name>Plomberie Été</ram:Name>
</ram:SellerTradeParty><ram:GrandTotalAmount>974.03</ram:GrandTotalAmount>
</rsm:CrossIndustryInvoice>''';
    final pdf = Uint8List.fromList([
      ...ascii.encode('%PDF-1.7\n1 0 obj<<>>stream\nrien\nendstream\n2 0 obj'),
      ...ascii.encode('<</Filter/FlateDecode>>stream\r\n'),
      ...const ZLibEncoder().encodeBytes(utf8.encode(xml)),
      ...ascii.encode('\r\nendstream'),
    ]);
    final f = readFacturX(pdf)!;
    expect(f.number, 'F-42');
    expect(f.seller, 'Plomberie Été');
    expect(f.date, DateTime(2026, 9, 3));
    expect(f.totalCents, 97403);
    expect(readFacturX(Uint8List.fromList(ascii.encode('%PDF'))), isNull);
  });

  test('récurrence : fin de mois, date de fin, même identifiant partout', () {
    final r = RecurringExpense(
      id: 'm',
      supplier: 'Axa',
      amountCents: 2000,
      startDate: DateTime(2026, 1, 31),
      endDate: DateTime(2026, 4, 15),
    );
    expect(r.occurrences(DateTime(2026, 12, 31)), [
      DateTime(2026, 1, 31),
      DateTime(2026, 2, 28),
      DateTime(2026, 3, 31),
    ]);
    final e = r.expenseFor(DateTime(2026, 2, 28));
    expect(e.id, r.expenseFor(DateTime(2026, 2, 28)).id);
    expect(e.state, ExpenseState.aCompleter);
    expect(e.linesCents, 2000);
  });

  test('nom du justificatif', () {
    final d = DateTime(2026, 3, 5);
    expect(receiptFileName('A/B', d, '.pdf'), 'A B - 05-03-2026.pdf');
    expect(
      receiptFileName('X', d, '.pdf', taken: {'X - 05-03-2026.pdf'}),
      'X - 05-03-2026-2.pdf',
    );
  });

  group('Reprise des charges et des factures de chantier', () {
    late ExpenseMigration migration;
    var n = 0;

    setUp(() async {
      final db = await newDatabaseFactoryMemory().openDatabase('m${n++}');
      migration = ExpenseMigration(
        expenses: SembastRepository(db, 'expenses', Expense.fromJson),
        charges: SembastRepository(db, 'charges', Charge.fromJson),
        workExpenses: SembastRepository(
          db,
          'work_expenses',
          WorkExpense.fromJson,
        ),
        workProjects: SembastRepository(
          db,
          'work_projects',
          WorkProject.fromJson,
        ),
        buildings: SembastRepository(db, 'buildings', Building.fromJson),
        contacts: SembastRepository(db, 'contacts', Contact.fromJson),
      );
      await migration.buildings.save(
        Building(id: 'b', name: 'Lilas', companyId: 'sci'),
      );
      await migration.workProjects.save(
        WorkProject(id: 'w', buildingId: 'b', name: 'Toit'),
      );
      for (final (i, c) in ChargeCategory.values.indexed) {
        await migration.charges.save(
          Charge(
            id: 'c$i',
            buildingId: 'b',
            category: c,
            amountCents: 1001 + i,
            date: DateTime(2025 + i % 2, 5, 3),
          ),
        );
      }
      for (final (id, kind, status, cents) in [
        ('devis', ExpenseKind.devis, ExpenseStatus.accepte, 50000),
        ('payee', ExpenseKind.facture, ExpenseStatus.paye, 30001),
        ('due', ExpenseKind.facture, ExpenseStatus.aPayer, 12000),
      ]) {
        await migration.workExpenses.save(
          WorkExpense(
            id: id,
            projectId: 'w',
            label: id,
            kind: kind,
            status: status,
            amountCents: cents,
            quoteId: id == 'payee' ? 'devis' : null,
            date: DateTime(2026, 2, 2),
          ),
        );
      }
    });

    test('sans écart au centime, identifiants gardés, relançable', () async {
      final charges = await migration.charges.getAll();
      final works = await migration.workExpenses.getAll();
      final r = await migration.run();
      expect(r.isExact, isTrue);
      expect(r.countBefore, ChargeCategory.values.length + 2);
      expect(r.centsAfter, r.centsBefore);

      final expenses = await migration.expenses.getAll();
      expect(expenses.map((e) => e.id), contains('c0'));
      expect((await migration.run()).countBefore, 0);
      expect((await migration.expenses.getAll()).length, expenses.length);

      // Les bilans et les budgets de chantier ne bougent pas.
      Map<String, Object> sums(List<Charge> l) => {
        for (final c in l) c.id: (c.category, c.amountCents, c.year),
      };
      expect(sums(chargesView(expenses, charges)), sums(charges));
      final before = WorkBudget(expenses: works);
      final after = WorkBudget(expenses: workExpensesView(expenses, works));
      expect(after.committedCents, before.committedCents);
      expect(after.paidCents, before.paidCents);
      expect(after.pendingQuotesCents, before.pendingQuotesCents);
    });

    test('annuler la reprise rend les anciens éléments', () async {
      final before = (await migration.charges.getAll()).length;
      await migration.run();
      await migration.undo();
      expect(await migration.expenses.getAll(), isEmpty);
      expect((await migration.charges.getAll()).length, before);
    });

    test(
      'une dépense annulée ne fait pas revenir l\'ancienne charge',
      () async {
        await migration.run();
        final e = (await migration.expenses.getById('c0'))!;
        final charges = await migration.charges.getAll();
        expect(
          chargesView([
            e.copyWith(state: ExpenseState.annulee),
          ], charges).any((c) => c.id == 'c0'),
          isFalse,
        );
      },
    );
  });

  group('Export et chantiers', () {
    Expense ticket(String id, {String? receipt, bool complete = false}) =>
        Expense(
          id: id,
          companyId: 'c',
          supplier: 'Brico; "Pro"',
          invoiceDate: DateTime(2026, 5, 4),
          paymentDate: DateTime(2026, 5, 4),
          totalCents: 2004,
          payer: complete ? PayerKind.entite : null,
          workProjectId: 'ch',
          lines: const [
            ExpenseLine(
              category: ExpenseCategory.petitEquipement,
              buildingId: 'b',
              amountCents: 2004,
            ),
          ],
          receiptIds: [?receipt],
        );

    test('deux justificatifs de même nom restent tous les deux', () async {
      Receipt r(String id) => Receipt(
        id: id,
        fileName: 'Brico - 04-05-2026.pdf',
        mimeType: 'application/pdf',
        sha256: id,
        size: 1,
      );
      final out = await buildExpensesZip(
        [
          ticket('1', receipt: 'a'),
          ticket('2', receipt: 'b'),
          ticket('3', receipt: 'x'),
        ],
        company: (_) => 'SCI Test',
        place: (_) => 'Immeuble',
        receipts: {'a': r('a'), 'b': r('b'), 'x': r('x')},
        readFile: (id) async => id == 'x'
            ? throw StateError('absent')
            : Uint8List.fromList([id.codeUnitAt(0)]),
      );
      final files = ZipDecoder().decodeBytes(out.zip).files;
      final pdfs = files.where((f) => f.name.endsWith('.pdf')).toList();
      expect(pdfs.map((f) => f.name).toSet(), hasLength(2));
      expect(pdfs.map((f) => f.content.single).toSet(), {97, 98});
      expect(out.missing, hasLength(1));
      final csv = utf8.decode(
        files.firstWhere((f) => f.name == 'depenses.csv').content,
      );
      expect(csv, contains('"Brico; ""Pro"""'));
      expect(csv, contains('"20,04"'));
    });

    test('payer puis « à payer » depuis le chantier', () {
      final paid = withPayment(
        ticket('1', receipt: 'a', complete: true),
        paid: true,
        today: DateTime(2026, 6, 1, 15),
      );
      expect(paid.paymentDate, DateTime(2026, 6, 1));
      expect(paid.state, ExpenseState.validee);
      expect(withPayment(paid, paid: false).paymentDate, isNull);
    });

    test('supprimer un chantier garde la facture', () async {
      final repo = SembastRepository(
        await newDatabaseFactoryMemory().openDatabase('d.db'),
        expenseType.store,
        Expense.fromJson,
      );
      await repo.save(ticket('1'));
      expect(await detachInvoice(repo, '1'), isTrue);
      expect(await detachInvoice(repo, 'devis'), isFalse);
      final e = (await repo.getAll()).single;
      expect(e.workProjectId, isNull);
      expect(e.totalCents, 2004);
    });
  });
}
