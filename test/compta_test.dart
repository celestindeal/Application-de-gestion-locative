import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/entity.dart';
import 'package:gestion_locative/data/settings_repository.dart';
import 'package:gestion_locative/data/sync/sync_config.dart';
import 'package:gestion_locative/data/sync/sync_queue.dart';
import 'package:gestion_locative/data/sync/sync_remote.dart';
import 'package:gestion_locative/data/sync/sync_service.dart';
import 'package:gestion_locative/data/sync/synced_repository.dart';
import 'package:gestion_locative/modules/comptabilite/ledger_service.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_build.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_reports.dart';
import 'package:gestion_locative/modules/comptabilite/logic/opening_import.dart';
import 'package:gestion_locative/modules/comptabilite/models/accounting_book.dart';
import 'package:gestion_locative/modules/comptabilite/models/journal_entry.dart';
import 'package:gestion_locative/modules/depenses/logic/journal_import.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/depenses/models/expense_category.dart';
import 'package:gestion_locative/modules/financement/loan_tracking.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/financement/models/loan_operation.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sembast/sembast_memory.dart';

import 'sync_test.dart' show FakeRemote, FakeServer;

// Données fictives.
final _start = DateTime(2026);
final _today = DateTime(2026, 6, 30);

final _own = Company(
  id: 'moi',
  name: 'Nom propre',
  kind: CompanyKind.personal,
  managerName: 'Alex Martin',
);
final _sci = Company(id: 'moi', name: 'SCI Test', kind: CompanyKind.sciIs);

AccountingBook _book({
  bool sci = false,
  List<OpeningLine> opening = const [],
  AcquisitionFees? fees,
  bool done = true,
}) => AccountingBook(
  id: 'moi',
  regime: sci ? BookRegime.sciIs : BookRegime.lmnpReel,
  treasury: sci ? TreasuryMode.banque512 : TreasuryMode.exploitant108,
  startDate: _start,
  ownerName: 'Alex Martin',
  acquisitionFees: fees,
  openingDone: done,
  opening: opening,
);

final _building = Building(id: 'b', companyId: 'moi', name: 'Tilleuls');
Property _lot({bool furnished = true}) =>
    Property(id: 'p', name: 'T2', buildingId: 'b', furnished: furnished);
Lease _lease({int deposit = 0, DateTime? received}) => Lease(
  id: 'l',
  propertyId: 'p',
  tenantIds: const ['t'],
  startDate: DateTime(2025, 2),
  rentCents: 50000,
  chargesCents: 5000,
  depositCents: deposit,
  depositReceivedOn: received,
);

RentPayment _rent({
  int month = 2,
  int year = 2026,
  int paid = 55000,
  DateTime? on,
}) => RentPayment(
  id: 'r$year$month',
  leaseId: 'l',
  propertyId: 'p',
  year: year,
  month: month,
  rentCents: 50000,
  chargesCents: 5000,
  paidCents: paid,
  paymentDate: on ?? DateTime(year, month, 5),
  receiptNumber: '',
);

Expense _expense(
  String id,
  int cents, {
  ExpenseCategory category = ExpenseCategory.entretien,
  DateTime? invoice,
  DateTime? paid,
  bool unpaid = false,
  PayerKind payer = PayerKind.entite,
  String payerName = '',
  String opening = '',
  List<ExpenseLine>? lines,
  String building = 'b',
}) => Expense(
  id: id,
  companyId: 'moi',
  supplier: 'Fournisseur',
  invoiceDate: invoice ?? DateTime(2026, 3, 1),
  paymentDate: unpaid ? null : paid ?? invoice ?? DateTime(2026, 3, 1),
  totalCents: cents,
  payer: payer,
  payerName: payerName,
  noReceiptReason: 'Test',
  openingLineId: opening,
  state: ExpenseState.validee,
  lines:
      lines ??
      [
        ExpenseLine(
          category: category,
          buildingId: building,
          amountCents: cents,
        ),
      ],
);

