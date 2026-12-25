import 'dart:math' as math;

import '../../../core/format.dart';
import '../../../domain/finance/quick_study.dart';
import '../models/listing.dart';
import '../models/market_sales.dart';
import '../models/public_rents.dart';
import '../models/study_settings.dart';
import 'listing_catalog.dart';
import 'market.dart';
import 'urban.dart';
import 'zone.dart';

/// Loyer au m² retenu, avec sa source. Hors charges.
typedef RentQuote = ({int centsPerSqm, String source});

/// Hypothèses d'une étude : celles des réglages, ou celles figées avec elle.
class StudyContext {
  StudyContext({
    required this.settings,
    this.publicRents,
    this.market,
    this.sales = const {},
    this.frozenAt,
  });

  final StudySettings settings;
  final PublicRents? publicRents;

  /// Repère de prix imposé (étude figée) ; sinon tiré de [sales].
  final MarketReference? market;

  /// Ventes par code de commune.
  final Map<String, MarketSales> sales;

  /// Date de l'analyse figée, null si l'étude suit les réglages.
  final DateTime? frozenAt;

  /// À enregistrer dans la fiche. Seule la commune de [l] est gardée.
  Map<String, Object?> freeze(
    Listing l,
    String cityCode,
    DateTime now, {
    MarketReference? market,
  }) => {
    'at': now.toIso8601String(),
    'settings': settings.toJson(),
    'publicRents': publicRents == null
        ? null
        : PublicRents(
            year: publicRents!.year,
            fetchedAt: publicRents!.fetchedAt,
            communes: {cityCode: ?publicRents!.communes[cityCode]},
          ).toJson(),
    'market': (market ?? this.market)?.toJson(),
  };

  /// Contexte figé dans la fiche s'il existe, sinon le contexte actuel.
  StudyContext forListing(Listing l) {
    final f = l.study.frozen;
    if (f == null) return this;
    Map<String, Object?>? map(String key) =>
        (f[key] as Map?)?.cast<String, Object?>();
    final m = map('market'), r = map('publicRents');
    return StudyContext(
      // Une règle d'urbanisme lue depuis vaut aussi pour une étude figée.
      settings: StudySettings.fromJson(map('settings') ?? const {})
          .copyWith(rules: settings.rules),
      publicRents: r == null ? null : PublicRents.fromJson(r),
      market: m == null ? null : MarketReference.fromJson(m),
      frozenAt: Dates.tryParseIso(f['at']) ?? l.updatedAt,
    );
  }
}

/// Division : ce que les indices permettent d'espérer.
enum DivisionOutlook {
  plausible('Division plausible', 1),
  possible('Division possible', 0.5),
  none('Aucun indice de division', 0);

  const DivisionOutlook(this.label, this.share);
  final String label;
  final double share;
}

enum ScenarioKind {
  asIs('A', 'Tel quel'),
  split('B', 'Division'),
  full('C', 'Division et espaces');

  const ScenarioKind(this.code, this.label);
  final String code;
  final String label;
}

class StudyScenario {
  const StudyScenario({
    required this.kind,
    required this.area,
    required this.units,
    required this.rentCents,
    required this.worksCents,
    required this.quick,
    required this.edited,
    required this.smallUnits,
  });

  final ScenarioKind kind;

  /// Surface louable après projet.
  final double area;

  /// Logements, avec le loyer mensuel de chacun.
  final List<StudyUnit> units;
  final double rentCents;
  final double worksCents;

  /// Null si le prix est inconnu.
  final QuickStudy quick;

  /// Logements modifiés à la main.
  final bool edited;

  /// Au moins un logement sous la surface d'alerte.
  final bool smallUnits;
}

/// Un critère du score ; [share] null : donnée manquante, critère retiré.
typedef ScorePart = ({
  String label,
  double weight,
  double? share,
  String explanation,
});

enum Verdict {
  visiter('À visiter'),
  creuser('À creuser'),
  completer('À compléter'),
  faible('Faible'),
  ecartee('À écarter');

  const Verdict(this.label);
  final String label;
}

/// Part utilisable d'un espace, en %.
double usablePct(ListingSpace s, StudySettings settings) {
  // Sous 1,80 m, un espace n'est pas transformable, quoi qu'on espère.
  if (s.height != null && s.height! < 1.8) return 0;
  return s.usablePct ??
      settings.usablePct[s.type] ??
      (findingType(FindingFamily.espace, s.type)?.usablePct ?? 0).toDouble();
}

