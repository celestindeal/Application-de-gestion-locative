import 'dart:math' as math;

/// Une ligne du tableau d'amortissement d'un prêt (montants en centimes).
class LoanRow {
  const LoanRow({
    required this.month,
    required this.paymentCents,
    required this.interestCents,
    required this.principalCents,
    required this.insuranceCents,
    required this.remainingCents,
  });

  /// Numéro de l'échéance (1 = première).
  final int month;

  /// Échéance hors assurance (intérêts + capital).
  final int paymentCents;
  final int interestCents;
  final int principalCents;
  final int insuranceCents;

  /// Capital restant dû après cette échéance.
  final int remainingCents;

  int get totalCents => paymentCents + insuranceCents;
}

/// Prêt amortissable à échéances constantes, avec différé partiel
/// facultatif (pendant le différé : intérêts + assurance seulement).
///
/// Calcul pur, sans dépendance à Flutter : utilisé par le simulateur de
/// rentabilité et par les emprunts réels.
class LoanMath {
  const LoanMath({
    required this.principalCents,
    required this.annualRatePct,
    required this.years,
    this.insuranceRatePct = 0,
    this.deferralMonths = 0,
    this.insuredCents,
  });

  final int principalCents;

  /// Taux nominal annuel, en % (ex. 3.5).
  final double annualRatePct;
  final int years;

  /// Taux annuel d'assurance emprunteur, en % du capital assuré.
  final double insuranceRatePct;

  /// Mois de différé partiel (inclus dans la durée totale).
  final int deferralMonths;

  /// Capital assuré, s'il diffère de [principalCents] : après un différé
  /// total, l'assurance reste calculée sur l'emprunt initial.
  final int? insuredCents;

  int get months => years * 12;
  double get _r => annualRatePct / 100 / 12;

  /// Assurance mensuelle (sur le capital assuré).
  int get monthlyInsuranceCents =>
      ((insuredCents ?? principalCents) * insuranceRatePct / 100 / 12).round();

  /// Échéance mensuelle hors assurance, après le différé.
  int get monthlyPaymentCents {
    final n = months - deferralMonths;
    if (principalCents <= 0 || n <= 0) return 0;
    if (_r == 0) return (principalCents / n).round();
    return (principalCents * _r / (1 - math.pow(1 + _r, -n))).round();
  }

  int get monthlyTotalCents => monthlyPaymentCents + monthlyInsuranceCents;

  /// Tableau d'amortissement complet. La dernière échéance solde le capital
  /// restant (écarts d'arrondi).
  List<LoanRow> schedule() {
    final rows = <LoanRow>[];
    var remaining = principalCents;
    final pay = monthlyPaymentCents;
    final ins = monthlyInsuranceCents;
    for (var m = 1; m <= months && principalCents > 0; m++) {
      final interest = (remaining * _r).round();
      int principal;
      int payment;
      if (m <= deferralMonths) {
        principal = 0;
        payment = interest;
      } else if (m == months) {
        principal = remaining;
        payment = interest + principal;
      } else {
        principal = math.min(remaining, pay - interest);
        payment = interest + principal;
      }
      remaining -= principal;
      rows.add(
        LoanRow(
          month: m,
          paymentCents: payment,
          interestCents: interest,
          principalCents: principal,
          insuranceCents: ins,
          remainingCents: remaining,
        ),
      );
    }
    return rows;
  }

  /// Coût total du crédit (intérêts + assurance).
  int get totalCostCents =>
      schedule().fold(0, (s, r) => s + r.interestCents + r.insuranceCents);

  /// Capital restant dû après [monthsPaid] échéances.
  int remainingAfter(int monthsPaid) {
    if (monthsPaid <= 0) return principalCents;
    final rows = schedule();
    if (monthsPaid >= rows.length) return 0;
    return rows[monthsPaid - 1].remainingCents;
  }

  /// Totaux par année de prêt (1 = 12 premières échéances).
  ({int interest, int principal, int insurance, int payments}) yearTotals(
    int year,
  ) {
    final rows = schedule().skip((year - 1) * 12).take(12);
    var i = 0, p = 0, a = 0, t = 0;
    for (final r in rows) {
      i += r.interestCents;
      p += r.principalCents;
      a += r.insuranceCents;
      t += r.totalCents;
    }
    return (interest: i, principal: p, insurance: a, payments: t);
  }
}

/// Taux de rendement interne annuel de [flows] (le premier est en général
/// négatif : l'apport). [dates] : date de chaque flux, en années depuis le
/// départ ; sans elles, un flux par an à partir de l'année 0. Null si
/// introuvable.
double? internalRateOfReturn(List<double> flows, {List<double>? dates}) {
  assert(dates == null || dates.length == flows.length);
  double npv(double rate) {
    var v = 0.0;
    for (var i = 0; i < flows.length; i++) {
      v += flows[i] / math.pow(1 + rate, dates?[i] ?? i);
    }
    return v;
  }

  var lo = -0.99, hi = 10.0;
  var fLo = npv(lo), fHi = npv(hi);
  if (fLo.isNaN || fHi.isNaN || fLo * fHi > 0) return null;
  for (var i = 0; i < 200; i++) {
    final mid = (lo + hi) / 2;
    final f = npv(mid);
    if (f.abs() < 1e-6) return mid;
    if (fLo * f < 0) {
      hi = mid;
      fHi = f;
    } else {
      lo = mid;
      fLo = f;
    }
  }
  return (lo + hi) / 2;
}
