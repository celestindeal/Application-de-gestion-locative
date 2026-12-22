import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/modules/depenses/logic/text_match.dart';
import 'package:gestion_locative/domain/compta/fiscal_rules.dart';
import 'package:gestion_locative/domain/compta/is_tax.dart';
import 'package:gestion_locative/domain/compta/lmnp_tax.dart' show TaxStock;
import 'package:gestion_locative/modules/comptabilite/logic/closing_checks.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_build.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_reports.dart';
import 'package:gestion_locative/modules/comptabilite/logic/minutes_text.dart';
import 'package:gestion_locative/modules/comptabilite/logic/simulate.dart';
import 'package:gestion_locative/modules/comptabilite/logic/tax_return.dart';
import 'package:gestion_locative/modules/comptabilite/models/accounting_book.dart';
import 'package:gestion_locative/modules/comptabilite/models/fiscal_closing.dart';
import 'package:gestion_locative/modules/comptabilite/models/fixed_asset.dart';
import 'package:gestion_locative/modules/comptabilite/models/journal_entry.dart';
import 'package:gestion_locative/modules/depenses/models/expense.dart';
import 'package:gestion_locative/modules/depenses/models/expense_category.dart';
import 'package:gestion_locative/modules/financement/models/loan.dart';
import 'package:gestion_locative/modules/financement/models/loan_operation.dart';
import 'package:gestion_locative/modules/location/lease_document/doc_model.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:intl/date_symbol_data_local.dart';

// Société fictive du cahier des charges (T15 et T16).
IsResult _is(int cents, {bool paid = true, int months = 12}) => computeIs(
  IsInput(
    year: 2025,
    start: DateTime(2025, 13 - months),
    end: DateTime(2025, 12, 31),
    resultCents: cents,
    capitalPaidUp: paid,
    individualsShare: 10000,
  ),
);

AccountingBook _book({
  bool? paidUp = true,
  List<Partner> partners = const [
    Partner(name: 'Alex Martin', shares: 60),
    Partner(name: 'Dominique Martin', shares: 40),
  ],
  Map<String, String> exempt = const {},
}) => AccountingBook(
  id: 'sci',
  regime: BookRegime.sciIs,
  startDate: DateTime(2025),
  acquisitionFees: AcquisitionFees.charges,
  openingDone: true,
  capitalPaidUp: paidUp,
  partners: partners,
  rentTaxExemptions: exempt,
);

Expense _expense(String id, int cents, ExpenseCategory category, DateTime on) =>
    Expense(
      id: id,
      companyId: 'sci',
      supplier: 'Fournisseur $id',
      invoiceDate: on,
      paymentDate: on,
      totalCents: cents,
      payer: PayerKind.entite,
      noReceiptReason: 'Test',
      state: ExpenseState.validee,
      lines: [
        ExpenseLine(category: category, buildingId: 'b', amountCents: cents),
      ],
    );

FixedAsset _asset(String id, String source, String account, int c, int years) =>
    FixedAsset(
      id: id,
      companyId: 'sci',
      buildingId: 'b',
      account: account,
      label: id,
      valueCents: c,
      acquiredOn: DateTime(2025),
      inServiceOn: DateTime(2025),
      years: years,
      sources: [AssetSource(expenseId: source, line: 0, amountCents: c)],
    );

JournalEntry _manual(String id, String credit, int cents, {String aux = ''}) =>
    JournalEntry(
      id: id,
      companyId: 'sci',
      fiscalYear: 2025,
      journal: JournalCode.bq,
      date: DateTime(2025),
      label: id,
      origin: EntryOrigin.manuelle,
      originId: id,
      lines: [
        EntryLine(account: '512000', debitCents: cents),
        EntryLine(
          account: credit,
          creditCents: cents,
          auxId: normalizeText(aux),
          auxLabel: aux,
        ),
      ],
    );

