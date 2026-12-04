/// Coût de revient d'un immeuble ou d'un lot : ce qu'il a réellement coûté
/// (achat, frais, travaux facturés, frais bancaires), base du rendement réel.
///
/// Calcul pur, sans Flutter : les écrans l'obtiennent des providers de coût.
class CostBasis {
  const CostBasis({
    this.purchaseCents = 0,
    this.feesCents = 0,
    this.worksCents = 0,
    this.loanFeesCents = 0,
    this.worksCommittedCents = 0,
  });

  /// Prix net vendeur.
  final int purchaseCents;

  /// Frais d'acquisition (notaire, agence).
  final int feesCents;

  /// Travaux facturés (factures payées ou à payer).
  final int worksCents;

  /// Frais de dossier et de garantie des emprunts.
  final int loanFeesCents;

  /// Devis acceptés pas encore facturés (dépense à venir, hors total).
  final int worksCommittedCents;

  static const zero = CostBasis();

  /// Coût de revient à date.
  int get totalCents => purchaseCents + feesCents + worksCents + loanFeesCents;

  /// Coût une fois les devis acceptés facturés.
  int get projectedCents => totalCents + worksCommittedCents;

  /// Rendement brut : loyers hors charges annuels / coût de revient.
  double? grossYield(int monthlyRentCents) =>
      totalCents <= 0 || monthlyRentCents <= 0
      ? null
      : monthlyRentCents * 12 / totalCents;

  CostBasis operator +(CostBasis o) => CostBasis(
    purchaseCents: purchaseCents + o.purchaseCents,
    feesCents: feesCents + o.feesCents,
    worksCents: worksCents + o.worksCents,
    loanFeesCents: loanFeesCents + o.loanFeesCents,
    worksCommittedCents: worksCommittedCents + o.worksCommittedCents,
  );

  /// Quote-part ([ratio] entre 0 et 1), arrondie au centime.
  CostBasis share(double ratio) => CostBasis(
    purchaseCents: (purchaseCents * ratio).round(),
    feesCents: (feesCents * ratio).round(),
    worksCents: (worksCents * ratio).round(),
    loanFeesCents: (loanFeesCents * ratio).round(),
    worksCommittedCents: (worksCommittedCents * ratio).round(),
  );

  CostBasis copyWith({int? purchaseCents}) => CostBasis(
    purchaseCents: purchaseCents ?? this.purchaseCents,
    feesCents: feesCents,
    worksCents: worksCents,
    loanFeesCents: loanFeesCents,
    worksCommittedCents: worksCommittedCents,
  );
}

/// Clé de répartition des coûts communs d'un immeuble entre ses lots :
/// au prorata des surfaces si toutes sont connues, sinon à parts égales.
/// Renvoie la part de chaque lot (somme = 1) et si les surfaces ont servi.
({Map<String, double> shares, bool bySurface}) allocationShares(
  Map<String, double?> surfaces,
) {
  if (surfaces.isEmpty) return (shares: const {}, bySurface: false);
  final known = surfaces.values.every((s) => s != null && s > 0);
  if (known) {
    final total = surfaces.values.fold<double>(0, (a, s) => a + s!);
    return (
      shares: {for (final e in surfaces.entries) e.key: e.value! / total},
      bySurface: true,
    );
  }
  final n = surfaces.length;
  return (shares: {for (final k in surfaces.keys) k: 1 / n}, bySurface: false);
}
