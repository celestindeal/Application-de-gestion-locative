import 'dart:math' as math;

import 'loan_math.dart';
import 'rentability.dart';

/// Aide à la décision sur une simulation. Calculs purs : prix à ne pas
/// dépasser, sensibilité aux hypothèses, meilleur d'une comparaison.

/// Prix d'achat le plus haut qui respecte encore la condition [ok], tout le
/// reste étant inchangé (frais de notaire estimés compris), arrondi à la
/// centaine d'euros en dessous. Null si aucun prix ne convient, ou sans prix.
///
/// [ok] ne lit que la première année : la projection est raccourcie.
int? maxPriceWhere(
  RentabilityInputs i,
  bool Function(RentabilityResult first) ok,
) {
  if (i.priceCents <= 0) return null;
  const step = 10000;
  bool fits(int steps) => ok(
    RentabilityResult(
      i.copyWith(
        priceCents: steps * step,
        holdYears: 1,
        resaleAtFirstTax: false,
      ),
    ),
  );
  if (!fits(1)) return null;
  var lo = 1, hi = i.priceCents * 3 ~/ step + 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) ~/ 2;
    fits(mid) ? lo = mid : hi = mid;
  }
  return lo * step;
}

/// Prix maximal pour un cash-flow mensuel après impôt d'au moins [cents].
int? maxPriceForCashflow(RentabilityInputs i, int cents) =>
    maxPriceWhere(i, (r) => r.monthlyCashflowAfterTax >= cents);

/// Prix maximal pour un rendement brut (coût total) d'au moins [pct] %.
int? maxPriceForYield(RentabilityInputs i, double pct) =>
    maxPriceWhere(i, (r) => r.grossYield * 100 >= pct);

/// Prix maximal pour emprunter au plus le prêt maximum accordé, s'il est
/// renseigné.
int? maxPriceForLoan(RentabilityInputs i) => i.maxLoanCents == null
    ? null
    : maxPriceWhere(i, (r) => r.inputs.loanShortfallCents == 0);

/// Un prix maximum ; [byLoan] : c'est le prêt maximum qui bloque, avant
/// l'objectif. [cents] est null si aucun prix ne convient.
typedef MaxPrice = ({int? cents, bool byLoan});

/// Le plus bas entre [goal], prix maximal d'un objectif, et ce que permet le
/// prêt maximum.
MaxPrice withinMaxLoan(RentabilityInputs i, int? goal) {
  if (goal == null || i.maxLoanCents == null) {
    return (cents: goal, byLoan: false);
  }
  final loan = maxPriceForLoan(i);
  return loan == null || loan < goal
      ? (cents: loan, byLoan: true)
      : (cents: goal, byLoan: false);
}

/// Prix à ne pas dépasser : cash-flow après impôt à l'équilibre, dans la
/// limite du prêt maximum.
MaxPrice maxPrice(RentabilityInputs i) =>
    withinMaxLoan(i, maxPriceForCashflow(i, 0));

/// Une variante d'une simulation, pour voir ce qui pèse vraiment.
typedef WhatIf = ({String label, RentabilityResult result});

/// Les hypothèses de départ, puis les mêmes avec un seul changement.
List<WhatIf> whatIfs(RentabilityInputs i) {
  int scaled(int cents, double ratio) => (cents * ratio).round();
  WhatIf when(String label, RentabilityInputs inputs) =>
      (label: label, result: RentabilityResult(inputs));
  return [
    when('Hypothèses retenues', i),
    if (i.priceCents > 0) ...[
      when(
        'Prix négocié de 5 %',
        i.copyWith(priceCents: scaled(i.priceCents, 0.95)),
      ),
      when(
        'Prix négocié de 10 %',
        i.copyWith(priceCents: scaled(i.priceCents, 0.9)),
      ),
    ],
    if (i.worksCents > 0)
      when(
        'Travaux 20 % plus chers',
        i.copyWith(worksCents: scaled(i.worksCents, 1.2)),
      ),
    if (i.hasConstruction)
      when(
        'Chantier 6 mois plus long',
        i.copyWith(constructionMonths: i.constructionMonths + 6),
      ),
    when(
      'Loyers 10 % plus bas',
      i.copyWith(monthlyRentCents: scaled(i.monthlyRentCents, 0.9)),
    ),
    when(
      'Un mois de vacance de plus par an',
      i.copyWith(vacancyPct: (i.vacancyPct + 100 / 12).clamp(0, 100)),
    ),
    if (i.loanCents > 0)
      when(
        'Taux du prêt 1 point plus haut',
        i.copyWith(loanRatePct: i.loanRatePct + 1),
      ),
  ];
}

/// Et si le terrain se vend à la fin du chantier : rembourser une partie du
/// prêt, ou récupérer l'argent (rien d'autre ne change). À part des résultats,
/// du prix maximum et des comparaisons, qui l'ignorent toujours.
class LandSale {
  const LandSale._(this.inputs, this.netCents);

  /// Null si la vente n'est pas envisagée.
  static LandSale? of(RentabilityInputs i) {
    final net = i.landSaleNetCents ?? 0;
    return net > 0 ? LandSale._(i, net) : null;
  }

  final RentabilityInputs inputs;

  /// Ce que rapporte la vente, net de tout.
  final int netCents;

  /// Part de la vente qui rembourse le prêt : au plus tout le capital.
  int get repaidCents => math.min(netCents, inputs.repaidCapitalCents);

  /// Ce qui reste une fois tout le prêt remboursé.
  int get leftoverCents => netCents - repaidCents;

  /// Prêt après le remboursement : même durée. L'assurance reste calculée sur
  /// l'emprunt initial, et s'arrête si tout est remboursé.
  LoanMath get loan => LoanMath(
    principalCents: inputs.repaidCapitalCents - repaidCents,
    insuredCents: hasLoanLeft ? inputs.loanCents : 0,
    annualRatePct: inputs.loanRatePct,
    years: inputs.loanYears,
    insuranceRatePct: inputs.loanInsurancePct,
  );

  /// Il reste un prêt à rembourser après la vente.
  bool get hasLoanLeft => repaidCents < inputs.repaidCapitalCents;

  /// Cash-flow mensuel après impôt de la première année, avec ce prêt.
  int get monthlyCashflowCents => RentabilityResult(
    inputs.copyWith(holdYears: 1, resaleAtFirstTax: false),
    loan: loan,
  ).monthlyCashflowAfterTax;
}

/// Positions de la meilleure valeur (plusieurs si égalité). Vide s'il n'y a
/// rien à départager : moins de deux valeurs, ou toutes égales.
Set<int> bestIndexes(List<num?> values, {bool higher = true}) {
  final known = values.nonNulls.toList();
  if (known.length < 2 || known.toSet().length < 2) return const {};
  final best = known.reduce((a, b) => (a > b) == higher ? a : b);
  return {
    for (final (k, v) in values.indexed)
      if (v == best) k,
  };
}