/// Surface transformable retenue. Un espace sans surface, ou peut-être déjà
/// compté dans l'habitable, n'ajoute rien.
double usableArea(ListingSpace s, StudySettings settings) =>
    s.inLiving != false ? 0 : (s.surface ?? 0) * usablePct(s, settings) / 100;

DivisionOutlook divisionOutlook(Listing l) {
  var strong = l.type == ListingType.immeuble || (l.existingUnits ?? 0) > 1;
  var medium = 0;
  for (final c in l.divisionClues) {
    switch (findingType(FindingFamily.division, c.type)?.level) {
      case FindingLevel.fort:
        strong = true;
      case FindingLevel.moyen:
        medium++;
      default:
    }
  }
  // Un bâtiment à part peut devenir un logement : indice moyen.
  if (!l.divisionClues.any((c) => c.type == 'dependance_separee') &&
      l.spaces.any(
        (s) => const {'dependance', 'grange', 'atelier'}.contains(s.type),
      )) {
    medium++;
  }
  return strong || medium >= 2
      ? DivisionOutlook.plausible
      : medium == 1
      ? DivisionOutlook.possible
      : DivisionOutlook.none;
}

FindingLevel alertLevel(ListingClue c) =>
    findingType(FindingFamily.alerte, c.type)?.level ?? FindingLevel.orange;

/// Étude complète d'une annonce. Calcul pur : rien n'est enregistré.
class ListingAnalysis {
  ListingAnalysis(this.listing, StudyContext current, this.zone)
    : context = current.forListing(listing) {
    outlook = divisionOutlook(listing);
    scenarios = _scenarios();
    parts = _parts();
  }

  final Listing listing;
  final StudyContext context;
  final Zone zone;

  /// Ventes comparables, et leur nombre quand il n'y en a pas assez.
  late final ({MarketReference? reference, int count, bool needsNearby})
  comparison = context.market != null
      ? (
          reference: context.market,
          count: context.market!.count,
          needsNearby: false,
        )
      : marketFor(listing, cityCode, context.sales, settings, DateTime.now());

  MarketReference? get market => comparison.reference;

  late final DivisionOutlook outlook;
  late final List<StudyScenario> scenarios;
  late final List<ScorePart> parts;

  StudySettings get settings => context.settings;

  /// Zone du PLU, règle de la commune et risques.
  late final UrbanView urban = UrbanView(listing, settings.rules, cityCode);

  bool get _hasRedAlert =>
      urban.refused ||
      listing.alerts.any(
        (c) => !c.confirmed && alertLevel(c) == FindingLevel.rouge,
      );

  double get extraArea =>
      listing.spaces.fold(0, (sum, s) => sum + usableArea(s, settings));

  // ---- Loyers --------------------------------------------------------------

  bool get _isHouse =>
      listing.type == ListingType.maison || listing.type == ListingType.grange;

  /// Loyer au m² d'un logement de [area] m² : saisi pour ce bien, puis relevé
  /// par l'utilisateur, puis carte de l'ANIL. Null si rien n'est connu.
  RentQuote? rentFor(double area, {required bool whole}) {
    final typed = listing.study.rentCentsPerSqm;
    if (typed != null) {
      return (centsPerSqm: typed, source: 'saisi pour ce bien');
    }
    final house = whole && _isHouse;
    final city = normalizeCity(listing.city);
    final own = [
      for (final r in settings.rents)
        if (normalizeCity(r.city) == city &&
            (r.house == null || r.house == house) &&
            area >= (r.minArea ?? 0) &&
            area <= (r.maxArea ?? double.infinity))
          r,
    ]..sort((a, b) => (b.date ?? DateTime(0)).compareTo(a.date ?? DateTime(0)));
    if (city.isNotEmpty && own.isNotEmpty) {
      final r = own.first;
      return (
        centsPerSqm: r.centsPerSqm,
        source: [
          'relevé à ${r.city}',
          if (r.date != null) 'le ${Dates.day(r.date!)}',
        ].join(' '),
      );
    }
    final code = cityCode;
    final kind = house
        ? PublicRentKind.house
        : area < 50
        ? PublicRentKind.small
        : PublicRentKind.large;
    final anil = context.publicRents?.centsPerSqm(code, kind);
    if (anil == null) return null;
    return (
      centsPerSqm: (anil * (1 - settings[StudyParam.anilCharges] / 100))
          .round(),
      source:
          'carte ANIL ${context.publicRents!.year}, ${kind.label}, hors charges '
          'estimées',
    );
  }

  String get cityCode => zone.communeOf(listing)?.code ?? listing.inseeCode;

  // ---- Travaux -------------------------------------------------------------