LedgerSources _sources({
  bool sci = false,
  AccountingBook? book,
  List<Expense> expenses = const [],
  List<Lease>? leases,
  List<RentPayment> payments = const [],
  List<Loan> loans = const [],
  List<LoanOperation> operations = const [],
  List<JournalEntry> validated = const [],
  List<JournalEntry> manual = const [],
  Set<String> accepted = const {},
  bool furnished = true,
}) => LedgerSources(
  company: sci ? _sci : _own,
  book: book ?? _book(sci: sci),
  today: _today,
  buildings: [_building],
  lots: [_lot(furnished: furnished)],
  expenses: expenses,
  leases: leases ?? (payments.isEmpty ? const [] : [_lease()]),
  payments: payments,
  loans: loans,
  operations: operations,
  validated: validated,
  manual: manual,
  accepted: accepted,
);

/// « 606100 D100 C0 » par ligne, trié.
List<String> _flat(JournalEntry e) => [
  for (final l in e.lines)
    '${l.account} ${l.debitCents > 0 ? 'D${l.debitCents}' : 'C${l.creditCents}'}',
]..sort();

int _balance(Iterable<JournalEntry> l, String account) =>
    trialBalance(l)
        .where((b) => b.account == account)
        .firstOrNull
        ?.balanceCents ??
    0;

OpeningLine _open(
  String id,
  String account, {
  int d = 0,
  int c = 0,
  String label = '',
  String? loan,
}) => OpeningLine(
  id: id,
  account: account,
  debitCents: d,
  creditCents: c,
  label: label,
  loanId: loan,
);

JournalEntry _manual(String id, List<EntryLine> lines) => JournalEntry(
  id: id,
  companyId: 'moi',
  fiscalYear: 2026,
  journal: JournalCode.od,
  date: DateTime(2026, 4, 1),
  label: 'Essai',
  lines: lines,
  origin: EntryOrigin.manuelle,
  originId: id,
);

