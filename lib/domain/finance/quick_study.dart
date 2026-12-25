import 'dart:math' as math;

/// Rentabilité rapide d'une annonce, avant impôt, pour décider d'une visite.
/// Montants en centimes, gardés en décimales : on n'arrondit qu'à l'affichage.
/// L'étude détaillée reste celle des simulations du projet.
class QuickAssumptions {
  const QuickAssumptions({
    this.notaryPct = 8,
    this.guaranteePct = 2,
    this.downPaymentPct = 10,
    this.loanRatePct = 3.85,
    this.loanYears = 25,
    this.loanInsurancePct = 0.3,
    this.rentSharePct = 11.5,
  });

  /// Frais de notaire, en % du prix.
  final double notaryPct;

  /// Garantie et dossier, en % du prêt.
  final double guaranteePct;

  /// Apport, en % du coût total.
  final double downPaymentPct;
  final double loanRatePct;
  final int loanYears;

  /// Par an, en % du capital initial.
  final double loanInsurancePct;

  /// Part des loyers perdue ou réservée : contribution, vacance, entretien.
  final double rentSharePct;

  double get _loanShare => 1 - downPaymentPct / 100;

  /// Part du coût financé qui paie vraiment le projet.
  double get _netShare => 1 - guaranteePct / 100 * _loanShare;

  /// Mensualité, assurance comprise, pour 1 emprunté.
  double get paymentPerUnit {
    final r = loanRatePct / 1200, n = loanYears * 12;
    final annuity = r == 0 ? 1 / n : r / (1 - math.pow(1 + r, -n));
    return annuity + loanInsurancePct / 1200;
  }
}

class QuickStudy {
  const QuickStudy({
    required this.assumptions,
    required this.priceCents,
    required this.worksCents,
    required this.monthlyRentCents,
    required this.fixedChargesCents,
  });

  final QuickAssumptions assumptions;
  final double priceCents;
  final double worksCents;
  final double monthlyRentCents;

  /// Charges fixes mensuelles : taxe foncière, assurance, comptabilité.
  final double fixedChargesCents;

  double get _priceFactor => 1 + assumptions.notaryPct / 100;

  double get projectCostCents => priceCents * _priceFactor + worksCents;

  /// Loyers annuels ÷ coût du projet (0,08 = 8 %).
  double get grossYield =>
      projectCostCents <= 0 ? 0 : monthlyRentCents * 12 / projectCostCents;

  double get loanCents =>
      assumptions._loanShare * projectCostCents / assumptions._netShare;

  double get monthlyPaymentCents => loanCents * assumptions.paymentPerUnit;

  double get _beforeLoan =>
      monthlyRentCents * (1 - assumptions.rentSharePct / 100) -
      fixedChargesCents;

  double get monthlyCashflowCents => _beforeLoan - monthlyPaymentCents;

  /// Prix à ne pas dépasser pour un rendement brut de [pct] %. Négatif : aucun
  /// prix ne convient.
  double maxPriceForYield(double pct) =>
      (monthlyRentCents * 12 / (pct / 100) - worksCents) / _priceFactor;

  /// Prix à ne pas dépasser pour un cash-flow mensuel de [cents].
  double maxPriceForCashflow(double cents) {
    final a = assumptions;
    final project = a._loanShare == 0
        ? double.infinity
        : (_beforeLoan - cents) /
              (a._loanShare * a.paymentPerUnit) *
              a._netShare;
    return (project - worksCents) / _priceFactor;
  }

  double maxPrice({required double yieldPct, required double cashflowCents}) =>
      math.min(maxPriceForYield(yieldPct), maxPriceForCashflow(cashflowCents));
}
