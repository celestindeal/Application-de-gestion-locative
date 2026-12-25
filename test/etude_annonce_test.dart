import 'package:flutter_test/flutter_test.dart';
import 'package:gestion_locative/domain/finance/quick_study.dart';
import 'package:gestion_locative/modules/prospection/logic/market.dart';
import 'package:gestion_locative/modules/prospection/logic/study.dart';
import 'package:gestion_locative/modules/prospection/logic/zone.dart';
import 'package:gestion_locative/modules/prospection/models/listing.dart';
import 'package:gestion_locative/modules/prospection/models/prospect_settings.dart';
import 'package:gestion_locative/modules/prospection/models/public_rents.dart';
import 'package:gestion_locative/modules/prospection/models/study_settings.dart';
import 'package:gestion_locative/modules/prospection/models/travel_table.dart';

const _market = MarketReference(medianCents: 180000, highCents: 230000);

final _zone = Zone(
  ProspectSettings(originLon: 2, originLat: 47, maxMinutes: 15),
  TravelTable(
    originLon: 2,
    originLat: 47,
    communes: const [
      CommuneTravel(
        code: '99001',
        name: 'Aigremont',
        lon: 2,
        lat: 47,
        minutes: 10.9,
      ),
    ],
  ),
);

/// Cas T3 : petite maison, grandes dépendances.
Listing _house({
  List<ListingClue> division = const [ListingClue(type: 'compteurs')],
  List<ListingClue> alerts = const [],
  List<ListingSpace> spaces = const [
    ListingSpace(type: 'dependance', surface: 50, surfaceSource: 'annonce'),
  ],
  ListingStudy study = const ListingStudy(rentCentsPerSqm: 1000),
  int? price = 9000000,
}) => Listing(
  id: 'l',
  type: ListingType.maison,
  city: 'Aigremont',
  prices: [
    if (price != null) PricePoint(date: DateTime(2026), priceCents: price),
  ],
  livingArea: 70,
  existingUnits: 1,
  condition: ListingCondition.aRenover,
  spaces: spaces,
  divisionClues: division,
  alerts: alerts,
  study: study,
);

ListingAnalysis _study(
  Listing l, {
  MarketReference? market = _market,
  StudySettings? settings,
  PublicRents? rents,
}) => ListingAnalysis(
  l,
  StudyContext(
    settings: settings ?? StudySettings(),
    market: market,
    publicRents: rents,
  ),
  _zone,
);

int _euros(double cents) => (cents / 100).round();