final _balanced = [
  const EntryLine(account: '615200', debitCents: 100),
  const EntryLine(account: '108000', creditCents: 100),
];

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  group('Dépenses LMNP', () {
    test('une écriture au paiement, contrepartie selon le payeur', () {
      final b = buildLedger(
        _sources(
          expenses: [
            _expense('a', 1000),
            _expense(
              'b',
              2000,
              payer: PayerKind.personne,
              payerName: 'alex martin',
            ),
            _expense(
              'c',
              3000,
              payer: PayerKind.personne,
              payerName: 'Camille Roy',
            ),
            _expense('d', 4000, unpaid: true),
            _expense('e', 5000, paid: DateTime(2026, 12, 1)),
          ],
        ),
      );
      expect(b.issues, isEmpty);
      expect(b.drafts.map(_flat), [
        ['108000 C1000', '615200 D1000'],
        ['108000 C2000', '615200 D2000'],
        ['467000 C3000', '615200 D3000'],
      ]);
    });

    test('ligne négative (fonds ALUR remboursé) au crédit', () {
      final e = buildLedger(
        _sources(
          expenses: [
            _expense(
              'a',
              15000,
              lines: const [
                ExpenseLine(
                  category: ExpenseCategory.entretien,
                  buildingId: 'b',
                  amountCents: 20000,
                ),
                ExpenseLine(
                  category: ExpenseCategory.syndicAlur,
                  buildingId: 'b',
                  amountCents: -5000,
                ),
              ],
            ),
          ],
        ),
      ).drafts.single;
      expect(_flat(e), ['108000 C15000', '614100 C5000', '615200 D20000']);
      expect(e.problem, isNull);
    });

    test('cas non couverts : bloqués, jamais inventés', () {
      LedgerIssue only(Expense e, {AcquisitionFees? fees}) {
        final b = buildLedger(
          _sources(
            book: _book(fees: fees),
            expenses: [e],
          ),
        );
        expect(b.drafts, isEmpty);
        return b.issues.single;
      }

      only(_expense('a', 1, category: ExpenseCategory.amende));
      only(_expense('a', 1, category: ExpenseCategory.achatNotaire));
      only(
        _expense('a', 1, category: ExpenseCategory.achatNotaire),
        fees: AcquisitionFees.immobilisation,
      );
      only(_expense('a', 1, building: 'autre'));
      expect(
        only(_expense('a', 1, invoice: DateTime(2025, 12), paid: _today)).kind,
        IssueKind.rattacher,
      );
      expect(
        buildLedger(
          _sources(
            book: _book(fees: AcquisitionFees.charges),
            expenses: [
              _expense('a', 1, category: ExpenseCategory.achatNotaire),
            ],
          ),
        ).drafts,
        hasLength(1),
      );
    });

    test('dépense personnelle payée du compte personnel : rien', () {
      final b = buildLedger(
        _sources(
          expenses: [_expense('a', 100, category: ExpenseCategory.personnelle)],
        ),
      );
      expect(b.drafts, isEmpty);
      expect(b.issues, isEmpty);
    });
  });

  group('Soldes de départ', () {
    final opening = [
      _open('t', '211500', d: 1000000),
      _open('h', '408100', c: 180000, label: 'Honoraires à payer'),
      _open('i', '168840', c: 30000, loan: 'x'),
      _open('k', '101000', c: 790000),
    ];

    test('T5 : équilibrés, repris tels quels', () {
      final b = buildLedger(_sources(book: _book(opening: opening)));
      final an = b.drafts.first;
      expect(an.journal, JournalCode.an);
      expect((an.debitCents, an.creditCents), (1000000, 1000000));
      // Intérêts courus contre-passés à l'ouverture.
      expect(_flat(b.drafts[1]), ['168840 D30000', '661160 C30000']);
      expect(_balance(b.drafts, '168840'), 0);
    });

    test('déséquilibrés : aucune écriture', () {
      final b = buildLedger(
        _sources(book: _book(opening: [_open('t', '211500', d: 1)])),
      );
      expect(b.drafts, isEmpty);
      expect(b.issues.single.id, 'ouverture');
    });

    test('T6 : facture 2025 payée en 4 fois, 0 € de charge en 2026', () {
      final pays = [
        for (var i = 1; i <= 4; i++)
          _expense(
            'h$i',
            45000,
            category: ExpenseCategory.comptable,
            invoice: DateTime(2026, i, 22),
            opening: 'h',
          ),
      ];
      final b = buildLedger(
        _sources(
          book: _book(opening: opening),
          expenses: pays,
        ),
      );
      expect(_balance(b.drafts, '408100'), 0);
      expect(_balance(b.drafts, '622600'), 0);
      expect(b.issues.where((i) => i.kind == IssueKind.solder), isEmpty);
      // Un cinquième paiement est bien une charge de l'année.
      final more = buildLedger(
        _sources(
          book: _book(opening: opening),
          expenses: [
            ...pays,
            _expense(
              'h5',
              45000,
              category: ExpenseCategory.comptable,
              invoice: DateTime(2026, 5, 22),
              opening: 'h',
            ),
          ],
        ),
      );
      expect(_balance(more.drafts, '408100'), 0);
      expect(_balance(more.drafts, '622600'), 45000);
    });

    test('dette non soldée : signalée', () {
      final b = buildLedger(_sources(book: _book(opening: opening)));
      expect(b.issues.single.kind, IssueKind.solder);
    });

    test('lecture d’un tableau collé', () {
      final r = parseOpening(
        'Compte\tDébit\tCrédit\n'
        '211500 Terrains (A 6 000 ; B 2 500)\t8 500,00\t\n'
        '164000 Prêt A\t\t41 200,50\n'
        '999999 Inconnu\t1,00\t\n'
        '**Total**\t8 500,00\t41 200,50\n',
      );
      expect(r.lines.map((l) => (l.account, l.debitCents, l.creditCents)), [
        ('211500', 850000, 0),
        ('164000', 0, 4120050),
      ]);
      expect(r.unread, hasLength(1));
    });
  });

  group('Loyers', () {
    test('loyer et charges séparés, paiement partiel au prorata', () {
      final b = buildLedger(
        _sources(payments: [_rent(), _rent(month: 3, paid: 27500)]),
      );
      expect(b.drafts.map(_flat), [
        ['108000 D55000', '706100 C50000', '706200 C5000'],
        ['108000 D27500', '706100 C25000', '706200 C2500'],
      ]);
    });

    test('dépôt encaissé avec le premier loyer : mis à part', () {
      final b = buildLedger(
        _sources(
          leases: [_lease(deposit: 120000)],
          payments: [_rent(paid: 175000)],
        ),
      );
      expect(_flat(b.drafts.single), [
        '108000 D175000',
        '165000 C120000',
        '706100 C50000',
        '706200 C5000',
      ]);
    });

    test('dépôt reçu avant la reprise mais absent du bilan : proposé', () {
      final b = buildLedger(
        _sources(
          leases: [_lease(deposit: 120000, received: DateTime(2025, 2))],
        ),
      );
      final i = b.issues.single;
      expect(i.kind, IssueKind.proposer);
      final entry = i.suggestion!.asManual('m');
      expect(_flat(entry), ['108000 D120000', '165000 C120000']);
      final after = buildLedger(
        _sources(
          leases: [_lease(deposit: 120000, received: DateTime(2025, 2))],
          manual: [entry],
        ),
      );
      expect(after.issues, isEmpty);
      expect(after.drafts, hasLength(1));
    });

    test('trop-perçu, loyer d’avant, location vide : à vérifier', () {
      expect(
        buildLedger(_sources(payments: [_rent(paid: 60000)])).drafts,
        isEmpty,
      );
      final old = _rent(year: 2025, month: 11, on: DateTime(2026, 2, 1));
      expect(
        buildLedger(_sources(payments: [old])).issues.single.kind,
        IssueKind.confirmer,
      );
      expect(
        buildLedger(
          _sources(payments: [old], accepted: {'loyer-anterieur:${old.id}'}),
        ).drafts,
        hasLength(1),
      );
      expect(
        buildLedger(_sources(payments: [_rent()], furnished: false)).drafts,
        isEmpty,
      );
    });
  });

  group('Emprunts', () {
    final loan = Loan(
      id: 'x',
      label: 'Prêt',
      companyId: 'moi',
      buildingId: 'b',
      principalCents: 5000000,
      annualRatePct: 3,
      insuranceRatePct: 0.36,
      startDate: DateTime(2025, 7, 5),
    );
    final book = _book(
      opening: [
        _open('l', '164000', c: 4900000, loan: 'x'),
        _open('c', '101000', d: 4900000),
      ],
    );

    test('échéances à confirmer, une par mois, jamais deux fois', () {
      final p = pendingInstallments(
        loan,
        const [],
        from: _start,
        until: _today,
      );
      expect(p, hasLength(6));
      expect(p.every((o) => o.insuranceCents == 1500), isTrue);
      expect(
        pendingInstallments(loan, p, from: _start, until: _today),
        isEmpty,
      );
      expect(
        pendingInstallments(
          loan,
          const [],
          from: _start,
          until: _today,
          withoutInsurance: {2026 * 12 + 1},
        ).first.insuranceCents,
        0,
      );
      final b = buildLedger(_sources(book: book, loans: [loan]));
      expect(b.issues.single.id, 'echeances:x');
    });

    test('le réel est comptabilisé, même sans capital remboursé', () {
      final ops = [
        LoanOperation(
          id: 'o1',
          loanId: 'x',
          date: DateTime(2026, 1, 5),
          interestCents: 21000,
        ),
        LoanOperation(
          id: 'o2',
          loanId: 'x',
          date: DateTime(2026, 2, 5),
          interestCents: 12900,
          principalCents: 16100,
          insuranceCents: 1600,
        ),
        LoanOperation(
          id: 'o3',
          loanId: 'x',
          date: DateTime(2026, 3, 5),
          capitalizedCents: 5000,
        ),
        LoanOperation(
          id: 'o4',
          loanId: 'x',
          kind: LoanOperationKind.deblocage,
          date: DateTime(2026, 4, 5),
          principalCents: 100000,
        ),
      ];
      final b = buildLedger(
        _sources(book: book, loans: [loan], operations: ops),
      );
      final em = b.drafts.where((e) => e.origin == EntryOrigin.emprunt);
      expect(em.map(_flat), [
        ['108000 C21000', '661160 D21000'],
        ['108000 C30600', '164000 D16100', '616800 D1600', '661160 D12900'],
        ['164000 C5000', '661160 D5000'],
        ['108000 D100000', '164000 C100000'],
      ]);
      final real = realRemaining(4900000, ops, from: _start, at: _today);
      expect(real, 4900000 - 16100 + 5000 + 100000);
      expect(-_balance(b.drafts, '164000'), real);
    });

    test('lignes de prêt du journal rapprochées par mois', () {
      final rows = parseJournal(
        '05/01/2026\tBanque – Intérêts Tilleuls\t128,00 €\tCharge\n'
        '05/01/2026\tBanque – Remboursement capitale Tilleuls\t152,00 €\tNon\n'
        '05/02/2026\tBanque – Intérêts Tilleuls\t129,00 €\tCharge\n'
        '05/02/2026\tBanque – Intérêts Marronniers\t10,00 €\tCharge\n',
      );
      final other = Loan(id: 'y', label: 'Autre', startDate: _start);
      final r = matchLoanRows(rows, [
        (loan: loan, text: 'Tilleuls'),
        (loan: other, text: 'Platanes'),
      ]);
      expect(r.operations.map((o) => (o.interestCents, o.principalCents)), [
        (12800, 15200),
        (12900, 0),
      ]);
      expect(r.unmatched, hasLength(1));
      expect(r.operations.first.id, LoanOperation.monthId('x', _start));
    });

    test('tableau de la banque prioritaire', () {
      final rows = parseBankSchedule(
        'N°\tDate\tCapital restant dû\tIntérêts\tCapital amorti\tAssurance\n'
        '1\t05/01/2026\t47 000,00\t128,00\t152,00\t16,00\n'
        '2\t05/02/2026\t46 800,00\t129,00\t153,00\t16,00\n',
      );
      final l = Loan.fromJson(loan.withSchedule(rows).toJson());
      expect(l.expected, rows);
      expect(l.remainingAt(DateTime(2026, 1, 6)), 5000000 - 15200);
      expect(() => parseBankSchedule('a\tb'), throwsFormatException);
    });
  });

  group("SCI à l'IS", () {
    test('facture puis paiement, associé en compte courant', () {
      final b = buildLedger(
        _sources(
          sci: true,
          expenses: [
            _expense('a', 1000, paid: DateTime(2026, 4, 2)),
            _expense(
              'b',
              2000,
              category: ExpenseCategory.meubles,
              payer: PayerKind.personne,
              payerName: 'Alex',
              paid: DateTime(2026, 4, 3),
            ),
            _expense('c', 3000, unpaid: true),
          ],
        ),
      );
      expect(b.issues, isEmpty);
      expect(b.drafts.map(_flat), [
        ['401000 C1000', '615200 D1000'],
        ['218400 D2000', '404000 C2000'],
        ['401000 C3000', '615200 D3000'],
        ['401000 D1000', '512000 C1000'],
        ['404000 D2000', '455000 C2000'],
      ]);
    });

    test('loyer appelé chaque mois, puis encaissé', () {
      final b = buildLedger(_sources(sci: true, payments: [_rent()]));
      expect(
        b.drafts.where((e) => e.origin == EntryOrigin.appelLoyer),
        hasLength(6),
      );
      expect(_balance(b.drafts, '411000'), 5 * 55000);
    });

    test('loyer d’avant la reprise : solde la créance, sinon bloqué', () {
      final old = _rent(year: 2025, month: 12, on: DateTime(2026, 1, 8));
      LedgerBuild build(List<OpeningLine> opening) => buildLedger(
        _sources(
          sci: true,
          book: _book(sci: true, opening: opening),
          leases: [_lease()],
          payments: [old],
        ),
      );
      final none = build(const []);
      expect(none.issues.single.id, 'loyer:${old.id}');
      expect(none.drafts.where((e) => e.origin == EntryOrigin.loyer), isEmpty);
      final settled = build([
        _open('c', '411000', d: 55000),
        _open('k', '101000', c: 55000),
      ]);
      expect(settled.issues, isEmpty);
      expect(_balance(settled.drafts, '411000'), 6 * 55000);
    });

    test('compte courant débiteur : signalé', () {
      final b = buildLedger(
        _sources(
          sci: true,
          manual: [
            _manual('m', const [
              EntryLine(
                account: '455000',
                auxId: 'alex',
                auxLabel: 'Alex',
                debitCents: 100,
              ),
              EntryLine(account: '512000', creditCents: 100),
            ]),
          ],
        ),
      );
      expect(b.issues.single.id, 'associe:alex');
    });

    test('régime non géré : bloqué', () {
      final b = buildLedger(
        LedgerSources(
          company: Company(id: 'moi', name: 'S', kind: CompanyKind.sciIr),
          book: _book(sci: true),
          today: _today,
        ),
      );
      expect(b.drafts, isEmpty);
      expect(b.issues.single.id, 'regime');
    });
  });

  test('la somme des résultats par bien égale celui de l’entité', () {
    final b = buildLedger(
      _sources(
        payments: [_rent()],
        expenses: [
          _expense('a', 1234),
          _expense(
            'b',
            999,
            lines: const [
              ExpenseLine(
                category: ExpenseCategory.comptable,
                general: true,
                amountCents: 999,
              ),
            ],
          ),
        ],
      ),
    );
    final r = summarize(b.drafts);
    expect(r.total.resultCents, 55000 - 1234 - 999);
    expect(
      r.places.values.fold(0, (s, p) => s + p.resultCents),
      r.total.resultCents,
    );
    expect(journalCsv(b.drafts, (_) => ''), contains('"12,34"'));
  });

  group('Validation', () {
    late FakeServer server;
    setUp(() => server = FakeServer());

    test('écriture déséquilibrée ou déjà validée : refusée en base', () async {
      final d = await _Device.create(server, 'a');
      expect(
        () => d.manual.save(
          _manual('m', const [
            EntryLine(account: '615200', debitCents: 100),
            EntryLine(account: '108000', creditCents: 99),
          ]),
        ),
        throwsA(isA<RefusedException>()),
      );
      await d.manual.save(_manual('m', _balanced));
      expect(await d.service.validate('moi'), 1);
      final e = (await d.entries.getAll()).single;
      expect(() => d.entries.save(e), throwsA(isA<RefusedException>()));
      expect(() => d.entries.delete(e.id), throwsA(isA<RefusedException>()));
      // Une restauration n'efface rien de validé.
      await d.entries.replaceAll(const []);
      expect(await d.entries.getAll(), hasLength(1));
    });

    test('hors ligne : rien n’est validé', () async {
      final d = await _Device.create(server, 'a');
      await d.manual.save(_manual('m', _balanced));
      server.online = false;
      await expectLater(
        d.service.validate('moi'),
        throwsA(isA<SyncException>()),
      );
      expect(await d.entries.getAll(), isEmpty);
    });

    test('deux appareils en même temps : sans trou ni double', () async {
      final a = await _Device.create(server, 'a');
      for (var i = 0; i < 6; i++) {
        await a.expenses.save(_expense('e$i', 100 + i));
      }
      await a.sync.syncNow();
      final b = await _Device.create(server, 'b');
      expect(await b.expenses.getAll(), hasLength(6));
      final done = await Future.wait([
        a.service.validate('moi'),
        b.service.validate('moi'),
      ]);
      expect(done[0] + done[1], 6);
      await a.sync.syncNow();
      await b.sync.syncNow();
      for (final d in [a, b]) {
        final all = await d.entries.getAll();
        expect(all.map((e) => e.number).toList()..sort(), [1, 2, 3, 4, 5, 6]);
        expect(all.map((e) => e.originId).toSet(), hasLength(6));
      }
      expect((await a.expenses.getAll()).every((e) => e.isLocked), isTrue);
    });

    test('contre-passation : la dépense se corrige et repart', () async {
      final d = await _Device.create(server, 'a');
      await d.expenses.save(_expense('e', 100));
      await d.service.validate('moi');
      final first = (await d.entries.getAll()).single;
      await d.service.reverse(first, reason: 'Erreur', date: _today);
      var all = await d.entries.getAll();
      expect(trialBalance(all).every((b) => b.balanceCents == 0), isTrue);
      expect((await d.expenses.getAll()).single.isLocked, isFalse);
      await expectLater(
        d.service.reverse(first, reason: 'Encore', date: _today),
        throwsA(isA<SyncException>()),
      );
      await d.expenses.save(_expense('e', 250));
      expect(await d.service.validate('moi'), 1);
      all = await d.entries.getAll();
      expect(all.map((e) => e.number).toList()..sort(), [1, 2, 3]);
      expect(_balance(all, '615200'), 250);
    });

    test('source modifiée après validation : écart signalé', () async {
      final d = await _Device.create(server, 'a');
      await d.expenses.save(_expense('e', 100));
      await d.service.validate('moi');
      final b = buildLedger(
        _sources(
          expenses: [_expense('e', 120)],
          validated: await d.entries.getAll(),
        ),
      );
      expect(b.drafts, isEmpty);
      expect(b.issues.single.kind, IssueKind.ecart);
    });
  });
}

