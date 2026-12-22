import 'depreciation.dart';
import 'fiscal_rules.dart';
import 'lmnp_tax.dart';

/// Données d'un exercice soumis à l'impôt sur les sociétés.
class IsInput {
  const IsInput({
    required this.year,
    required this.start,
    required this.end,
    required this.resultCents,
    this.addedCents = 0,
    this.removedCents = 0,
    this.turnoverCents = 0,
    this.capitalPaidUp,
    this.individualsShare,
    this.deficits = const [],
  });
  final int year;

  /// Premier et dernier jour de l'exercice.
  final DateTime start;
  final DateTime end;

  /// Résultat comptable avant impôt.
  final int resultCents;

  /// Charges non déductibles, et déductions.
  final int addedCents;
  final int removedCents;
  final int turnoverCents;

  /// Conditions du taux réduit (null : pas encore renseigné).
  final bool? capitalPaidUp;

  /// Part du capital détenue par des personnes, en centièmes de pour cent.
  final int? individualsShare;
  final List<TaxStock> deficits;

  IsInput copyWith({int? resultCents}) => IsInput(
    year: year,
    start: start,
    end: end,
    resultCents: resultCents ?? this.resultCents,
    addedCents: addedCents,
    removedCents: removedCents,
    turnoverCents: turnoverCents,
    capitalPaidUp: capitalPaidUp,
    individualsShare: individualsShare,
    deficits: deficits,
  );
}

/// Impôt sur les sociétés d'un exercice, étape par étape.
class IsResult {
  const IsResult({
    required this.year,
    required this.beforeDeficitsCents,
    required this.usedDeficitCents,
    required this.newDeficitCents,
    required this.baseCents,
    required this.reducedBaseCents,
    required this.reducedTaxCents,
    required this.taxCents,
    required this.reduced,
    required this.deficits,
  });
  final int year;

  /// Résultat fiscal avant déficits antérieurs.
  final int beforeDeficitsCents;
  final int usedDeficitCents;
  final int newDeficitCents;

  /// Base imposable, au centime.
  final int baseCents;

  /// Part de la base au taux réduit, et son impôt.
  final int reducedBaseCents;
  final int reducedTaxCents;

  /// Impôt, arrondi à l'euro.
  final int taxCents;

  /// Le taux réduit s'applique.
  final bool reduced;
  final List<TaxStock> deficits;

  Map<String, Object?> toJson() => {
    'year': year,
    'beforeDeficits': beforeDeficitsCents,
    'usedDeficit': usedDeficitCents,
    'newDeficit': newDeficitCents,
    'base': baseCents,
    'reducedBase': reducedBaseCents,
    'reducedTax': reducedTaxCents,
    'tax': taxCents,
    'reduced': reduced,
    'deficits': [for (final s in deficits) s.toJson()],
  };

  factory IsResult.fromJson(Map<String, Object?> j) {
    int n(String k) => (j[k] as num?)?.toInt() ?? 0;
    return IsResult(
      year: n('year'),
      beforeDeficitsCents: n('beforeDeficits'),
      usedDeficitCents: n('usedDeficit'),
      newDeficitCents: n('newDeficit'),
      baseCents: n('base'),
      reducedBaseCents: n('reducedBase'),
      reducedTaxCents: n('reducedTax'),
      taxCents: n('tax'),
      reduced: j['reduced'] as bool? ?? false,
      deficits: [
        for (final x in (j['deficits'] as List?) ?? const [])
          TaxStock.fromJson((x as Map).cast<String, Object?>()),
      ],
    );
  }
}

/// Conditions du taux réduit : null si une réponse manque.
bool? reducedRateAllowed(IsInput i) {
  final turnover = FiscalRules.at(FiscalRules.reducedTurnover, i.end).value;
  final share = FiscalRules.at(FiscalRules.reducedShare, i.end).value;
  if (i.turnoverCents > turnover ||
      i.capitalPaidUp == false ||
      (i.individualsShare != null && i.individualsShare! < share)) {
    return false;
  }
  return i.capitalPaidUp == null || i.individualsShare == null ? null : true;
}

int _euro(num cents) => (cents / 100).round() * 100;

IsResult computeIs(IsInput i) {
  int rule(String code) => FiscalRules.at(code, i.end).value;
  int low(int a, int b) => a < b ? a : b;
  final before = i.resultCents + i.addedCents - i.removedCents;
  final profit = before > 0 ? before : 0;

  // Déficits antérieurs : sans limite de durée, plafonnés par an.
  final cap = rule(FiscalRules.deficitCap);
  final allowed = profit <= cap
      ? profit
      : cap + ((profit - cap) * rule(FiscalRules.deficitShare) / 10000).round();
  final stocks = [...i.deficits]..sort((a, b) => a.year - b.year);
  var left = allowed;
  final rest = <TaxStock>[];
  for (final s in stocks) {
    final take = low(left, s.cents);
    left -= take;
    if (s.cents > take) {
      rest.add(TaxStock(year: s.year, cents: s.cents - take));
    }
  }
  final used = allowed - left;
  final base = profit - used;

  // La base est arrondie à l'euro, le seuil suit la durée de l'exercice.
  final rounded = _euro(base);
  final reduced = reducedRateAllowed(i) ?? false;
  final days = days360(i.start, i.end).clamp(0, 360);
  final threshold = reduced
      ? (rule(FiscalRules.reducedThreshold) * days / 360).round()
      : 0;
  final low1 = low(rounded, threshold);
  final tax1 = low1 * rule(FiscalRules.reducedRate) / 10000;
  final tax2 = (rounded - low1) * rule(FiscalRules.normalRate) / 10000;
  final deficit = before < 0 ? -before : 0;
  return IsResult(
    year: i.year,
    beforeDeficitsCents: before,
    usedDeficitCents: used,
    newDeficitCents: deficit,
    baseCents: base,
    reducedBaseCents: low1,
    reducedTaxCents: tax1.round(),
    taxCents: _euro(tax1 + tax2),
    reduced: reduced,
    deficits: [
      ...rest,
      if (deficit > 0) TaxStock(year: i.year, cents: deficit),
    ],
  );
}

/// Acomptes de l'exercice suivant, d'après l'impôt de celui-ci. Vide si
/// l'entreprise en est dispensée.
List<({DateTime date, int cents})> isInstalments(int taxCents, int nextYear) {
  final limit = FiscalRules.at(
    FiscalRules.instalmentExemption,
    DateTime(nextYear),
  ).value;
  if (taxCents <= limit) return const [];
  final quarter = _euro(taxCents / 4);
  return [
    for (final (n, month) in const [3, 6, 9, 12].indexed)
      (
        date: DateTime(nextYear, month, 15),
        cents: n == 3 ? taxCents - 3 * quarter : quarter,
      ),
  ];
}

/// Contribution sur les revenus locatifs due pour ce logement ? L'âge
/// s'apprécie au 1er janvier (null : année d'achèvement inconnue).
bool? rentTaxDue(int? builtIn, int year) => builtIn == null
    ? null
    : year - builtIn >
          FiscalRules.at(FiscalRules.rentTaxAge, DateTime(year)).value;

int rentTaxOf(int rentCents, int year) =>
    (rentCents *
            FiscalRules.at(FiscalRules.rentTaxRate, DateTime(year)).value /
            10000)
        .round();
