import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/domain/compta/lmnp_tax.dart';
import 'package:gestion_locative/domain/compta/tax_forms.dart';
import 'package:gestion_locative/modules/comptabilite/logic/annual_report.dart';
import 'package:gestion_locative/modules/comptabilite/logic/closing_checks.dart';
import 'package:gestion_locative/modules/comptabilite/logic/fec.dart';
import 'package:gestion_locative/modules/comptabilite/logic/fiscal_build.dart';
import 'package:gestion_locative/modules/comptabilite/logic/ledger_build.dart';
import 'package:gestion_locative/modules/comptabilite/logic/simulate.dart';
import 'package:gestion_locative/modules/comptabilite/logic/tax_return.dart';
import 'package:gestion_locative/modules/comptabilite/models/accounting_book.dart';
import 'package:gestion_locative/modules/comptabilite/models/fiscal_closing.dart';
import 'package:gestion_locative/modules/comptabilite/models/fixed_asset.dart';
import 'package:gestion_locative/modules/comptabilite/models/journal_entry.dart';
import 'package:gestion_locative/modules/dossiers/report_pdf.dart';
import 'package:gestion_locative/modules/location/models/lease.dart';
import 'package:gestion_locative/modules/location/models/rent_payment.dart';
import 'package:gestion_locative/modules/patrimoine/models/building.dart';
import 'package:gestion_locative/modules/patrimoine/models/property.dart';
import 'package:gestion_locative/modules/societes/models/company.dart';
import 'package:intl/date_symbol_data_local.dart';

// Données fictives : un appartement meublé repris au 1er janvier 2025.
final _company = Company(
  id: 'moi',
  name: 'Nom propre',
  kind: CompanyKind.personal,
  siren: '123 456 782',
);

AccountingBook _book({
  List<TaxStock> deferred = const [],
  String household = '',
}) => AccountingBook(
  id: 'moi',
  startDate: DateTime(2025),
  ownerName: 'Alex Martin',
  acquisitionFees: AcquisitionFees.charges,
  openingDone: true,
  household: household,
  deferred: deferred,
  opening: const [
    OpeningLine(
      id: 'm',
      account: '213100',
      label: 'Murs',
      debitCents: 10000000,
      buildingId: 'b',
    ),
    OpeningLine(
      id: 'a',
      account: '281310',
      label: 'Murs',
      creditCents: 1000000,
      buildingId: 'b',
    ),
    OpeningLine(
      id: 'c',
      account: '101000',
      label: 'Capital',
      creditCents: 9000000,
    ),
  ],
);

final _walls = FixedAsset(
  id: 'murs',
  companyId: 'moi',
  buildingId: 'b',
  account: '213100',
  label: 'Murs',
  valueCents: 10000000,
  acquiredOn: DateTime(2023),
  inServiceOn: DateTime(2023),
  years: 20,
  annualCents: 500000,
  priorCents: 1000000,
  openingLineId: 'm',
);

JournalEntry _entry(
  String id,
  String account,
  int cents, {
  String? place = 'b',
  int year = 2025,
  int? number,
}) => JournalEntry(
  id: id,
  companyId: 'moi',
  fiscalYear: year,
  journal: JournalCode.od,
  number: number,
  date: DateTime(year, 6, 15),
  label: 'Opération\t$id',
  origin: EntryOrigin.manuelle,
  originId: id,
  validatedAt: number == null ? null : DateTime(year, 7),
  lines: [
    EntryLine.signed(account, cents, buildingId: place),
    EntryLine.signed('108000', -cents, buildingId: place),
  ],
);

LedgerSources _sources({
  AccountingBook? book,
  List<JournalEntry>? manual,
  List<JournalEntry> validated = const [],
  List<FiscalClosing> closings = const [],
  List<FixedAsset>? assets,
  List<AccountingBook> books = const [],
  List<RentPayment> payments = const [],
}) => LedgerSources(
  company: _company,
  book: book ?? _book(),
  today: DateTime(2026, 6, 30),
  buildings: [
    Building(id: 'b', companyId: 'moi', name: 'Tilleuls'),
    Building(id: 'b2', companyId: 'autre', name: 'Acacias'),
  ],
  lots: [
    Property(id: 'p', name: 'T2', buildingId: 'b', furnished: true),
    Property(id: 'p2', name: 'T1', buildingId: 'b2', furnished: true),
  ],
  leases: [
    Lease(
      id: 'l2',
      propertyId: 'p2',
      tenantIds: const ['x'],
      startDate: DateTime(2025),
      rentCents: 1,
    ),
  ],
  payments: payments,
  manual:
      manual ??
      [
        _entry('loyer', '706100', -1200000),
        _entry('entretien', '615200', 700000),
        _entry('comptable', '622600', 60000, place: null),
      ],
  validated: validated,
  assets: assets ?? [_walls],
  closings: closings,
  books: books,
  forecastUntil: 2026,
);