  /// Prix de rénovation au m² habitable, et si c'est une supposition.
  ({int cents, bool assumed}) get renovation {
    final typed = listing.study.renovationCentsPerSqm;
    if (typed != null) return (cents: typed, assumed: false);
    int of(StudyParam p) => settings[p].round();
    return switch (listing.condition) {
      ListingCondition.neuf ||
      ListingCondition.bon => (cents: 0, assumed: false),
      ListingCondition.aRafraichir => (
        cents: of(StudyParam.refresh),
        assumed: false,
      ),
      ListingCondition.aRenover || ListingCondition.grosTravaux => (
        cents: of(StudyParam.renovation),
        assumed: false,
      ),
      ListingCondition.inconnu => (
        cents: of(StudyParam.renovation),
        assumed: true,
      ),
    };
  }

  double _works(double living, double converted, int created) {
    final extras = listing.study.extras.fold(0, (s, e) => s + e.cents);
    return (living * renovation.cents +
            converted * settings[StudyParam.conversion] +
            created * settings[StudyParam.perUnit] +
            extras) *
        (1 + settings[StudyParam.contingency] / 100);
  }

  // ---- Scénarios -----------------------------------------------------------

  bool get accountingIncluded =>
      listing.study.withAccounting ?? settings.withAccounting;

  /// Charges fixes par mois.
  double get fixedChargesCents =>
      (listing.propertyTaxCents == null
          ? settings[StudyParam.propertyTax]
          : listing.propertyTaxCents! / 12) +
      settings[StudyParam.insurance] +
      (accountingIncluded ? settings[StudyParam.accounting] : 0);

  int get _existing => math.max(1, listing.existingUnits ?? 1);

  int unitsFor(double area) =>
      math.max(1, area ~/ settings[StudyParam.unitArea]);

  StudyScenario? _scenario(ScenarioKind kind) {
    final living = listing.livingArea;
    if (living == null || living <= 0) return null;
    final converted = kind == ScenarioKind.full ? extraArea : 0.0;
    final area = living + converted;
    final typed = listing.study.units[kind.code];
    final edited = typed != null && typed.isNotEmpty;
    final count = kind == ScenarioKind.asIs
        ? _existing
        : math.max(_existing, unitsFor(area));
    final plan = edited
        ? typed
        : [for (var i = 0; i < count; i++) StudyUnit(area: area / count)];
    // Un bail en cours ne s'augmente pas librement : tel quel, on garde le
    // loyer actuel.
    final current = kind == ScenarioKind.asIs && !edited
        ? listing.currentRentCents
        : null;
    final units = <StudyUnit>[];
    var rent = 0.0;
    for (final u in plan) {
      final quote = rentFor(u.area, whole: plan.length == 1);
      final r =
          u.rentCents?.toDouble() ??
          (current != null ? current / plan.length : null) ??
          (quote == null ? null : u.area * quote.centsPerSqm);
      if (r == null) return null;
      units.add(StudyUnit(area: u.area, rentCents: r.round()));
      rent += r;
    }
    final works = _works(
      living,
      converted,
      math.max(0, units.length - _existing),
    );
    return StudyScenario(
      kind: kind,
      area: units.fold(0, (s, u) => s + u.area),
      units: units,
      rentCents: rent,
      worksCents: works,
      edited: edited,
      smallUnits: units.any((u) => u.area < settings[StudyParam.minUnitArea]),
      quick: QuickStudy(
        assumptions: settings.assumptions,
        priceCents: (listing.priceCents ?? 0).toDouble(),
        worksCents: works,
        monthlyRentCents: rent,
        fixedChargesCents: fixedChargesCents,
      ),
    );
  }

  List<StudyScenario> _scenarios() {
    final a = _scenario(ScenarioKind.asIs);
    if (a == null) return const [];
    final splits = outlook != DivisionOutlook.none && !_hasRedAlert;
    final b = splits ? _scenario(ScenarioKind.split) : null;
    final c = splits && extraArea > 0 ? _scenario(ScenarioKind.full) : null;
    return [
      a,
      // Même nombre de logements : la division n'apporte rien.
      if (b != null && (b.edited || b.units.length > a.units.length)) b,
      ?c,
    ];
  }

  StudyScenario? get asIs => scenarios.firstOrNull;

  /// Meilleur scénario : le rendement si le prix est connu, sinon le prix
  /// maximum.
  StudyScenario? get best {
    double value(StudyScenario s) =>
        hasPrice ? s.quick.grossYield : maxPriceOf(s);
    return scenarios.isEmpty
        ? null
        : scenarios.reduce((a, b) => value(b) > value(a) ? b : a);
  }

  bool get hasPrice => listing.priceCents != null;

