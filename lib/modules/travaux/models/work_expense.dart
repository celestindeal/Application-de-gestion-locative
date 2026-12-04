import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Devis ou facture.
enum ExpenseKind {
  devis('Devis'),
  facture('Facture');

  const ExpenseKind(this.label);
  final String label;
}

/// État d'un devis ou d'une facture.
enum ExpenseStatus {
  enAttente('En attente', ExpenseKind.devis),
  accepte('Accepté', ExpenseKind.devis),
  refuse('Refusé', ExpenseKind.devis),
  aPayer('À payer', ExpenseKind.facture),
  paye('Payée', ExpenseKind.facture);

  const ExpenseStatus(this.label, this.kind);
  final String label;
  final ExpenseKind kind;

  static List<ExpenseStatus> of(ExpenseKind k) =>
      values.where((s) => s.kind == k).toList();
}

/// Un devis ou une facture d'un chantier.
class WorkExpense implements Entity {
  WorkExpense({
    required this.id,
    required this.projectId,
    required this.label,
    this.kind = ExpenseKind.devis,
    ExpenseStatus? status,
    this.taskId,
    this.contactId,
    this.amountCents = 0,
    DateTime? date,
    this.dueDate,
    this.reference = '',
    this.quoteId,
    this.notes = '',
    DateTime? createdAt,
  }) : status = status != null && status.kind == kind
           ? status
           : ExpenseStatus.of(kind).first,
       date = date ?? DateTime.now(),
       createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String projectId;
  final String label;
  final ExpenseKind kind;
  final ExpenseStatus status;

  /// Tâche du planning concernée.
  final String? taskId;

  /// Artisan / fournisseur (annuaire).
  final String? contactId;

  /// Montant TTC.
  final int amountCents;

  /// Date du devis ou de la facture.
  final DateTime date;

  /// Échéance de paiement (facture) ou fin de validité (devis).
  final DateTime? dueDate;
  final String reference;

  /// Devis dont découle la facture : il n'est alors plus compté comme
  /// engagement, pour ne pas compter deux fois.
  final String? quoteId;
  final String notes;
  final DateTime createdAt;

  bool get isQuote => kind == ExpenseKind.devis;

  WorkExpense copyWith({ExpenseStatus? status}) => WorkExpense(
    id: id,
    projectId: projectId,
    label: label,
    kind: kind,
    status: status ?? this.status,
    taskId: taskId,
    contactId: contactId,
    amountCents: amountCents,
    date: date,
    dueDate: dueDate,
    reference: reference,
    quoteId: quoteId,
    notes: notes,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'projectId': projectId,
    'label': label,
    'kind': kind.name,
    'status': status.name,
    'taskId': taskId,
    'contactId': contactId,
    'amountCents': amountCents,
    'date': Dates.isoDate(date),
    'dueDate': dueDate == null ? null : Dates.isoDate(dueDate!),
    'reference': reference,
    'quoteId': quoteId,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory WorkExpense.fromJson(Map<String, Object?> j) {
    final kind = ExpenseKind.values.firstWhere(
      (k) => k.name == j['kind'],
      orElse: () => ExpenseKind.devis,
    );
    return WorkExpense(
      id: j['id'] as String,
      projectId: j['projectId'] as String? ?? '',
      label: j['label'] as String? ?? '',
      kind: kind,
      status: ExpenseStatus.values
          .where((s) => s.name == j['status'])
          .firstOrNull,
      taskId: j['taskId'] as String?,
      contactId: j['contactId'] as String?,
      amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
      date: Dates.tryParseIso(j['date']),
      dueDate: Dates.tryParseIso(j['dueDate']),
      reference: j['reference'] as String? ?? '',
      quoteId: j['quoteId'] as String?,
      notes: j['notes'] as String? ?? '',
      createdAt: Dates.tryParseIso(j['createdAt']),
    );
  }
}

const workExpenseType = EntityType<WorkExpense>(
  store: 'work_expenses',
  sync: SyncType('devis_facture', '0k'),
  fromJson: WorkExpense.fromJson,
  label: 'Devis et factures',
);

/// Budget d'un chantier : prévu, engagé (devis acceptés + factures),
/// payé (factures réglées).
class WorkBudget {
  WorkBudget({int? plannedCents, required List<WorkExpense> expenses}) {
    final invoicedQuotes = expenses
        .where((e) => !e.isQuote && e.quoteId != null)
        .map((e) => e.quoteId)
        .toSet();
    var committed = 0, paid = 0, pending = 0, invoiced = 0;
    for (final e in expenses) {
      switch (e.status) {
        case ExpenseStatus.accepte:
          if (!invoicedQuotes.contains(e.id)) committed += e.amountCents;
        case ExpenseStatus.enAttente:
          pending += e.amountCents;
        case ExpenseStatus.aPayer:
          committed += e.amountCents;
          invoiced += e.amountCents;
        case ExpenseStatus.paye:
          committed += e.amountCents;
          invoiced += e.amountCents;
          paid += e.amountCents;
        case ExpenseStatus.refuse:
          break;
      }
    }
    this.plannedCents = plannedCents ?? 0;
    committedCents = committed;
    paidCents = paid;
    pendingQuotesCents = pending;
    invoicedCents = invoiced;
  }

  /// Factures reçues (payées ou non) : la dépense réalisée.
  late final int invoicedCents;

  /// Devis acceptés pas encore facturés : la dépense à venir.
  int get uninvoicedCommittedCents => committedCents - invoicedCents;

  late final int plannedCents;
  late final int committedCents;
  late final int paidCents;

  /// Devis reçus pas encore décidés.
  late final int pendingQuotesCents;

  int get remainingToPayCents => committedCents - paidCents;

  /// Écart engagé - prévu (positif = dépassement).
  int get overrunCents => committedCents - plannedCents;
}