FiscalYear _fiscal(LedgerSources s, [int year = 2025]) =>
    fiscalYears(s, buildLedger(s), year).last;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('fr_FR'));

  test('des écritures au résultat fiscal, puis à l’année suivante', () {
    final s = _sources();
    final f = _fiscal(s);
    expect(f.blockers, isEmpty);
    expect(f.input.incomeCents, 1200000);
    expect(f.input.chargesCents, 760000);
    expect(f.input.generalCents, 60000);
    expect(f.result.bookedCents, 500000);
    expect(f.result.deductedCents, 440000);
    expect(f.result.taxableCents, 0);
    expect(stockTotal(f.result.deferred), 60000);
    // 2026 repart du report de 2025.
    expect(stockTotal(_fiscal(s, 2026).input.deferred), 60000);
  });

  test('frais généraux : choix demandé tant qu’il change le résultat', () {
    List<String> ids(LedgerSources s) => [
      for (final i in closingChecks(s, buildLedger(s), 2025)) i.id,
    ];
    expect(ids(_sources()), contains('fiscal:frais:2025'));
    final chosen = _sources(
      closings: [
        FiscalClosing(companyId: 'moi', year: 2025, generalInLimit: false),
      ],
    );
    expect(ids(chosen), isNot(contains('fiscal:frais:2025')));
    expect(_fiscal(chosen).result.deductedCents, 500000);
    expect(_fiscal(chosen).result.newDeficitCents, 60000);
  });

  test('cession : calcul bloqué, jamais inventé', () {
    final s = _sources(
      manual: [_entry('v', '757000', -100000), _entry('l', '706100', -100000)],
    );
    expect(_fiscal(s).blockers.single.id, 'fiscal:cession:2025');
  });

  group('Statut professionnel', () {
    final rich = [_entry('loyer', '706100', -2400000)];
    test('au-delà du seuil, les autres revenus sont demandés', () {
      expect(
        _fiscal(_sources(manual: rich)).blockers.single.id,
        'fiscal:lmp:2025',
      );
      LedgerSources other(int cents) => _sources(
        manual: rich,
        closings: [
          FiscalClosing(companyId: 'moi', year: 2025, otherIncomeCents: cents),
        ],
      );
      expect(_fiscal(other(3000000)).blockers, isEmpty);
      expect(
        _fiscal(other(1000000)).blockers.single.title,
        contains('professionnel'),
      );
    });

    test('les recettes du foyer s’additionnent', () {
      final book = _book(household: 'Martin');
      final f = _fiscal(
        _sources(
          book: book,
          books: [
            book,
            AccountingBook(
              id: 'autre',
              startDate: DateTime(2025),
              household: 'martin ',
            ),
          ],
          payments: [
            RentPayment(
              id: 'q',
              leaseId: 'l2',
              propertyId: 'p2',
              year: 2025,
              month: 3,
              rentCents: 1200000,
              chargesCents: 0,
              paidCents: 1200000,
              paymentDate: DateTime(2025, 3, 4),
              receiptNumber: '1',
            ),
          ],
        ),
      );
      expect(f.householdIncomeCents, 2400000);
      expect(f.blockers.single.id, 'fiscal:lmp:2025');
    });
  });

  test('exercice clos : le résultat est relu, pas recalculé', () {
    final frozen = computeLmnp(
      const LmnpInput(year: 2025, incomeCents: 900000, chargesCents: 1000000),
    );
    final s = _sources(
      validated: [
        JournalEntry(
          id: 'fin',
          companyId: 'moi',
          fiscalYear: 2025,
          journal: JournalCode.od,
          number: 1,
          date: DateTime(2025, 12, 31),
          lines: const [],
          origin: EntryOrigin.cloture,
          originId: '2025',
          data: {'lmnp': frozen.toJson()},
        ),
      ],
    );
    final years = fiscalYears(s, buildLedger(s), 2026);
    expect(years.first.frozen, isTrue);
    expect(years.first.result.newDeficitCents, 100000);
    expect(stockTotal(years.last.input.deficits), 100000);
    // Relecture après enregistrement.
    final again = JournalEntry.fromJson(
      (jsonDecode(jsonEncode(s.validated.single.toJson())) as Map).cast(),
    );
    expect(
      LmnpResult.fromJson((again.data!['lmnp']! as Map).cast()).toJson(),
      frozen.toJson(),
    );
  });

  test('sans résultat figé, le JSON d’une écriture ne change pas', () {
    expect(_entry('x', '615200', 1).toJson(), isNot(contains('data')));
  });

  test('liasse : bilan équilibré, chaque compte dans une case', () {
    final s = _sources();
    final b = buildLedger(s);
    final r = buildTaxReturn(
      s,
      yearEntries(s, b, 2025),
      2025,
      lmnp: _fiscal(s),
    );
    expect(r.unplaced, isEmpty);
    expect(r['actifBrut'] - r['actifAmort'], r['passif']);
    expect(r['brut'], 10000000);
    expect(r['amortissements'], 1500000);
    expect(r['loyers'], 1200000);
    expect(r['externes'], 760000);
    expect(r['dotations'], 500000);
    expect(r['comptable'], -60000);
    expect(r['nonDeduits'], 60000);
    expect(r['beneficeAvant'] - r['deficitAvant'], 0);
    // Du résultat comptable au résultat fiscal.
    expect(
      r['comptable'] + r['nonDeduits'] - r['deductions'],
      r['beneficeAvant'] - r['deficitAvant'],
    );
    expect(r['constructions.debut'], 10000000);
    expect(r['constructions.amort.debut'], 1000000);
    expect(r['constructions.amort.plus'], 500000);
    expect(r['immo.amort.fin'], r['amortissements']);
    final codes = [for (final x in r.boxes) '${x.box.form} ${x.box.code}'];
    expect(codes.toSet(), hasLength(codes.length));
    expect(r.forms.isOutdatedFor(2025), isFalse);
    expect(r.forms.isOutdatedFor(2026), isTrue);
  });

  test('simulation : la dépense réduit le bénéfice, puis crée un déficit', () {
    final s = _sources(
      manual: [_entry('loyer', '706100', -1200000, year: 2026)],
    );
    final before = simulateYear(s, 2026)!;
    // 12 000 de loyers, 5 000 d'amortissement et 5 000 mis de côté en 2025.
    expect(before.taxableCents, 200000);
    expect(before.taxCents, isNull);
    final after = simulateYear(
      withHypotheses(s, 2026, const [
        Hypothesis(kind: HypothesisKind.charge, cents: 50000),
      ]),
      2026,
      incomeTaxRate: 3000,
    )!;
    expect(after.taxableCents, 150000);
    expect(after.taxCents, 72900);
  });

  test('un compte sans case est signalé', () {
    final s = _sources(manual: [_entry('x', '471000', 1000)]);
    final r = buildTaxReturn(
      s,
      yearEntries(s, buildLedger(s), 2025),
      2025,
      lmnp: _fiscal(s),
    );
    expect(r.unplaced.single.account, '471000');
  });

  test('date limite de la liasse', () {
    // 1er mai 2026 : vendredi ; 2e jour ouvré : mardi 5.
    expect(taxReturnDeadline(2026), DateTime(2026, 5, 20));
    expect(taxReturnDeadline(2025), DateTime(2025, 5, 20));
  });

  test('FEC : colonnes, format, écritures validées seulement', () {
    final text = buildFec([
      _entry('b', '615200', 123456, number: 2),
      _entry('a', '706100', -5, number: 1),
      _entry('brouillon', '615200', 1),
    ], cash: true);
    final rows = [
      for (final l in const LineSplitter().convert(text)) l.split('\t'),
    ];
    expect(rows, hasLength(5));
    expect(rows.every((r) => r.length == 22), isTrue);
    expect(rows.first.take(4), [
      'JournalCode',
      'JournalLib',
      'EcritureNum',
      'EcritureDate',
    ]);
    expect(rows[1][2], '1');
    expect(rows[3][3], '20250615');
    expect(rows[3][11], '1234,56');
    expect(rows[3][12], '0,00');
    expect(rows[3][15], '20250701');
    expect(rows[3][18], '20250615');
    expect(rows[1].every((c) => !c.contains('\t')), isTrue);
    expect(rows[1][8], isNotEmpty);
    expect(buildFec(const [], cash: false).trim().split('\t'), hasLength(18));
    expect(
      fecName('123 456 782', DateTime(2025, 12, 31)),
      '123456782FEC20251231.txt',
    );
  });

  test('dossier annuel : PDF et archive', () async {
    final s = _sources();
    final b = buildLedger(s);
    final d = AnnualData(
      sources: s,
      build: b,
      year: 2025,
      entries: yearEntries(s, b, 2025),
      placeNames: const {'b': 'Tilleuls'},
      fiscal: _fiscal(s),
      reasons: const {'inconnu': 'x'},
    );
    expect(d.accepted, isEmpty);
    final row = assetRows(d).single;
    expect((row.chargeCents, row.accumulatedCents), (500000, 1500000));
    final pdf = await renderReportPdf(annualReport(d));
    expect(pdf.length, greaterThan(1000));
    final out = await buildAnnualZip(
      d,
      pdf: pdf,
      place: (_) => '',
      receipts: const {},
      readFile: (_) async => Uint8List(0),
    );
    final names = [
      for (final f in ZipDecoder().decodeBytes(out.zip).files) f.name,
    ];
    expect(names, contains('provisoire-123456782FEC20251231.txt'));
    expect(
      names,
      containsAll([
        'etats-2025.pdf',
        'liasse-preparatoire.csv',
        'grand-livre.csv',
      ]),
    );
  });
}