  double maxPriceOf(StudyScenario s, {double? yieldPct}) => s.quick.maxPrice(
    yieldPct: yieldPct ?? settings[StudyParam.targetYield],
    cashflowCents: settings[StudyParam.targetCashflow],
  );

  /// Prix à ne pas dépasser pour les objectifs. Null sans étude ; 0 ou moins :
  /// aucun prix ne convient.
  double? get maxPriceCents => best == null ? null : maxPriceOf(best!);

  /// Baisse nécessaire (0,37 = 37 %) ; négative : le prix convient déjà.
  double? get negotiation => !hasPrice || maxPriceCents == null
      ? null
      : 1 - math.max(0, maxPriceCents!) / listing.priceCents!;

  /// Le bien tel quel n'atteint pas l'objectif, le potentiel s'en approche.
  bool get reliesOnPotential {
    if (!hasPrice || scenarios.length < 2) return false;
    final target = settings[StudyParam.targetYield] / 100;
    return asIs!.quick.grossYield < target &&
        scenarios.skip(1).any((s) => s.quick.grossYield >= 0.75 * target);
  }

  // ---- Prix au m² ----------------------------------------------------------

  /// Prix ÷ (habitable + transformable retenu).
  double? get usefulPricePerSqm => !hasPrice || (listing.livingArea ?? 0) <= 0
      ? null
      : listing.priceCents! / (listing.livingArea! + extraArea);

  /// (Prix + travaux) ÷ surface après projet.
  double? get finishedPricePerSqm => !hasPrice || best == null
      ? null
      : (listing.priceCents! + best!.worksCents) / best!.area;

  /// Écart du prix affiché à la médiane (−0,29 = 29 % en dessous).
  double? get marketGap => listing.pricePerSqmCents == null || market == null
      ? null
      : listing.pricePerSqmCents! / market!.medianCents - 1;

  /// Écart à la médiane du prix ramené aux m² utiles.
  double? get usefulGap => usefulPricePerSqm == null || market == null
      ? null
      : usefulPricePerSqm! / market!.medianCents - 1;

  /// Écart du coût fini au quart haut des ventes, repère d'un bien en bon état.
  double? get finishedGap =>
      finishedPricePerSqm == null || market?.highCents == null
      ? null
      : finishedPricePerSqm! / market!.highCents! - 1;

  /// Prix très bas : à expliquer avant de se réjouir.
  bool get suspiciouslyLow =>
      (marketGap ?? 0) * 100 < -settings[StudyParam.marketTooLowPct];

  // ---- Score ---------------------------------------------------------------

  List<ScorePart> _parts() {
    double bound(double x) => x.clamp(0, 1).toDouble();
    final b = best;
    final target = settings[StudyParam.targetYield] / 100;
    final yieldRatio = b == null || !hasPrice ? null : b.quick.grossYield;
    final known =
        listing.hasText ||
        listing.spaces.isNotEmpty ||
        listing.divisionClues.isNotEmpty;
    final living = listing.livingArea;
    final growth = b == null || living == null ? 0.0 : b.area / living - 1;
    final travel = zone.travelOf(listing)?.minutes;
    final max = zone.settings.maxMinutes;
    final gap = marketGap;
    String pct(double v) => Pct.ratio(v, digits: 0);
    return [
      (
        label: 'Rentabilité',
        weight: settings[StudyParam.weightYield],
        share: yieldRatio == null
            ? null
            : bound((yieldRatio / target - 0.5) / 0.5),
        explanation: yieldRatio == null
            ? 'prix, surface ou loyer inconnu'
            : 'rendement ${Pct.ratio(yieldRatio)}, objectif ${Pct.ratio(target)}',
      ),
      (
        label: 'Potentiel',
        weight: settings[StudyParam.weightPotential],
        share: !known || living == null
            ? null
            : 0.6 * bound(growth / 0.5) + 0.4 * outlook.share,
        explanation: !known || living == null
            ? 'texte de l’annonce ou surface manquant'
            : '${growth > 0.005 ? '+ ${pct(growth)} de surface' : 'pas de m² en plus'}, '
                  '${outlook.label.toLowerCase()}',
      ),
      (
        label: 'Prix face au marché',
        weight: settings[StudyParam.weightMarket],
        share: gap == null ? null : bound((0.1 - gap) / 0.4),
        explanation: gap == null ? 'médiane des ventes inconnue' : gapText(gap),
      ),
      (
        label: 'Trajet',
        weight: settings[StudyParam.weightTravel],
        share: travel == null ? null : bound((max - travel) / (max / 2)),
        explanation: travel == null
            ? 'temps inconnu'
            : '${travel.ceil()} min pour une limite de $max',
      ),
      (
        label: 'Travaux',
        weight: settings[StudyParam.weightWorks],
        share: switch (listing.condition) {
          ListingCondition.aRenover || ListingCondition.grosTravaux => 1,
          ListingCondition.aRafraichir => 0.6,
          ListingCondition.bon || ListingCondition.neuf => 0,
          ListingCondition.inconnu => null,
        },
        explanation: listing.condition.label.toLowerCase(),
      ),
    ];
  }