/// Un appareil complet : base locale, synchro et validation.
class _Device {
  _Device(this.expenses, this.manual, this.entries, this.sync, this.service);
  final SyncedRepository<Expense> expenses;
  final SyncedRepository<JournalEntry> manual;
  final SyncedRepository<JournalEntry> entries;
  final SyncService sync;
  final LedgerService service;

  static int _n = 0;

  static Future<_Device> create(FakeServer server, String name) async {
    final db = await newDatabaseFactoryMemory().openDatabase('$name${_n++}');
    final queue = SyncQueue(db);
    final expenses = expenseType.createRepository(db, queue);
    final manual = manualEntryType.createRepository(db, queue);
    final entries = journalEntryType.createRepository(db, queue);
    final sync = SyncService(
      config: SyncConfigRepository(db),
      queue: queue,
      repositories: <SyncType, SyncedRepository<Entity>>{
        expenseType.sync: expenses,
        manualEntryType.sync: manual,
        journalEntryType.sync: entries,
      },
      settings: SettingsRepository(db, queue),
      remoteFactory: (c) => FakeRemote(server, c.key, c.deviceId),
    );
    await sync.connect('https://serveur.example', server.key);
    return _Device(
      expenses,
      manual,
      entries,
      sync,
      LedgerService(
        sync: sync,
        entries: entries,
        manual: manual,
        expenses: expenses,
        load: (_) async => _sources(
          expenses: await expenses.getAll(),
          manual: await manual.getAll(),
          validated: await entries.getAll(),
        ),
      ),
    );
  }
}
