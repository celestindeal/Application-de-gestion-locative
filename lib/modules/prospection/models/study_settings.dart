import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import '../../../domain/finance/quick_study.dart';
import 'listing_checks.dart';

enum StudySection {
  goals('Objectifs'),
  works('Travaux'),
  finance('Achat et prêt'),
  charges('Charges'),
  rents('Loyers et logements'),
  score('Score et verdict'),
  market('Prix de marché');

  const StudySection(this.label);
  final String label;
}

enum StudyUnitKind { euros, pct, sqm, years, points, months, count, minutes }

/// Un réglage de l'étude : clé stable, valeur de départ et limites. Les
/// montants sont en centimes.
enum StudyParam {
  targetYield(
    StudySection.goals,
    'Rendement brut visé',
    StudyUnitKind.pct,
    10,
    1,
    30,
  ),
  targetCashflow(
    StudySection.goals,
    'Cash-flow visé par mois',
    StudyUnitKind.euros,
    5000,
    0,
    1000000,
  ),
  maxTotal(
    StudySection.goals,
    'Coût total maximum, travaux compris',
    StudyUnitKind.euros,
    40000000,
    100000,
    1000000000,
  ),
  renovation(
    StudySection.works,
    'À rénover, par m²',
    StudyUnitKind.euros,
    41600,
    0,
    500000,
    'Intérieur, fenêtres et volets. Intérieur seul : 250 €.',
  ),
  refresh(
    StudySection.works,
    'À rafraîchir, par m²',
    StudyUnitKind.euros,
    6000,
    0,
    500000,
    'Matériaux seuls.',
  ),
  conversion(
    StudySection.works,
    'Transformer une dépendance, par m²',
    StudyUnitKind.euros,
    65000,
    0,
    500000,
    'Hypothèse sans devis, à confirmer.',
  ),
  perUnit(
    StudySection.works,
    'Par logement créé',
    StudyUnitKind.euros,
    400000,
    0,
    10000000,
    'Démarches et raccordements.',
  ),
  roof(
    StudySection.works,
    'Toiture à refaire, par m²',
    StudyUnitKind.euros,
    9460,
    0,
    500000,
    '86 € hors taxes, TVA à 10 % comprise.',
  ),
  contingency(StudySection.works, 'Imprévus', StudyUnitKind.pct, 20, 0, 100),
  notary(StudySection.finance, 'Frais de notaire', StudyUnitKind.pct, 8, 0, 20),
  guarantee(
    StudySection.finance,
    'Garantie et dossier, du prêt',
    StudyUnitKind.pct,
    2,
    0,
    10,
  ),
  downPayment(
    StudySection.finance,
    'Apport, du coût total',
    StudyUnitKind.pct,
    10,
    0,
    100,
  ),
  loanRate(
    StudySection.finance,
    'Taux du prêt',
    StudyUnitKind.pct,
    3.85,
    0,
    15,
  ),
  loanYears(
    StudySection.finance,
    'Durée du prêt',
    StudyUnitKind.years,
    25,
    1,
    30,
  ),
  loanInsurance(
    StudySection.finance,
    'Assurance du prêt, par an',
    StudyUnitKind.pct,
    0.3,
    0,
    3,
  ),
  propertyTax(
    StudySection.charges,
    'Taxe foncière par mois, si inconnue',
    StudyUnitKind.euros,
    9000,
    0,
    1000000,
  ),
  insurance(
    StudySection.charges,
    'Assurance propriétaire par mois',
    StudyUnitKind.euros,
    3300,
    0,
    1000000,
  ),
  accounting(
    StudySection.charges,
    'Comptabilité et banque par mois',
    StudyUnitKind.euros,
    11000,
    0,
    1000000,
    'À ne pas compter si la société possède déjà d’autres biens.',
  ),
  rentTax(
    StudySection.charges,
    'Contribution sur les revenus locatifs',
    StudyUnitKind.pct,
    2.5,
    0,
    20,
    'Société à l’IS, sur les loyers.',
  ),
  vacancy(StudySection.charges, 'Vacance', StudyUnitKind.pct, 4, 0, 50),
  maintenance(StudySection.charges, 'Entretien', StudyUnitKind.pct, 5, 0, 50),
  unitArea(
    StudySection.rents,
    'Surface visée par logement',
    StudyUnitKind.sqm,
    40,
    10,
    300,
  ),
  minUnitArea(StudySection.rents, 'Alerte sous', StudyUnitKind.sqm, 25, 9, 200),
  anilCharges(
    StudySection.rents,
    'Charges à retirer des loyers ANIL',
    StudyUnitKind.pct,
    10,
    0,
    50,
    'Ils sont publiés charges comprises.',
  ),
  visitScore(
    StudySection.score,
    '« À visiter » à partir de',
    StudyUnitKind.points,
    65,
    0,
    100,
  ),
  digScore(
    StudySection.score,
    '« À creuser » à partir de',
    StudyUnitKind.points,
    40,
    0,
    100,
  ),
  maxNegotiation(
    StudySection.score,
    'Négociation jugée forte au-delà de',
    StudyUnitKind.pct,
    25,
    0,
    100,
  ),
  marginScore(
    StudySection.score,
    '« Juste à côté » montré à partir de',
    StudyUnitKind.points,
    70,
    0,
    100,
  ),
  alertScore(
    StudySection.score,
    'Alerte immédiate à partir de',
    StudyUnitKind.points,
    75,
    0,
    100,
  ),
  weightYield(
    StudySection.score,
    'Poids : rentabilité',
    StudyUnitKind.points,
    35,
    0,
    100,
  ),
  weightPotential(
    StudySection.score,
    'Poids : m² en plus et division',
    StudyUnitKind.points,
    25,
    0,
    100,
  ),
  weightMarket(
    StudySection.score,
    'Poids : prix face au marché',
    StudyUnitKind.points,
    20,
    0,
    100,
  ),
  weightTravel(
    StudySection.score,
    'Poids : trajet',
    StudyUnitKind.points,
    10,
    0,
    100,
  ),
  weightWorks(
    StudySection.score,
    'Poids : travaux',
    StudyUnitKind.points,
    10,
    0,
    100,
  ),
  marketMonths(
    StudySection.market,
    'Ventes des derniers',
    StudyUnitKind.months,
    36,
    6,
    60,
  ),
  marketAreaPct(
    StudySection.market,
    'Surface comparable à plus ou moins',
    StudyUnitKind.pct,
    30,
    5,
    100,
  ),
  marketMinSales(
    StudySection.market,
    'Nombre minimum de ventes',
    StudyUnitKind.count,
    10,
    3,
    50,
  ),
  marketTooLowPct(
    StudySection.market,
    'Prix suspect sous la médiane de',
    StudyUnitKind.pct,
    50,
    10,
    90,
  );

