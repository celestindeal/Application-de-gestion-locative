/// Répartit [totalCents] selon [weights], au centime : la somme des parts est
/// toujours égale au total, le reliquat d'arrondi va sur la plus grosse part.
List<int> allocate(int totalCents, List<num> weights) {
  if (weights.isEmpty) return const [];
  final sum = weights.fold<num>(0, (a, b) => a + b);
  if (sum <= 0 || weights.any((w) => w < 0)) {
    throw ArgumentError('Clé de répartition invalide : $weights');
  }
  final parts = [for (final w in weights) (totalCents * w / sum).round()];
  var biggest = 0;
  for (var i = 1; i < parts.length; i++) {
    if (parts[i].abs() > parts[biggest].abs()) biggest = i;
  }
  parts[biggest] += totalCents - parts.fold<int>(0, (a, b) => a + b);
  return parts;
}

/// Taxe foncière d'un bien : cotisations (dont ordures ménagères).
typedef PropertyTaxInput = ({int totalCents, int wasteCents});

/// Montant dû par bien : ses cotisations et sa part des frais de gestion de
/// l'avis, au prorata des cotisations.
List<int> allocatePropertyTax(
  List<PropertyTaxInput> properties,
  int managementFeesCents,
) {
  final fees = allocate(managementFeesCents, [
    for (final p in properties) p.totalCents,
  ]);
  return [for (final (i, p) in properties.indexed) p.totalCents + fees[i]];
}

/// Appel de fonds d'un syndic. [alurRefundCents] : remboursement du fonds de
/// travaux, qui vient en moins.
class SyndicCall {
  const SyndicCall({
    this.currentCents = 0,
    this.alurCents = 0,
    this.worksCents = 0,
    this.alurRefundCents = 0,
    this.recoverableCents = 0,
  });
  final int currentCents;
  final int alurCents;
  final int worksCents;
  final int alurRefundCents;

  /// Part « locatif » indiquée par le syndic.
  final int recoverableCents;

  /// Mouvement du fonds de travaux ALUR : versé − remboursé.
  int get alurMovementCents => alurCents - alurRefundCents;
  int get totalCents => currentCents + worksCents + alurMovementCents;

  /// Problème de saisie, null si tout va bien.
  String? check(int invoiceTotalCents) {
    if (recoverableCents > currentCents) {
      return 'La part récupérable dépasse les charges courantes.';
    }
    if (totalCents != invoiceTotalCents) {
      return 'Le total des lignes ne correspond pas au montant de l’appel.';
    }
    return null;
  }
}
