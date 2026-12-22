import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/data/entity.dart';
import 'package:gestion_locative/data/settings_repository.dart';
import 'package:gestion_locative/data/sync/sync_config.dart';
import 'package:gestion_locative/data/sync/sync_queue.dart';
import 'package:gestion_locative/data/sync/sync_remote.dart';
import 'package:gestion_locative/data/sync/sync_service.dart';
import 'package:gestion_locative/data/sync/synced_repository.dart';
import 'package:gestion_locative/domain/compta/depreciation.dart';
import 'package:gestion_locative/modules/comptabilite/ledger_service.dart';
import 'package:gestion_locative/modules/comptabilite/logic/closing_checks.dart';
import 'package:gestion_locative/modules/comptabilite/logic/commissioning.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_build.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_reports.dart';
import 'package:gestion_locative/modules/comptabilite/models/accounting_book.dart';
import 'package:gestion_locative/modules/comptabilite/models/fiscal_closing.dart';
import 'package:gestion_locative/modules/comptabilite/models/fixed_asset.dart';
import 'package:gestion_locative/modules/comptabilite/models/journal_entry.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/depenses/models/expense_category.dart';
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

// Données fictives. L'exercice 2025 se clôture depuis juin 2026.
final _today = DateTime(2026, 6, 30);
final _company = Company(
  id: 'moi',
  name: 'Nom propre',
  kind: CompanyKind.personal,
);

AccountingBook _book({
  List<OpeningLine> opening = const [],
  AcquisitionFees? fees = AcquisitionFees.charges,
}) => AccountingBook(
  id: 'moi',
  startDate: DateTime(2025),
  ownerName: 'Alex Martin',
  acquisitionFees: fees,
  openingDone: true,
  opening: opening,
);

Expense _expense(
  String id,
  int cents, {
  ExpenseCategory category = ExpenseCategory.entretien,
  required DateTime on,
  DateTime? paid,
  bool unpaid = false,
  DateTime? from,
  DateTime? to,
}) => Expense(
  id: id,
  companyId: 'moi',
  supplier: 'Fournisseur $id',
  invoiceDate: on,
  paymentDate: unpaid ? null : paid ?? on,
  totalCents: cents,
  payer: PayerKind.entite,
  noReceiptReason: 'Test',
  state: ExpenseState.validee,
  lines: [
    ExpenseLine(
      category: category,
      buildingId: 'b',
      amountCents: cents,
      periodStart: from,
      periodEnd: to,
    ),
  ],
);

LedgerSources _sources({
  AccountingBook? book,
  DateTime? today,
  List<Expense> expenses = const [],
  List<Lease> leases = const [],
  List<RentPayment> payments = const [],
  List<Loan> loans = const [],
  List<LoanOperation> operations = const [],
  List<JournalEntry> manual = const [],
  List<JournalEntry> validated = const [],
  List<FixedAsset> assets = const [],
  List<FiscalClosing>? closings,
  Set<String> accepted = const {},
}) => LedgerSources(
  company: _company,
  book: book ?? _book(),
  today: today ?? _today,
  buildings: [Building(id: 'b', companyId: 'moi', name: 'Tilleuls')],
  lots: [Property(id: 'p', name: 'T2', buildingId: 'b', furnished: true)],
  expenses: expenses,
  leases: leases,
  payments: payments,
  loans: loans,
  operations: operations,
  manual: manual,
  validated: validated,
  assets: assets,
  closings: closings ?? [FiscalClosing(companyId: 'moi', year: 2025)],
  accepted: accepted,
);

int _balance(Iterable<JournalEntry> l, String account) =>
    trialBalance(l)
        .where((b) => b.account == account)
        .fold(0, (t, b) => t + b.balanceCents);

