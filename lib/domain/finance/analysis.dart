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