  const StudyParam(
    this.section,
    this.label,
    this.unit,
    this.initial,
    this.min,
    this.max, [
    this.helper,
  ]);
  final StudySection section;
  final String label;
  final StudyUnitKind unit;
  final num initial;
  final num min;
  final num max;
  final String? helper;
}

/// Loyer hors charges relevé par l'utilisateur, au m² et par mois.
class RentReference {
  const RentReference({
    required this.city,
    required this.centsPerSqm,
    this.house,
    this.minArea,
    this.maxArea,
    this.date,
    this.source = '',
  });

  /// Commune, comparée sans accents.
  final String city;
  final int centsPerSqm;

  /// Maison ou appartement ; null : les deux.
  final bool? house;
  final double? minArea;
  final double? maxArea;
  final DateTime? date;
  final String source;

  Map<String, Object?> toJson() => {
    'city': city,
    'centsPerSqm': centsPerSqm,
    'house': house,
    'minArea': minArea,
    'maxArea': maxArea,
    'date': date == null ? null : Dates.isoDate(date!),
    'source': source,
  };

  factory RentReference.fromJson(Map<String, Object?> j) => RentReference(
    city: j['city'] as String? ?? '',
    centsPerSqm: (j['centsPerSqm'] as num?)?.toInt() ?? 0,
    house: j['house'] as bool?,
    minArea: (j['minArea'] as num?)?.toDouble(),
    maxArea: (j['maxArea'] as num?)?.toDouble(),
    date: Dates.tryParseIso(j['date']),
    source: j['source'] as String? ?? '',
  );
}