LedgerSources sciSources({
  AccountingBook? book,
  List<JournalEntry> validated = const [],
  List<FiscalClosing>? closings,
  int? builtIn = 1970,
}) => LedgerSources(
  company: Company(id: 'sci', name: 'SCI Test', kind: CompanyKind.sciIs),
  book: book ?? _book(),
  today: DateTime(2027, 6, 30),
  buildings: [
    Building(
      id: 'b',
      companyId: 'sci',
      name: 'Tilleuls',
      constructionYear: builtIn,
    ),
  ],
  lots: [Property(id: 'p', name: 'T2', buildingId: 'b')],
  expenses: [
    _expense('terrain', 1500000, ExpenseCategory.achatTerrain, DateTime(2025)),
    _expense('bati', 8500000, ExpenseCategory.achatBati, DateTime(2025)),
    _expense('frais', 800000, ExpenseCategory.achatNotaire, DateTime(2025)),
    for (final y in [2025, 2026]) ...[
      _expense('tf$y', 90000, ExpenseCategory.taxeFonciere, DateTime(y, 10)),
      _expense('pno$y', 30000, ExpenseCategory.assurancePno, DateTime(y)),
      _expense('crl$y', 30000, ExpenseCategory.crl, DateTime(y, 12, 15)),
    ],
  ],
  leases: [
    Lease(
      id: 'l',
      propertyId: 'p',
      tenantIds: const ['t'],
      startDate: DateTime(2025),
      endDate: DateTime(2026, 12, 31),
      rentCents: 100000,
    ),
  ],
  payments: [
    for (final y in [2025, 2026])
      for (var m = 1; m <= 12; m++)
        RentPayment(
          id: '$y-$m',
          leaseId: 'l',
          propertyId: 'p',
          year: y,
          month: m,
          rentCents: 100000,
          chargesCents: 0,
          paidCents: 100000,
          paymentDate: DateTime(y, m, 5),
          receiptNumber: '',
        ),
  ],
  loans: [
    Loan(
      id: 'pr',
      label: 'Prêt',
      companyId: 'sci',
      buildingId: 'b',
      annualRatePct: 3.6,
      startDate: DateTime(2025),
    ),
  ],
  operations: [
    LoanOperation(
      id: 'deblocage',
      loanId: 'pr',
      kind: LoanOperationKind.deblocage,
      date: DateTime(2025),
      principalCents: 9000000,
    ),
    LoanOperation(
      id: 'o1',
      loanId: 'pr',
      date: DateTime(2025, 12, 31),
      principalCents: 250000,
      interestCents: 320000,
    ),
    LoanOperation(
      id: 'o2',
      loanId: 'pr',
      date: DateTime(2026, 12, 31),
      principalCents: 259000,
      interestCents: 311000,
    ),
  ],
  manual: [
    _manual('capital', '101000', 100000),
    _manual('avance1', '455000', 1200000, aux: 'Alex Martin'),
    _manual('avance2', '455000', 800000, aux: 'Dominique Martin'),
  ],
  validated: validated,
  assets: [
    _asset('sol', 'terrain', '211500', 1500000, 0),
    _asset('gros', 'bati', '213100', 5100000, 50),
    _asset('toit', 'bati', '213100', 1700000, 25),
    _asset('inst', 'bati', '213500', 850000, 20),
    _asset('agen', 'bati', '213500', 850000, 15),
  ],
  closings: closings ?? [FiscalClosing(companyId: 'sci', year: 2025)],
);

/// Valide tout l'exercice et le clôt, comme le fait `LedgerService`.
List<JournalEntry> _close(LedgerSources s, int year) {
  final b = buildLedger(s);
  final drafts = [
    for (final e in b.drafts)
      if (e.fiscalYear == year) e,
  ];
  var n = s.validated.where((e) => e.fiscalYear == year).length;
  JournalEntry stored(JournalEntry e) =>
      JournalEntry.fromJson({...e.toJson(), 'number': ++n});
  return [
    ...s.validated,
    for (final e in drafts) stored(e),
    stored(
      JournalEntry(
        id: 'cloture$year',
        companyId: 'sci',
        fiscalYear: year,
        journal: JournalCode.od,
        date: DateTime(year, 12, 31),
        label: 'Clôture $year',
        lines: const [],
        origin: EntryOrigin.cloture,
        originId: 'sci:$year',
        data: {'is': b.sciYears[year]!.result.toJson()},
      ),
    ),
  ];
}