FixedAsset _asset(
  Expense e, {
  String account = '213500',
  int years = 10,
  DateTime? since,
  int? cents,
}) => FixedAsset(
  id: 'i-${e.id}',
  companyId: 'moi',
  buildingId: 'b',
  account: account,
  label: 'Élément ${e.id}',
  valueCents: cents ?? e.totalCents,
  acquiredOn: e.invoiceDate,
  inServiceOn: since ?? DateTime(2025, 7, 1),
  years: years,
  sources: [
    AssetSource(expenseId: e.id, line: 0, amountCents: cents ?? e.totalCents),
  ],
);

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  group('Amortissement', () {
    test('année de 360 jours', () {
      expect(days360(DateTime(2025), DateTime(2025, 12, 31)), 360);
      expect(days360(DateTime(2025, 7), DateTime(2025, 12, 31)), 180);
      expect(days360(DateTime(2024, 2, 1), DateTime(2024, 2, 29)), 30);
      expect(days360(DateTime(2025, 1, 31), DateTime(2025, 1, 31)), 1);
      expect(days360(DateTime(2025, 2, 2), DateTime(2025, 2, 1)), 0);
    });

    test('prorata, puis dernière annuité à zéro exactement', () {
      final p = DepreciationPlan(
        valueCents: 100001,
        start: DateTime(2025, 4, 16),
        years: 3,
      );
      final s = p.schedule(12);
      expect(s, hasLength(4));
      expect(s.first.chargeCents, (100001 * 255 / 1080).round());
      expect(s.fold(0, (t, r) => t + r.chargeCents), 100001);
      expect(s.last.accumulatedCents, 100001);
      expect(p.accumulatedAt(DateTime(2060)), 100001);
    });

    test('jamais plus que la valeur, quel que soit le plan', () {
      for (final years in [1, 3, 7, 25, 50]) {
        for (final value in [1, 99, 123457, 8000001]) {
          for (final start in [
            DateTime(2024, 2, 29),
            DateTime(2025, 1, 31),
            DateTime(2025, 12, 31),
          ]) {
            final p = DepreciationPlan(
              valueCents: value,
              start: start,
              years: years,
            );
            var before = 0;
            for (var y = 2024; y < 2080; y++) {
              final now = p.accumulatedAt(DateTime(y, 12, 31));
              expect(now, inInclusiveRange(before, value));
              before = now;
            }
            expect(before, value);
          }
        }
      }
    });

    test('plan repris : continue sans recalcul', () {
      final p = DepreciationPlan(
        valueCents: 100000,
        start: DateTime(2020),
        years: 0,
        annualCents: 30000,
        priorCents: 50000,
        resumedOn: DateTime(2025),
      );
      expect(p.schedule(12).map((r) => r.chargeCents), [30000, 20000]);
    });

    test('un terrain ne s’amortit pas', () {
      final p = DepreciationPlan(
        valueCents: 100,
        start: DateTime(2020),
        years: 0,
      );
      expect(p.schedule(12), isEmpty);
    });
  });

  group('Mise en service', () {
    final works = _expense(
      'w',
      1000000,
      category: ExpenseCategory.chantierEnCours,
      on: DateTime(2025, 3),
    );

    test('chantier → composant, puis dotation au prorata', () {
      final b = buildLedger(
        _sources(expenses: [works], assets: [_asset(works)]),
      );
      expect(b.issues.where((i) => i.blocking), isEmpty);
      expect(b.capital, isEmpty);
      final y = b.drafts.where((e) => e.fiscalYear == 2025);
      expect(_balance(y, '231000'), 0);
      expect(_balance(y, '213500'), 1000000);
      expect(_balance(y, '681120'), 50000);
      expect(_balance(y, '281350'), -50000);
    });

    test('sans mise en service : signalé, rien d’amorti', () {
      final b = buildLedger(_sources(expenses: [works]));
      expect(b.capital.single.leftCents, 1000000);
      final c = proposeComponents(b.capital).single;
      expect((c.account, c.amountCents, c.years), ('213500', 1000000, 10));
      expect(b.issues.map((i) => i.id), contains('amortir:b:1000000'));
      expect(_balance(b.drafts, '681120'), 0);
    });

    test('dépense modifiée après coup : bloqué', () {
      final a = _asset(works, cents: 1200000);
      final b = buildLedger(_sources(expenses: [works], assets: [a]));
      expect(b.issues.any((i) => i.id == 'immobilisation:${a.id}'), isTrue);
      expect(b.drafts.any((e) => e.origin == EntryOrigin.dotation), isFalse);
    });

    test('frais d’achat au coût du bien, terrain au prorata', () {
      final expenses = [
        _expense(
          'terrain',
          1000000,
          category: ExpenseCategory.achatTerrain,
          on: DateTime(2025, 2),
        ),
        _expense(
          'bati',
          4000000,
          category: ExpenseCategory.achatBati,
          on: DateTime(2025, 2),
        ),
        _expense(
          'notaire',
          500000,
          category: ExpenseCategory.achatNotaire,
          on: DateTime(2025, 2),
        ),
      ];
      final book = _book(fees: AcquisitionFees.immobilisation);
      final b = buildLedger(_sources(book: book, expenses: expenses));
      expect(_balance(b.drafts, '231000'), 500000);
      expect(_balance(b.drafts, '622700'), 0);
      final c = proposeComponents(b.capital);
      expect(c.first.amountCents, 1100000);
      expect(c.skip(1).map((x) => x.amountCents), [
        2640000,
        880000,
        440000,
        440000,
      ]);
      final lines = sortedForSplit(b.capital);
      final split = splitSources(lines, [for (final x in c) x.amountCents])!;
      for (final (i, s) in split.indexed) {
        expect(s.fold(0, (t, x) => t + x.amountCents), c[i].amountCents);
      }
      final done = buildLedger(
        _sources(
          book: book,
          expenses: expenses,
          assets: [
            for (final (i, x) in c.indexed)
              FixedAsset(
                id: 'c$i',
                companyId: 'moi',
                buildingId: 'b',
                account: x.account,
                label: x.label,
                valueCents: x.amountCents,
                acquiredOn: DateTime(2025, 2),
                inServiceOn: DateTime(2025, 2),
                years: x.years,
                sources: split[i],
              ),
          ],
        ),
      );
      expect(done.issues.where((i) => i.blocking), isEmpty);
      expect(_balance(done.drafts, '231000'), 0);
      expect(_balance(done.drafts, '211500'), 1100000);
    });

    test('un avoir vient en moins ; un écart est refusé', () {
      final b = buildLedger(
        _sources(
          expenses: [
            works,
            _expense(
              'avoir',
              -10000,
              category: ExpenseCategory.chantierEnCours,
              on: DateTime(2025, 4),
            ),
          ],
        ),
      );
      expect(splitSources(b.capital, [1000000]), isNull);
      final s = splitSources(b.capital, [900000, 90000])!;
      expect(s[0].fold(0, (t, x) => t + x.amountCents), 900000);
      expect(s[1].fold(0, (t, x) => t + x.amountCents), 90000);
    });

    test('biens repris : le plan doit redonner les soldes de départ', () {
      final book = _book(
        opening: const [
          OpeningLine(id: 'o', account: '213100', debitCents: 100000),
          OpeningLine(id: 'a', account: '281310', creditCents: 20000),
          OpeningLine(id: 'c', account: '101000', creditCents: 80000),
        ],
      );
      final a = FixedAsset(
        id: 'r',
        companyId: 'moi',
        buildingId: 'b',
        account: '213100',
        label: 'Bâtiment',
        valueCents: 100000,
        acquiredOn: DateTime(2020),
        inServiceOn: DateTime(2020),
        years: 25,
        openingLineId: 'o',
        priorCents: 20000,
      );
      expect(
        buildLedger(_sources(book: book)).issues.map((i) => i.id),
        containsAll(['immo-reprise:o', 'immo-cumul:281310']),
      );
      final b = buildLedger(_sources(book: book, assets: [a]));
      expect(b.issues.where((i) => i.blocking), isEmpty);
      expect(_balance(b.drafts, '681120'), 4000);
    });
  });

  group('Sortie', () {
    final e = _expense(
      'm',
      100000,
      category: ExpenseCategory.meubles,
      on: DateTime(2025, 1, 1),
    );
    FixedAsset out(DisposalKind k, int price) =>
        _asset(e, account: '218400', years: 5, since: DateTime(2025)).copyWith(
          disposedOn: () => DateTime(2025, 6, 30),
          disposal: () => k,
          salePriceCents: price,
        );

    test('rebut : le reste passe en charge', () {
      final b = buildLedger(
        _sources(
          expenses: [e],
          assets: [out(DisposalKind.rebut, 0)],
          closings: const [],
        ),
      );
      expect(_balance(b.drafts, '681120'), 10000);
      expect(_balance(b.drafts, '657000'), 90000);
      expect(_balance(b.drafts, '218400'), 0);
      expect(_balance(b.drafts, '281840'), 0);
    });

    test('vente : prix en produit, dotation jusqu’au jour', () {
      final b = buildLedger(
        _sources(expenses: [e], assets: [out(DisposalKind.vente, 95000)]),
      );
      expect(_balance(b.drafts, '757000'), -95000);
      expect(summarize(b.drafts).total.resultCents, 95000 - 100000);
    });
  });

  group('Régularisations', () {
    Map<AdjustmentKind, int> items(LedgerBuild b) => {
      for (final k in AdjustmentKind.values)
        k: b.items
            .where((i) => i.kind == k && i.excludedReason == null)
            .fold(0, (t, i) => t + i.amountCents),
    };

    test('facture de l’année payée après, charge d’avance au prorata', () {
      final b = buildLedger(
        _sources(
          expenses: [
            _expense(
              'f',
              12000,
              on: DateTime(2025, 12, 10),
              paid: DateTime(2026, 1, 15),
            ),
            _expense(
              'a',
              36500,
              category: ExpenseCategory.assurancePno,
              on: DateTime(2025, 7, 1),
              from: DateTime(2025, 7, 1),
              to: DateTime(2026, 6, 30),
            ),
          ],
        ),
      );
      final i = items(b);
      expect(i[AdjustmentKind.factureARecevoir], 12000);
      expect(i[AdjustmentKind.chargeAvance], 18100);
      final y = b.drafts.where((e) => e.fiscalYear == 2025);
      expect(_balance(y, '615200'), 12000);
      expect(_balance(y, '616100'), 18400);
      expect(_balance(y, '408100'), -12000);
      expect(_balance(y, '486000'), 18100);
    });

    test('facture de l’an prochain qui couvre une part de l’année', () {
      final b = buildLedger(
        _sources(
          expenses: [
            _expense(
              's',
              9000,
              category: ExpenseCategory.syndicCourant,
              on: DateTime(2026, 1, 20),
              from: DateTime(2025, 12, 2),
              to: DateTime(2026, 3, 1),
            ),
          ],
        ),
      );
      expect(items(b)[AdjustmentKind.factureARecevoir], 3000);
    });

    test('loyer dû, loyer d’avance', () {
      final lease = Lease(
        id: 'l',
        propertyId: 'p',
        tenantIds: const ['t'],
        startDate: DateTime(2025, 11),
        rentCents: 50000,
        chargesCents: 5000,
      );
      RentPayment rent(int y, int m, DateTime on) => RentPayment(
        id: '$y-$m',
        leaseId: 'l',
        propertyId: 'p',
        year: y,
        month: m,
        rentCents: 50000,
        chargesCents: 5000,
        paidCents: 55000,
        paymentDate: on,
        receiptNumber: '',
      );
      final b = buildLedger(
        _sources(
          leases: [lease],
          payments: [
            rent(2025, 11, DateTime(2025, 11, 5)),
            rent(2025, 12, DateTime(2026, 1, 4)),
            rent(2026, 1, DateTime(2025, 12, 30)),
          ],
        ),
      );
      final i = items(b);
      expect(i[AdjustmentKind.loyerDu], 55000);
      expect(i[AdjustmentKind.loyerAvance], 55000);
      final y = b.drafts.where((e) => e.fiscalYear == 2025);
      // Deux mois de location : deux loyers.
      expect(_balance(y, '706100') + _balance(y, '706200'), -110000);
      expect(_balance(y, '411000'), 55000);
      expect(_balance(y, '487000'), -55000);
    });

    test('intérêts courus sur le capital réel', () {
      final loan = Loan(
        id: 'pr',
        label: 'Prêt',
        companyId: 'moi',
        buildingId: 'b',
        annualRatePct: 3.6,
        startDate: DateTime(2025, 1, 5),
      );
      final b = buildLedger(
        _sources(
          book: _book(
            opening: const [
              OpeningLine(
                id: 'd',
                account: '164000',
                creditCents: 1010000,
                loanId: 'pr',
              ),
              OpeningLine(id: 'k', account: '101000', debitCents: 1010000),
            ],
          ),
          loans: [loan],
          operations: [
            LoanOperation(
              id: 'o',
              loanId: 'pr',
              date: DateTime(2025, 12, 5),
              principalCents: 10000,
              interestCents: 3000,
            ),
          ],
        ),
      );
      // 10 000 € × 3,6 % × 25 / 360.
      expect(items(b)[AdjustmentKind.interetsCourus], 2500);
    });

    test('écartée ou ajoutée à la main', () {
      final f = _expense(
        'f',
        12000,
        on: DateTime(2025, 12, 10),
        paid: DateTime(2026, 1, 15),
      );
      final b = buildLedger(
        _sources(
          expenses: [f],
          closings: [
            FiscalClosing(
              companyId: 'moi',
              year: 2025,
              excluded: const {'facture:f': 'Concerne 2026'},
              extra: const [
                ManualAdjustment(
                  id: 'x',
                  kind: AdjustmentKind.factureARecevoir,
                  label: 'Comptable',
                  account: '622600',
                  amountCents: 700,
                ),
              ],
            ),
          ],
        ),
      );
      final y = b.drafts.where((e) => e.fiscalYear == 2025);
      expect(_balance(y, '615200'), 0);
      expect(_balance(y, '622600'), 700);
      expect(_balance(y, '408100'), -700);
    });
  });

  test('règles annoncées pour 2027 : clôture refusée', () {
    final s = _sources(today: DateTime(2028, 2));
    final ids = closingChecks(s, buildLedger(s), 2027).map((i) => i.id);
    expect(ids, contains('regles-attente'));
    final before = _sources();
    expect(
      closingChecks(before, buildLedger(before), 2025).map((i) => i.id),
      isNot(contains('regles-attente')),
    );
  });

  test('un exercice en cours ne se clôture pas', () {
    final s = _sources(today: DateTime(2025, 12, 31));
    expect(closingUnavailable(s, buildLedger(s), 2025), isNotNull);
    final later = _sources();
    expect(closingUnavailable(later, buildLedger(later), 2025), isNull);
    expect(closingUnavailable(later, buildLedger(later), 2026), isNotNull);
  });

  group('Clôture complète', () {
    final works = _expense(
      'w',
      1000000,
      category: ExpenseCategory.travauxImmobilises,
      on: DateTime(2025, 3),
    );
    final late = _expense(
      'f',
      12000,
      on: DateTime(2025, 12, 10),
      paid: DateTime(2026, 1, 15),
    );
    late SyncedRepository<Expense> expenses;
    late SyncedRepository<JournalEntry> manual;
    late SyncedRepository<JournalEntry> entries;
    late LedgerService service;
    late LedgerSources Function() sources;
    var accepted = <String>{};
    var checked = false;
    var all = <JournalEntry>[];
    var spent = <Expense>[];

    setUp(() async {
      accepted = {};
      checked = false;
      final server = FakeServer();
      final db = await newDatabaseFactoryMemory().openDatabase(
        'c${DateTime.now().microsecondsSinceEpoch}',
      );
      final queue = SyncQueue(db);
      expenses = expenseType.createRepository(db, queue);
      manual = manualEntryType.createRepository(db, queue);
      entries = journalEntryType.createRepository(db, queue);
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
      sources = () => _sources(
        expenses: spent,
        validated: all,
        assets: [_asset(works)],
        accepted: accepted,
        closings: [
          FiscalClosing(
            companyId: 'moi',
            year: 2025,
            rulesCheckedOn: checked ? _today : null,
          ),
        ],
      );
      Future<LedgerSources> load(String _) async {
        spent = await expenses.getAll();
        all = await entries.getAll();
        return sources();
      }

      service = LedgerService(
        sync: sync,
        entries: entries,
        manual: manual,
        expenses: expenses,
        load: load,
      );
      await expenses.save(works);
      await expenses.save(late);
      await load('');
    });

    void acceptAll() {
      final s = sources();
      accepted = {
        for (final i in closingChecks(s, buildLedger(s), 2025))
          if (!i.blocking) i.id,
      };
    }

    Future<void> close() async {
      checked = true;
      acceptAll();
      await service.close('moi', 2025);
      all = await entries.getAll();
      spent = await expenses.getAll();
    }

    test('refusée tant qu’un point reste', () async {
      await expectLater(
        service.close('moi', 2025),
        throwsA(isA<SyncException>()),
      );
      expect(await entries.getAll(), isEmpty);
    });

    test('verrouille, numérote sans trou, reprend les soldes', () async {
      await close();
      final y = all.where((e) => e.fiscalYear == 2025).toList()
        ..sort((a, b) => a.number!.compareTo(b.number!));
      expect(y.map((e) => e.number), [for (var i = 1; i <= y.length; i++) i]);
      expect(y.last.origin, EntryOrigin.cloture);
      expect(closedYears(all, 'moi'), {2025});
      expect(
        y.last.note,
        contains(LedgerService.fingerprint(y.take(y.length - 1))),
      );
      expect(summarize(y).total.resultCents, -12000 - 50000);

      final b = buildLedger(sources());
      expect(b.issues.where((i) => i.blocking), isEmpty);
      final an = b.drafts.singleWhere((e) => e.origin == EntryOrigin.aNouveau);
      expect(an.date, DateTime(2026));
      expect(an.problem, isNull);
      expect(_balance([an], '213500'), 1000000);
      expect(_balance([an], '281350'), -50000);
      expect(_balance([an], '408100'), -12000);
      // Le résultat et le compte de l'exploitant rejoignent le capital.
      expect(_balance([an], '108000'), 0);
      expect(_balance([an], '101000'), -(1000000 - 50000 - 12000));
      // La facture reprise ne compte qu'une fois : rien en 2026.
      expect(_balance(b.drafts, '615200'), 0);
      expect(_balance(b.drafts, '408100'), 0);

      // L'année suivante peut être validée à son tour.
      await service.validate('moi');
      all = await entries.getAll();
      spent = await expenses.getAll();
      expect(buildLedger(sources()).drafts, isEmpty);
      await expectLater(
        service.close('moi', 2025),
        throwsA(isA<SyncException>()),
      );
      await expectLater(
        service.reverse(y.last, reason: 'x', date: _today),
        throwsA(isA<SyncException>()),
      );
    });

    test(
      'dépense oubliée d’un exercice clos : proposée sur l’ouvert',
      () async {
        await close();
        spent = [...spent, _expense('oubli', 4200, on: DateTime(2025, 5, 2))];
        final b = buildLedger(sources());
        expect(b.drafts.every((e) => e.fiscalYear == 2026), isTrue);
        final i = b.issues.singleWhere((i) => i.id.startsWith('clos:'));
        expect(i.suggestion!.date, DateTime(2026));
        expect(i.suggestion!.note, contains('2025'));
        expect(i.suggestion!.problem, isNull);
      },
    );

    test(
      'annuler une écriture d’un exercice clos : datée de l’ouvert',
      () async {
        await close();
        final e = all.firstWhere((e) => e.origin == EntryOrigin.depense);
        await service.reverse(
          e,
          reason: 'Erreur',
          date: DateTime(2025, 12, 31),
        );
        final r = (await entries.getAll()).singleWhere(
          (x) => x.reversesId == e.id,
        );
        expect(r.fiscalYear, 2026);
        expect(r.date, DateTime(2026));
      },
    );
  });
}