  double get _totalWeight => parts.fold(0, (s, p) => s + p.weight);
  double get _knownWeight =>
      parts.fold(0, (s, p) => s + (p.share == null ? 0 : p.weight));

  /// Part des critères connus (0,8 = 80 %).
  double get completeness =>
      _totalWeight == 0 ? 0 : _knownWeight / _totalWeight;

  /// Score sur 100, ramené aux critères connus ; null si aucun ne l'est.
  double? get score => _knownWeight == 0
      ? null
      : parts.fold(0.0, (s, p) => s + p.weight * (p.share ?? 0)) /
            _knownWeight *
            100;

  // ---- Verdict -------------------------------------------------------------

  /// Avis de l'outil et ses raisons. Le choix de l'utilisateur (l'étape de la
  /// fiche) reste à part et n'est jamais changé.
  late final ({Verdict verdict, List<String> reasons}) opinion = _opinion();

  ({Verdict verdict, List<String> reasons}) _opinion() {
    final out = [
      for (final c in listing.alerts)
        if (!c.confirmed && alertLevel(c) == FindingLevel.rouge)
          findingType(FindingFamily.alerte, c.type)?.label ?? c.type,
      if (urban.refused) 'logement supplémentaire refusé par la commune',
      switch (zone.stateOf(listing)) {
        ZoneState.excluded => 'commune exclue',
        ZoneState.outside => 'hors zone',
        _ => '',
      },
      if (hasPrice &&
          scenarios.isNotEmpty &&
          scenarios
                  .map((s) => s.quick.projectCostCents)
                  .reduce((a, b) => math.min(a, b)) >
              settings[StudyParam.maxTotal])
        'coût total au-dessus du maximum',
    ].where((s) => s.isNotEmpty).toList();
    if (out.isNotEmpty) return (verdict: Verdict.ecartee, reasons: out);
    if (completeness < 0.6) {
      return (
        verdict: Verdict.completer,
        reasons: [
          for (final p in parts)
            if (p.share == null) p.explanation,
        ],
      );
    }
    final doubts = [
      ...urban.doubts,
      for (final c in listing.alerts)
        if (!c.confirmed && alertLevel(c) != FindingLevel.rouge)
          findingType(FindingFamily.alerte, c.type)?.label ?? c.type,
      if ((negotiation ?? 0) * 100 > settings[StudyParam.maxNegotiation])
        'négociation de ${Pct.ratio(negotiation, digits: 0)} nécessaire',
    ];
    final s = score!;
    if (s >= settings[StudyParam.digScore] && doubts.isNotEmpty) {
      return (verdict: Verdict.creuser, reasons: doubts);
    }
    if (s >= settings[StudyParam.visitScore]) {
      return (verdict: Verdict.visiter, reasons: const []);
    }
    return (
      verdict: s >= settings[StudyParam.digScore]
          ? Verdict.creuser
          : Verdict.faible,
      reasons: const [],
    );
  }
}

/// Ce qui mérite d'être regardé tout de suite, ou null.
String? signalOf(ListingAnalysis a, DateTime now) {
  final l = a.listing;
  if (l.stage == ListingStage.ecartee || a.opinion.verdict == Verdict.ecartee) {
    return null;
  }
  final max = a.maxPriceCents;
  if (l.prices.length > 1 && max != null) {
    final before = l.prices[l.prices.length - 2], last = l.prices.last;
    if (before.priceCents > max &&
        last.priceCents <= max &&
        now.difference(last.date).inDays <= 30) {
      return 'Baisse : passée sous le prix max';
    }
  }
  return l.stage == ListingStage.nouvelle &&
          a.opinion.verdict != Verdict.completer &&
          (a.score ?? 0) >= a.settings[StudyParam.alertScore]
      ? 'Très bien notée'
      : null;
}

/// « 29 % sous la médiane », « 12 % au-dessus de la médiane ».
String gapText(double gap) {
  final pct = Pct.ratio(gap.abs(), digits: 0);
  return gap.abs() < 0.005
      ? 'au niveau de la médiane'
      : gap < 0
      ? '$pct sous la médiane'
      : '$pct au-dessus de la médiane';
}
