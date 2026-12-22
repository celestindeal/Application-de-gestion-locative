import '../../domain/finance/cost_basis.dart';
import '../financement/models/loan.dart';
import '../location/models/lease.dart';
import '../location/models/rent_payment.dart';
import 'models/charge.dart';

/// Bilan d'une année d'exploitation d'un immeuble ou d'un lot : loyers
/// encaissés, charges, emprunts, cash-flow et rendement net réels.
///
/// Calcul pur (sans Flutter), testé dans `test/charges_test.dart`.
class AnnualAnalysis {
  const AnnualAnalysis({
    required this.year,
    this.rentsCents = 0,
    this.expectedRentsCents = 0,
    this.charges = const {},
    this.loanInterestCents = 0,
    this.loanPrincipalCents = 0,
    this.loanInsuranceCents = 0,
    this.cost = CostBasis.zero,
  });

  final int year;

  /// Loyers et provisions encaissés pour les mois de l'année.
  final int rentsCents;

  /// Loyers et provisions dus selon les baux (mois couverts × montant).
  final int expectedRentsCents;

  /// Charges payées dans l'année, par nature.
  final Map<ChargeCategory, int> charges;

  /// Échéances d'emprunt de l'année.
  final int loanInterestCents;
  final int loanPrincipalCents;
  final int loanInsuranceCents;

  /// Coût de revient (base du rendement net).
  final CostBasis cost;

  int get chargesCents => charges.values.fold(0, (s, c) => s + c);

  /// Impôts sur les revenus (IR, IS, prélèvements sociaux).
  int get taxCents => charges[ChargeCategory.impot] ?? 0;

  /// Charges d'exploitation, hors impôts sur les revenus.
  int get operatingChargesCents => chargesCents - taxCents;
  int get loanCents =>
      loanInterestCents + loanPrincipalCents + loanInsuranceCents;

  /// Loyers - charges d'exploitation (avant emprunt et impôt).
  int get netOperatingCents => rentsCents - operatingChargesCents;
  int get cashflowBeforeTaxCents => netOperatingCents - loanCents;

  /// Ce qui reste réellement après tout : charges, emprunts, impôts.
  int get cashflowCents => cashflowBeforeTaxCents - taxCents;

  /// Loyers dus non encaissés (impayés, retards).
  int get unpaidCents =>
      expectedRentsCents > rentsCents ? expectedRentsCents - rentsCents : 0;

  /// Rendement net : (loyers - charges d'exploitation) / coût de revient.
  double? get netYield => cost.totalCents <= 0 || rentsCents <= 0
      ? null
      : netOperatingCents / cost.totalCents;

  /// Rendement brut sur loyers encaissés.
  double? get grossYield => cost.totalCents <= 0 || rentsCents <= 0
      ? null
      : rentsCents / cost.totalCents;

  bool get isEmpty =>
      rentsCents == 0 &&
      expectedRentsCents == 0 &&
      chargesCents == 0 &&
      loanCents == 0;

  /// Bilan de l'année [year].
  ///
  /// [charges] sont comptées en entier, [sharedCharges] et [loans] à hauteur
  /// de [share] (quote-part d'un lot dans l'immeuble ; 1 pour l'immeuble).
  static AnnualAnalysis compute({
    required int year,
    Iterable<RentPayment> payments = const [],
    Iterable<Lease> leases = const [],
    Iterable<Charge> charges = const [],
    Iterable<Charge> sharedCharges = const [],
    Iterable<Loan> loans = const [],
    double share = 1,
    CostBasis cost = CostBasis.zero,
  }) {
    final byCat = <ChargeCategory, double>{};
    for (final c in charges.where((c) => c.year == year)) {
      byCat[c.category] = (byCat[c.category] ?? 0) + c.amountCents;
    }
    for (final c in sharedCharges.where((c) => c.year == year)) {
      byCat[c.category] = (byCat[c.category] ?? 0) + c.amountCents * share;
    }

    var interest = 0, principal = 0, insurance = 0;
    for (final loan in loans) {
      for (final row in loan.math.schedule()) {
        if (loan.dueDate(row.month).year != year) continue;
        interest += row.interestCents;
        principal += row.principalCents;
        insurance += row.insuranceCents;
      }
    }

    var expected = 0;
    for (final l in leases) {
      for (var m = 1; m <= 12; m++) {
        if (!l.coversMonth(year, m)) continue;
        // Le montant convenu au paiement prime ; sinon le prorata du bail.
        final paid = payments
            .where((p) => p.leaseId == l.id && p.year == year && p.month == m)
            .firstOrNull;
        expected += paid?.dueCents ?? l.totalForMonth(year, m);
      }
    }

    return AnnualAnalysis(
      year: year,
      rentsCents: payments
          .where((p) => p.year == year)
          .fold(0, (s, p) => s + p.paidCents),
      expectedRentsCents: expected,
      charges: {
        for (final e in byCat.entries)
          if (e.value.round() != 0) e.key: e.value.round(),
      },
      loanInterestCents: (interest * share).round(),
      loanPrincipalCents: (principal * share).round(),
      loanInsuranceCents: (insurance * share).round(),
      cost: cost,
    );
  }
}