/// Hypothèses, objectifs, loyers relevés et dictionnaire (une seule fiche).
class StudySettings implements Entity {
  StudySettings({
    this.values = const {},
    this.withAccounting = true,
    this.rents = const [],
    this.rules = const [],
    this.usablePct = const {},
    this.dictionary = const {},
    this.priceGridUrl = '',
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  static const settingsId = '00000000-0000-4000-8000-000000000003';

  @override
  String get id => settingsId;

  /// Valeurs modifiées seulement, par nom de [StudyParam].
  final Map<String, num> values;

  /// Compter les frais de comptabilité (première acquisition d'une société).
  final bool withAccounting;
  final List<RentReference> rents;

  /// Règles d'urbanisme lues, par commune et par zone.
  final List<CommuneRule> rules;

  /// Part utilisable modifiée, par type d'espace, en %.
  final Map<String, double> usablePct;

  /// Expressions modifiées, par clé du catalogue (`famille:type`).
  final Map<String, List<String>> dictionary;

  /// Lien vers la grille de prix personnelle, pour chiffrer après la visite.
  final String priceGridUrl;
  final DateTime updatedAt;

  double operator [](StudyParam p) => (values[p.name] ?? p.initial)
      .toDouble()
      .clamp(p.min.toDouble(), p.max.toDouble());

  QuickAssumptions get assumptions => QuickAssumptions(
    notaryPct: this[StudyParam.notary],
    guaranteePct: this[StudyParam.guarantee],
    downPaymentPct: this[StudyParam.downPayment],
    loanRatePct: this[StudyParam.loanRate],
    loanYears: this[StudyParam.loanYears].round(),
    loanInsurancePct: this[StudyParam.loanInsurance],
    rentSharePct:
        this[StudyParam.rentTax] +
        this[StudyParam.vacancy] +
        this[StudyParam.maintenance],
  );

  /// Copie avec des réglages remplacés ; la valeur de départ n'est pas gardée.
  StudySettings withParams(Map<StudyParam, num> changes) {
    final next = {...values};
    for (final e in changes.entries) {
      e.value == e.key.initial
          ? next.remove(e.key.name)
          : next[e.key.name] = e.value;
    }
    return copyWith(values: next);
  }

  StudySettings copyWith({
    Map<String, num>? values,
    bool? withAccounting,
    List<RentReference>? rents,
    List<CommuneRule>? rules,
    Map<String, double>? usablePct,
    Map<String, List<String>>? dictionary,
    String? priceGridUrl,
  }) => StudySettings(
    values: values ?? this.values,
    withAccounting: withAccounting ?? this.withAccounting,
    rents: rents ?? this.rents,
    rules: rules ?? this.rules,
    usablePct: usablePct ?? this.usablePct,
    dictionary: dictionary ?? this.dictionary,
    priceGridUrl: priceGridUrl ?? this.priceGridUrl,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'values': values,
    'withAccounting': withAccounting,
    'rents': [for (final r in rents) r.toJson()],
    'rules': [for (final r in rules) r.toJson()],
    'usablePct': usablePct,
    'dictionary': dictionary,
    'priceGridUrl': priceGridUrl,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory StudySettings.fromJson(Map<String, Object?> j) => StudySettings(
    values: {
      for (final e in ((j['values'] as Map?) ?? const {}).entries)
        if (e.value is num) '${e.key}': e.value as num,
    },
    withAccounting: j['withAccounting'] as bool? ?? true,
    rents: [
      for (final r in (j['rents'] as List?) ?? const [])
        RentReference.fromJson((r as Map).cast<String, Object?>()),
    ],
    rules: [
      for (final r in (j['rules'] as List?) ?? const [])
        CommuneRule.fromJson((r as Map).cast<String, Object?>()),
    ],
    usablePct: {
      for (final e in ((j['usablePct'] as Map?) ?? const {}).entries)
        '${e.key}': (e.value as num).toDouble(),
    },
    dictionary: {
      for (final e in ((j['dictionary'] as Map?) ?? const {}).entries)
        '${e.key}': (e.value as List).cast<String>().toList(),
    },
    priceGridUrl: j['priceGridUrl'] as String? ?? '',
    updatedAt: Dates.tryParseIso(j['updatedAt']),
  );
}

const studySettingsType = EntityType<StudySettings>(
  store: 'study_settings',
  sync: SyncType('reglage_etude', '1f'),
  fromJson: StudySettings.fromJson,
  label: 'Hypothèses des annonces',
);
