import 'package:uuid/uuid.dart';

import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

enum LoanOperationKind {
  echeance('Échéance'),
  deblocage('Déblocage');

  const LoanOperationKind(this.label);
  final String label;
}

/// Ce qui s'est réellement passé sur un prêt : échéance prélevée ou fonds
/// débloqués. Seul le réel est comptabilisé, même s'il s'écarte du tableau.
class LoanOperation implements Entity {
  LoanOperation({
    required this.id,
    required this.loanId,
    this.kind = LoanOperationKind.echeance,
    required this.date,
    this.principalCents = 0,
    this.interestCents = 0,
    this.insuranceCents = 0,
    this.feesCents = 0,
    this.capitalizedCents = 0,
    this.expenseIds = const [],
    this.notes = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String loanId;
  final LoanOperationKind kind;
  final DateTime date;

  /// Capital remboursé (échéance) ou versé (déblocage).
  final int principalCents;
  final int interestCents;
  final int insuranceCents;
  final int feesCents;

  /// Différé total : intérêts non prélevés, ajoutés au capital dû.
  final int capitalizedCents;

  /// Factures présentées à la banque pour ce déblocage.
  final List<String> expenseIds;
  final String notes;
  final DateTime createdAt;

  bool get isDrawdown => kind == LoanOperationKind.deblocage;

  /// Montant passé sur le compte bancaire.
  int get paidCents =>
      principalCents + interestCents + insuranceCents + feesCents;

  /// Effet sur le capital restant dû.
  int get balanceChangeCents =>
      isDrawdown ? principalCents : capitalizedCents - principalCents;

  /// Une seule échéance par prêt et par mois, sur tous les appareils.
  static String monthId(String loanId, DateTime date) => const Uuid().v5(
    Namespace.url.value,
    'echeance:$loanId:${date.year}-${date.month}',
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'loanId': loanId,
    'kind': kind.name,
    'date': Dates.isoDate(date),
    'principalCents': principalCents,
    'interestCents': interestCents,
    'insuranceCents': insuranceCents,
    'feesCents': feesCents,
    'capitalizedCents': capitalizedCents,
    'expenseIds': expenseIds,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory LoanOperation.fromJson(Map<String, Object?> j) {
    int c(String k) => (j[k] as num?)?.toInt() ?? 0;
    return LoanOperation(
      id: j['id'] as String,
      loanId: j['loanId'] as String? ?? '',
      kind: LoanOperationKind.values.firstWhere(
        (k) => k.name == j['kind'],
        orElse: () => LoanOperationKind.echeance,
      ),
      date: Dates.tryParseIso(j['date']) ?? DateTime.now(),
      principalCents: c('principalCents'),
      interestCents: c('interestCents'),
      insuranceCents: c('insuranceCents'),
      feesCents: c('feesCents'),
      capitalizedCents: c('capitalizedCents'),
      expenseIds:
          (j['expenseIds'] as List?)?.cast<String>().toList() ?? const [],
      notes: j['notes'] as String? ?? '',
      createdAt: Dates.tryParseIso(j['createdAt']),
    );
  }
}

const loanOperationType = EntityType<LoanOperation>(
  store: 'loan_operations',
  sync: SyncType('operation_pret', '0t'),
  fromJson: LoanOperation.fromJson,
  label: 'Échéances et déblocages',
);
