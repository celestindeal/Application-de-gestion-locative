import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import 'expense.dart';

/// Dépense qui revient. [automatic] : enregistrée seule à chaque échéance ;
/// sinon proposée, à confirmer.
class RecurringExpense implements Entity {
  RecurringExpense({
    required this.id,
    this.companyId = '',
    this.supplier = '',
    this.amountCents = 0,
    this.everyMonths = 1,
    required this.startDate,
    this.endDate,
    this.line = const ExpenseLine(),
    this.payer,
    this.payerName = '',
    this.skipped = const [],
    this.automatic = false,
    this.noReceiptReason = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String companyId;
  final String supplier;
  final int amountCents;
  final int everyMonths;

  /// Première échéance ; son jour est repris chaque fois.
  final DateTime startDate;
  final DateTime? endDate;

  /// Catégorie et bien (le montant est celui du modèle).
  final ExpenseLine line;
  final PayerKind? payer;
  final String payerName;

  /// Échéances ignorées (« aaaa-mm-jj »).
  final List<String> skipped;
  final bool automatic;

  /// Motif d'absence de justificatif, repris dans chaque dépense.
  final String noReceiptReason;
  final DateTime createdAt;

  /// Échéances jusqu'au [until] inclus.
  Iterable<DateTime> occurrences(DateTime until) sync* {
    if (everyMonths < 1) return;
    for (var i = 0; ; i++) {
      final m = startDate.month + i * everyMonths;
      final last = DateTime(startDate.year, m + 1, 0).day;
      final d = DateTime(
        startDate.year,
        m,
        startDate.day > last ? last : startDate.day,
      );
      if (d.isAfter(until) || (endDate != null && d.isAfter(endDate!))) return;
      yield d;
    }
  }

  /// Identifiant de la dépense d'une échéance : le même sur tous les
  /// appareils, donc jamais confirmée deux fois.
  String expenseIdFor(DateTime date) => const Uuid().v5(
    Namespace.url.value,
    'depense:$id:${Dates.isoDate(date)}',
  );

  Expense expenseFor(DateTime date) => Expense(
    id: expenseIdFor(date),
    companyId: companyId,
    supplier: supplier,
    invoiceDate: date,
    paymentDate: date,
    totalCents: amountCents,
    payer: payer,
    payerName: payerName,
    lines: [line.copyWith(amountCents: amountCents)],
    noReceiptReason: noReceiptReason,
    recurringId: id,
  );

  /// La même, validée si rien ne manque.
  Expense validatedExpenseFor(DateTime date) {
    final e = expenseFor(date);
    return e.isComplete ? e.copyWith(state: ExpenseState.validee) : e;
  }

  RecurringExpense skip(DateTime date) => RecurringExpense(
    id: id,
    companyId: companyId,
    supplier: supplier,
    amountCents: amountCents,
    everyMonths: everyMonths,
    startDate: startDate,
    endDate: endDate,
    line: line,
    payer: payer,
    payerName: payerName,
    skipped: [...skipped, Dates.isoDate(date)],
    automatic: automatic,
    noReceiptReason: noReceiptReason,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'companyId': companyId,
    'supplier': supplier,
    'amountCents': amountCents,
    'everyMonths': everyMonths,
    'startDate': Dates.isoDate(startDate),
    'endDate': endDate == null ? null : Dates.isoDate(endDate!),
    'line': line.toJson(),
    'payer': payer?.name,
    'payerName': payerName,
    'skipped': skipped,
    'automatic': automatic,
    'noReceiptReason': noReceiptReason,
    'createdAt': createdAt.toIso8601String(),
  };

  factory RecurringExpense.fromJson(Map<String, Object?> j) => RecurringExpense(
    id: j['id'] as String,
    companyId: j['companyId'] as String? ?? '',
    supplier: j['supplier'] as String? ?? '',
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    everyMonths: (j['everyMonths'] as num?)?.toInt() ?? 1,
    startDate: Dates.tryParseIso(j['startDate']) ?? DateTime.now(),
    endDate: Dates.tryParseIso(j['endDate']),
    line: ExpenseLine.fromJson(
      (j['line'] as Map?)?.cast<String, Object?>() ?? const {},
    ),
    payer: PayerKind.values.where((p) => p.name == j['payer']).firstOrNull,
    payerName: j['payerName'] as String? ?? '',
    skipped: (j['skipped'] as List?)?.cast<String>().toList() ?? const [],
    automatic: j['automatic'] as bool? ?? false,
    noReceiptReason: j['noReceiptReason'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const recurringExpenseType = EntityType<RecurringExpense>(
  store: 'recurring_expenses',
  sync: SyncType('modele_recurrent', '0o'),
  fromJson: RecurringExpense.fromJson,
  label: 'Dépenses récurrentes',
);

/// « Il manque peut-être » : une alerte justifiée par l'utilisateur.
class CheckDismissal implements Entity {
  CheckDismissal({required this.id, required this.reason, DateTime? createdAt})
    : createdAt = createdAt ?? DateTime.now();

  /// Identifiant de l'alerte (`MissingCharge.id`).
  @override
  final String id;
  final String reason;
  final DateTime createdAt;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'reason': reason,
    'createdAt': createdAt.toIso8601String(),
  };

  factory CheckDismissal.fromJson(Map<String, Object?> j) => CheckDismissal(
    id: j['id'] as String,
    reason: j['reason'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const checkDismissalType = EntityType<CheckDismissal>(
  store: 'check_dismissals',
  sync: SyncType('alerte_justifiee', '0p'),
  fromJson: CheckDismissal.fromJson,
  label: 'Alertes justifiées',
);
