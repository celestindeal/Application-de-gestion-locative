import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import '../../../domain/finance/loan_math.dart';

/// Un emprunt bancaire réel (amortissable, mensualités constantes).
class Loan implements Entity {
  Loan({
    required this.id,
    required this.label,
    this.bank = '',
    this.companyId,
    this.buildingId,
    this.principalCents = 0,
    this.annualRatePct = 0,
    this.years = 20,
    this.insuranceRatePct = 0,
    this.deferralMonths = 0,
    required this.startDate,
    this.feesCents = 0,
    this.notes = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String label;
  final String bank;

  /// Société emprunteuse (null = nom propre).
  final String? companyId;

  /// Immeuble financé.
  final String? buildingId;
  final int principalCents;

  /// Taux nominal annuel, en %.
  final double annualRatePct;
  final int years;

  /// Taux annuel d'assurance, en % du capital initial.
  final double insuranceRatePct;
  final int deferralMonths;

  /// Date de la première échéance.
  final DateTime startDate;

  /// Frais de dossier et de garantie.
  final int feesCents;
  final String notes;
  final DateTime createdAt;

  LoanMath get math => LoanMath(
    principalCents: principalCents,
    annualRatePct: annualRatePct,
    years: years,
    insuranceRatePct: insuranceRatePct,
    deferralMonths: deferralMonths,
  );

  /// Date de l'échéance n° [month] (1 = première).
  DateTime dueDate(int month) =>
      DateTime(startDate.year, startDate.month + month - 1, startDate.day);

  DateTime get endDate => dueDate(math.months);

  /// Nombre d'échéances passées à la date [at] (incluse).
  int paymentsMadeAt(DateTime at) {
    if (at.isBefore(startDate)) return 0;
    var n = (at.year - startDate.year) * 12 + at.month - startDate.month + 1;
    if (at.day < startDate.day) n--;
    return n.clamp(0, math.months);
  }

  /// Capital restant dû à la date [at].
  int remainingAt(DateTime at) => math.remainingAfter(paymentsMadeAt(at));

  bool isRepaidAt(DateTime at) => paymentsMadeAt(at) >= math.months;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'bank': bank,
    'companyId': companyId,
    'buildingId': buildingId,
    'principalCents': principalCents,
    'annualRatePct': annualRatePct,
    'years': years,
    'insuranceRatePct': insuranceRatePct,
    'deferralMonths': deferralMonths,
    'startDate': Dates.isoDate(startDate),
    'feesCents': feesCents,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Loan.fromJson(Map<String, Object?> j) => Loan(
    id: j['id'] as String,
    label: j['label'] as String? ?? '',
    bank: j['bank'] as String? ?? '',
    companyId: j['companyId'] as String?,
    buildingId: j['buildingId'] as String?,
    principalCents: (j['principalCents'] as num?)?.toInt() ?? 0,
    annualRatePct: (j['annualRatePct'] as num?)?.toDouble() ?? 0,
    years: (j['years'] as num?)?.toInt() ?? 20,
    insuranceRatePct: (j['insuranceRatePct'] as num?)?.toDouble() ?? 0,
    deferralMonths: (j['deferralMonths'] as num?)?.toInt() ?? 0,
    startDate: Dates.tryParseIso(j['startDate']) ?? DateTime.now(),
    feesCents: (j['feesCents'] as num?)?.toInt() ?? 0,
    notes: j['notes'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const loanType = EntityType<Loan>(
  store: 'loans',
  sync: SyncType('emprunt', '0f'),
  fromJson: Loan.fromJson,
  label: 'Emprunts',
);