int _balance(Iterable<JournalEntry> l, String prefix) =>
    trialBalance(l)
        .where((b) => b.account.startsWith(prefix))
        .fold(0, (t, b) => t + b.balanceCents);

TaxReturn _return(LedgerSources s, int year) {
  final b = buildLedger(s);
  return buildTaxReturn(
    s,
    yearEntries(s, b, year),
    year,
    sci: b.sciYears[year],
  );
}

void main() {
  setUpAll(() => initializeDateFormatting('fr_FR'));

  group('Impôt sur les sociétés', () {
    test('T13 : taux réduit, puis taux normal, seuil au prorata', () {
      expect(_is(4250000).taxCents, 637500);
      expect(_is(6000000).taxCents, 1075000);
      expect(_is(3000000, months: 6).taxCents, 537500);
    });

    test('T14 : capital non versé, taux normal dès le premier euro', () {
      expect(_is(6000000, paid: false).taxCents, 1500000);
    });

    test('taux réduit refusé : recettes ou associés', () {
      IsInput input({int turnover = 0, int? share = 10000}) => IsInput(
        year: 2025,
        start: DateTime(2025),
        end: DateTime(2025, 12, 31),
        resultCents: 100,
        turnoverCents: turnover,
        capitalPaidUp: true,
        individualsShare: share,
      );
      expect(reducedRateAllowed(input()), isTrue);
      expect(reducedRateAllowed(input(turnover: 1000000001)), isFalse);
      expect(reducedRateAllowed(input(share: 7499)), isFalse);
      expect(reducedRateAllowed(input(share: null)), isNull);
    });

    test('déficits antérieurs : 1 M€ puis la moitié du reste', () {
      final r = computeIs(
        IsInput(
          year: 2025,
          start: DateTime(2025),
          end: DateTime(2025, 12, 31),
          resultCents: 140000000,
          deficits: const [
            TaxStock(year: 2001, cents: 90000000),
            TaxStock(year: 2020, cents: 90000000),
          ],
        ),
      );
      expect(r.usedDeficitCents, 120000000);
      expect(r.baseCents, 20000000);
      expect(r.deficits.single.year, 2020);
      expect(r.deficits.single.cents, 60000000);
    });

    test('acomptes : dispense, puis quatre dates', () {
      expect(isInstalments(300000, 2026), isEmpty);
      final l = isInstalments(1075000, 2026);
      expect(l.map((x) => x.date.month), [3, 6, 9, 12]);
      expect(l.fold(0, (t, x) => t + x.cents), 1075000);
    });

    test('contribution sur les revenus locatifs', () {
      expect(rentTaxDue(2010, 2025), isFalse);
      expect(rentTaxDue(2009, 2025), isTrue);
      expect(rentTaxDue(null, 2025), isNull);
      expect(rentTaxOf(1200000, 2025), 30000);
    });
  });

  group('SCI complète', () {
    test('T15 : première année', () {
      final s = sciSources();
      final b = buildLedger(s);
      final entries = yearEntries(s, b, 2025);
      final y = b.sciYears[2025]!;
      expect(b.issues.where((i) => i.blocking), isEmpty);
      expect(_balance(entries, '68'), 269167);
      expect(_balance(entries, '635800'), 30000);
      expect(_balance(entries, '447000'), 0);
      expect(y.input.resultCents, -339167);
      expect(y.result.taxCents, 0);
      expect(y.result.deficits.single.cents, 339167);
      expect(_balance(entries, '512'), 780000);
      final t = _return(s, 2025);
      expect(t['actifBrut'] - t['actifAmort'], 10510833);
      expect(t['passif'], 10510833);
      expect(t['associes'], 2000000);
      expect(t['deficits.fin'], 339167);
      expect(t.unplaced, isEmpty);
    });

    List<FiscalClosing> closings([ResultAllocation? a]) => [
      FiscalClosing(companyId: 'sci', year: 2025, allocation: a),
      FiscalClosing(companyId: 'sci', year: 2026),
    ];
    final meeting = ResultAllocation(date: DateTime(2026, 5, 20));

    test('T16 : deuxième année, déficit utilisé', () {
      final s = sciSources(
        validated: _close(sciSources(), 2025),
        closings: closings(meeting),
      );
      final b = buildLedger(s);
      final y = b.sciYears[2026]!;
      expect(b.issues.where((i) => i.blocking), isEmpty);
      expect(y.result.usedDeficitCents, 339167);
      // Le cahier des charges donne 1 306,66 : il reprend la dotation arrondie
      // de 2025, alors que le plan répartit les arrondis (2 691,67 puis
      // 2 691,66). Un centime d'écart, le même impôt.
      expect(y.result.baseCents, 130667);
      expect(y.result.taxCents, 19600);
      expect(y.dueCents, 19600);
      final t = _return(s, 2026);
      expect(t['actifBrut'] - t['actifAmort'], 10721667);
      expect(t['passif'], 10721667);
      expect(t['report'], -339167);
      expect(t['impotSocietes'], 19600);
      expect(t.unplaced, isEmpty);
      expect(_balance(yearEntries(s, b, 2026), '695'), 19600);
    });

    test('le résultat passé doit être affecté avant de clore', () {
      final s = sciSources(
        validated: _close(sciSources(), 2025),
        closings: closings(),
      );
      expect(
        closingChecks(s, buildLedger(s), 2026).map((i) => i.id),
        contains('affectation:2025'),
      );
    });

    test('dividendes : jamais plus que le distribuable', () {
      final first = _close(sciSources(), 2025);
      final second = _close(
        sciSources(validated: first, closings: closings(meeting)),
        2026,
      );
      LedgerBuild at(int dividend, {int reserve = 0}) => buildLedger(
        sciSources(
          validated: second,
          closings: [
            FiscalClosing(companyId: 'sci', year: 2025, allocation: meeting),
            FiscalClosing(
              companyId: 'sci',
              year: 2026,
              allocation: ResultAllocation(
                date: DateTime(2027, 5, 20),
                dividendCents: dividend,
                reserveCents: reserve,
              ),
            ),
          ],
        ),
      );
      // Bénéfice 2026 après impôt, moins la perte de 2025.
      const available = 469834 - 19600 - 339167;
      final refused = at(available + 1);
      expect(
        refused.issues.singleWhere((i) => i.id == 'affectation:2026').blocking,
        isTrue,
      );
      final b = at(100000, reserve: 10000);
      final e = b.drafts.singleWhere(
        (e) => e.origin == EntryOrigin.affectation,
      );
      expect(e.problem, isNull);
      expect(
        [
          for (final l in e.lines)
            if (l.account == '457000') l.creditCents,
        ],
        [60000, 40000],
      );
      expect(_balance([e], '106800'), -10000);
      expect(_balance([e], '110000'), -(available - 110000));
      expect(_balance(b.drafts, '120000'), 0);
      expect(_balance(b.drafts, '119000'), 0);
    });

    test('contribution : exonération, année inconnue', () {
      final exempt = sciSources(book: _book(exempt: const {'b': 'Réhabilité'}));
      final line = buildLedger(exempt).sciYears[2025]!.rentTax.single;
      expect(line.taxCents, 0);
      expect(line.note, contains('Réhabilité'));
      final unknown = sciSources(builtIn: null);
      expect(
        closingChecks(
          unknown,
          buildLedger(unknown),
          2025,
        ).where((i) => i.blocking).map((i) => i.id),
        contains('fiscal:crl:b'),
      );
    });

    test('intérêts des associés : plafond et capital versé', () {
      LedgerSources at({int? max = 500, bool paid = true}) => sciSources(
        book: _book(paidUp: paid),
        closings: [
          FiscalClosing(
            companyId: 'sci',
            year: 2025,
            partnerRate: 600,
            partnerMaxRate: max,
          ),
        ],
      );
      // 20 000 € toute l'année : 6 % versés, 5 % déductibles.
      final y = buildLedger(at()).sciYears[2025]!;
      expect(y.interests.fold(0, (t, i) => t + i.cents), 120000);
      expect(y.excessInterestCents, 20000);
      expect(
        buildLedger(at(paid: false)).sciYears[2025]!.excessInterestCents,
        120000,
      );
      final missing = at(max: null);
      expect(
        buildLedger(missing).sciYears[2025]!.blockers.map((i) => i.id),
        contains('fiscal:taux-associes:2025'),
      );
      // Ils s'ajoutent à ce que la société doit.
      final entries = yearEntries(at(), buildLedger(at()), 2025);
      expect(_balance(entries, '455'), -2120000);
    });

    test('taux réduit : sans réponse, la clôture attend', () {
      final s = sciSources(
        book: _book(paidUp: null, partners: const []),
        validated: _close(sciSources(), 2025),
        closings: closings(meeting),
      );
      final y = buildLedger(s).sciYears[2026]!;
      expect(y.blockers.map((i) => i.id), contains('fiscal:taux-reduit:2026'));
      expect(y.result.taxCents, 32700);
    });

    test('exercice clos : impôt figé', () {
      final validated = _close(sciSources(), 2025);
      final s = sciSources(book: _book(paidUp: false), validated: validated);
      final y = buildLedger(s).sciYears[2025]!;
      expect(y.frozen, isTrue);
      expect(y.result.deficits.single.cents, 339167);
    });

    test('projet de procès-verbal', () {
      final f = minutesDocFile(
        company: Company(id: 'sci', name: 'SCI Test', kind: CompanyKind.sciIs),
        book: _book(),
        year: 2025,
        end: DateTime(2025, 12, 31),
        resultCents: 200000,
        retainedCents: 0,
        allocation: ResultAllocation(
          date: DateTime(2026, 5, 20),
          dividendCents: 50000,
        ),
      );
      final text = [
        for (final b in f.blocks)
          if (b is DocBullet) b.text,
      ].join('\n');
      expect(text, contains('dividendes'));
      expect(renderRtf(f), isNotEmpty);
    });
  });

  test('aller-retour JSON des choix de la SCI', () {
    final book = AccountingBook.fromJson(
      _book(exempt: const {'b': 'Motif'}).toJson(),
    );
    expect(book.individualsShare, 10000);
    expect(book.capitalPaidUp, isTrue);
    expect(book.rentTaxExemptions, {'b': 'Motif'});
    final c = FiscalClosing.fromJson(
      FiscalClosing(
        companyId: 'sci',
        year: 2025,
        partnerRate: 300,
        taxAdjustments: const [TaxAdjustment(label: 'Amende', cents: 9000)],
        allocation: ResultAllocation(
          date: DateTime(2026, 5),
          dividendCents: 100,
        ),
      ).toJson(),
    );
    expect(c.partnerRate, 300);
    expect(c.taxAdjustments.single.cents, 9000);
    expect(c.allocation!.dividendCents, 100);
  });

  test('simulation : une dépense ou un achat avant la fin de l’année', () {
    final s = sciSources(
      validated: _close(sciSources(), 2025),
      closings: [
        FiscalClosing(
          companyId: 'sci',
          year: 2025,
          allocation: ResultAllocation(date: DateTime(2026, 5, 20)),
        ),
      ],
    );
    final before = simulateYear(s, 2026)!;
    expect(before.taxCents, 19600);
    TaxOutcome after(Hypothesis h) =>
        simulateYear(withHypotheses(s, 2026, [h]), 2026)!;
    final paid = after(
      const Hypothesis(kind: HypothesisKind.charge, cents: 100000),
    );
    expect(paid.taxableCents, before.taxableCents - 100000);
    expect(paid.taxCents, 4600);
    // Acheté le dernier jour : un jour d'amortissement seulement.
    final bought = after(
      const Hypothesis(kind: HypothesisKind.travaux, cents: 3600000, years: 10),
    );
    expect(before.taxableCents - bought.taxableCents, 1000);
    final more = after(
      const Hypothesis(kind: HypothesisKind.recette, cents: 100000),
    );
    expect(more.taxableCents, before.taxableCents + 100000);
    // Rien n'a été ajouté aux vraies sources.
    expect(simulateYear(s, 2026)!.taxCents, 19600);
  });

  test('règles : chaque régime ne voit que les siennes', () {
    final day = DateTime(2026, 12, 31);
    final codes = FiscalRules.onDay(day, sci: false).map((r) => r.code);
    expect(codes, isNot(contains(FiscalRules.normalRate)));
    expect(
      FiscalRules.onDay(day, sci: true).map((r) => r.code),
      contains(FiscalRules.normalRate),
    );
  });
}