void main() {
  test('T3 : petite maison, grandes dépendances', () {
    final a = _study(_house());
    expect(a.scenarios.map((s) => s.kind), [
      ScenarioKind.asIs,
      ScenarioKind.full,
    ]);
    final [asIs, full] = a.scenarios;
    expect((asIs.area, asIs.units.length), (70, 1));
    expect((full.area, full.units.length), (110, 2));
    expect([asIs, full].map((s) => _euros(s.worksCents)), [34944, 70944]);
    expect([asIs, full].map((s) => _euros(s.rentCents)), [700, 1100]);
    expect([asIs, full].map((s) => _euros(s.quick.projectCostCents)), [
      132144,
      168144,
    ]);
    expect(asIs.quick.grossYield, closeTo(0.0636, 0.0001));
    expect(full.quick.grossYield, closeTo(0.0785, 0.0001));
    expect([asIs, full].map((s) => _euros(s.quick.monthlyCashflowCents)), [
      -273,
      -99,
    ]);
    expect([asIs, full].map((s) => _euros(s.quick.maxPriceForYield(10))), [
      45422,
      56533,
    ]);
    expect([asIs, full].map((s) => _euros(s.quick.maxPriceForCashflow(5000))), [
      30070,
      62408,
    ]);
    expect(a.listing.pricePerSqmCents, 128571);
    expect(_euros(a.usefulPricePerSqm!), 818);
    expect(_euros(a.finishedPricePerSqm!), 1463);
    expect(_euros(a.maxPriceCents!), 56533);
    expect(a.negotiation, closeTo(0.37, 0.005));
    expect(a.reliesOnPotential, isTrue);
  });

  test('T4 : score et verdict', () {
    final a = _study(_house());
    expect(a.score, closeTo(79.7, 0.05));
    expect(a.completeness, 1);
    expect(a.opinion.verdict, Verdict.creuser);
    expect(a.opinion.reasons.single, contains('négociation de 37'));
    final b = _study(_house(), market: null);
    expect(b.score, closeTo(75.5, 0.05));
    expect(b.completeness, closeTo(0.8, 1e-9));
  });

  test('T5 et T6 : cas réels chiffrés', () {
    const five = QuickStudy(
      assumptions: QuickAssumptions(),
      priceCents: 21500000,
      worksCents: 0,
      monthlyRentCents: 1303000 / 12,
      fixedChargesCents: 23900,
    );
    expect(_euros(five.monthlyCashflowCents), -437);
    expect(_euros(five.maxPriceForCashflow(5000)), closeTo(124658, 1));
    const bare = QuickStudy(
      assumptions: QuickAssumptions(rentSharePct: 2.5),
      priceCents: 21500000,
      worksCents: 0,
      monthlyRentCents: 1303000 / 12,
      fixedChargesCents: 23900,
    );
    expect(_euros(bare.monthlyCashflowCents), -339);
    const six = QuickStudy(
      assumptions: QuickAssumptions(),
      priceCents: 1,
      worksCents: 16500000,
      monthlyRentCents: 4037800 / 12,
      fixedChargesCents: 0,
    );
    expect(_euros(six.maxPriceForYield(10)), 221093);
  });

  test('nombre de logements : 83 et 98 m² en donnent deux', () {
    final a = _study(_house());
    expect([83.0, 98.0, 70.0, 20.0].map(a.unitsFor), [2, 2, 1, 1]);
  });

  test('espaces : inconnu, trop bas ou peut-être déjà compté', () {
    double extra(ListingSpace s) => _study(_house(spaces: [s])).extraArea;
    expect(extra(const ListingSpace(type: 'dependance')), 0);
    expect(extra(const ListingSpace(type: 'sous_sol', surface: 40)), 20);
    expect(
      extra(const ListingSpace(type: 'sous_sol', surface: 40, height: 1.6)),
      0,
    );
    expect(
      extra(const ListingSpace(type: 'combles', surface: 40, inLiving: null)),
      0,
    );
    expect(extra(const ListingSpace(type: 'cave', surface: 40)), 0);
    expect(
      extra(const ListingSpace(type: 'cave', surface: 40, usablePct: 60)),
      24,
    );
  });

  test('sans indice ou avec alerte rouge : pas de division', () {
    final plain = _study(_house(division: const [], spaces: const []));
    expect(plain.outlook, DivisionOutlook.none);
    expect(plain.scenarios, hasLength(1));
    final red = _study(_house(alerts: const [ListingClue(type: 'viager')]));
    expect(red.scenarios, hasLength(1));
    expect(red.opinion.verdict, Verdict.ecartee);
    final orange = _study(
      _house(price: 5000000, alerts: const [ListingClue(type: 'servitude')]),
    );
    expect(orange.opinion.reasons, ['Servitude ou droit de passage']);
    final treated = _study(
      _house(
        price: 5000000,
        alerts: const [ListingClue(type: 'servitude', confirmed: true)],
      ),
    );
    expect(treated.opinion.verdict, Verdict.visiter);
  });

  test('données absentes : jamais comptées comme 0', () {
    final a = _study(
      Listing(id: 'x', city: 'Aigremont', type: ListingType.maison),
      market: null,
    );
    expect(a.scenarios, isEmpty);
    expect(a.maxPriceCents, isNull);
    expect(a.negotiation, isNull);
    expect(a.opinion.verdict, Verdict.completer);
    // Sans prix, le prix à ne pas dépasser reste calculable.
    final b = _study(_house(price: null));
    expect(_euros(b.maxPriceCents!), 56533);
    expect(b.usefulPricePerSqm, isNull);
  });

  test('loyers : saisi, puis relevé, puis ANIL sans les charges', () {
    final rents = PublicRents(
      year: 2025,
      communes: const {
        '99001': {'house': 800, 'small': 1200, 'large': 900},
      },
    );
    final own = StudySettings(
      rents: const [
        RentReference(city: 'AIGREMONT', centsPerSqm: 965, house: false),
      ],
    );
    RentQuote? quote(ListingStudy s, StudySettings st, {bool whole = true}) =>
        _study(
          _house(study: s),
          settings: st,
          rents: rents,
        ).rentFor(whole ? 70 : 40, whole: whole);
    const typed = ListingStudy(rentCentsPerSqm: 1000);
    expect(quote(typed, own)!.centsPerSqm, 1000);
    expect(quote(const ListingStudy(), own, whole: false)!.centsPerSqm, 965);
    // Relevé d'appartement : il ne vaut pas pour une maison entière.
    expect(quote(const ListingStudy(), own)!.centsPerSqm, 720);
    expect(
      quote(const ListingStudy(), StudySettings(), whole: false)!.centsPerSqm,
      1080,
    );
  });

  test('analyse figée : changer le taux ne la modifie pas', () {
    final before = _study(_house());
    final frozen = _house(
      study: ListingStudy(
        rentCentsPerSqm: 1000,
        frozen: before.context.freeze(
          before.listing,
          '99001',
          DateTime(2026, 12, 25),
        ),
      ),
    );
    final harder = StudySettings().withParams({StudyParam.loanRate: 6});
    expect(
      _study(_house(), settings: harder).best!.quick.monthlyCashflowCents,
      isNot(before.best!.quick.monthlyCashflowCents),
    );
    // Aller-retour par le stockage compris.
    final reread = _study(Listing.fromJson(frozen.toJson()), settings: harder);
    expect(
      reread.best!.quick.monthlyCashflowCents,
      before.best!.quick.monthlyCashflowCents,
    );
    expect(reread.context.frozenAt, DateTime(2026, 12, 25));
  });

  test('logements modifiés à la main', () {
    final l = _house(
      study: const ListingStudy(
        rentCentsPerSqm: 1000,
        units: {
          'C': [StudyUnit(area: 70), StudyUnit(area: 20, rentCents: 35000)],
        },
      ),
    );
    final c = _study(l).scenarios.last;
    expect((c.edited, c.smallUnits, _euros(c.rentCents)), (true, true, 1050));
  });
}
