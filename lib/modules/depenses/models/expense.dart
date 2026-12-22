import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import 'expense_category.dart';

enum ExpenseState {
  aCompleter('À compléter'),
  validee('Validée'),

  /// Passée en écriture (lot comptabilité) : verrouillée.
  comptabilisee('Comptabilisée'),
  annulee('Annulée');

  const ExpenseState(this.label);
  final String label;
}

/// Qui a payé.
enum PayerKind {
  entite("Compte de l'entité"),
  personne('Compte personnel'),
  especes('Espèces');

  const PayerKind(this.label);
  final String label;
}

/// Réponse à « charge ou immobilisation ? », gardée en cas de contrôle.
class CapitalDecision {
  const CapitalDecision({
    required this.capitalized,
    required this.reason,
    required this.by,
    required this.date,
  });
  final bool capitalized;
  final String reason;
  final String by;
  final DateTime date;

  Map<String, Object?> toJson() => {
    'capitalized': capitalized,
    'reason': reason,
    'by': by,
    'date': Dates.isoDate(date),
  };

  static CapitalDecision? fromJson(Object? j) => j is! Map
      ? null
      : CapitalDecision(
          capitalized: j['capitalized'] as bool? ?? false,
          reason: j['reason'] as String? ?? '',
          by: j['by'] as String? ?? '',
          date: Dates.tryParseIso(j['date']) ?? DateTime.now(),
        );
}

/// Une ligne de ventilation. Le montant peut être négatif (remboursement du
/// fonds de travaux déduit d'un appel).
class ExpenseLine {
  const ExpenseLine({
    this.category,
    this.buildingId,
    this.propertyId,
    this.general = false,
    this.amountCents = 0,
    this.recoverableCents = 0,
    this.periodStart,
    this.periodEnd,
    this.decision,
  });

  final ExpenseCategory? category;
  final String? buildingId;

  /// Lot concerné (null = tout l'immeuble).
  final String? propertyId;

  /// Frais de l'entité, sans bien (comptable…). Ni bien ni général : à
  /// compléter.
  final bool general;
  final int amountCents;

  /// Part récupérable sur le locataire.
  final int recoverableCents;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final CapitalDecision? decision;

  bool get hasPlace => general || buildingId != null;

  ExpenseLine copyWith({
    ExpenseCategory? category,
    String? buildingId,
    int? amountCents,
  }) => ExpenseLine(
    category: category ?? this.category,
    buildingId: buildingId ?? this.buildingId,
    propertyId: propertyId,
    general: buildingId != null ? false : general,
    amountCents: amountCents ?? this.amountCents,
    recoverableCents: recoverableCents,
    periodStart: periodStart,
    periodEnd: periodEnd,
    decision: decision,
  );

  Map<String, Object?> toJson() => {
    'category': category?.name,
    'buildingId': buildingId,
    'propertyId': propertyId,
    'general': general,
    'amountCents': amountCents,
    'recoverableCents': recoverableCents,
    'periodStart': periodStart == null ? null : Dates.isoDate(periodStart!),
    'periodEnd': periodEnd == null ? null : Dates.isoDate(periodEnd!),
    'decision': decision?.toJson(),
  };

  factory ExpenseLine.fromJson(Map<String, Object?> j) => ExpenseLine(
    category: ExpenseCategory.fromName(j['category']),
    buildingId: j['buildingId'] as String?,
    propertyId: j['propertyId'] as String?,
    general: j['general'] as bool? ?? false,
    amountCents: (j['amountCents'] as num?)?.toInt() ?? 0,
    recoverableCents: (j['recoverableCents'] as num?)?.toInt() ?? 0,
    periodStart: Dates.tryParseIso(j['periodStart']),
    periodEnd: Dates.tryParseIso(j['periodEnd']),
    decision: CapitalDecision.fromJson(j['decision']),
  );
}

/// Une dépense réelle : charge d'exploitation, facture de chantier, meuble…
/// Elle existe une seule fois dans l'application, ventilée en lignes.
class Expense implements Entity {
  Expense({
    required this.id,
    this.companyId = '',
    this.supplier = '',
    this.contactId,
    this.label = '',
    this.invoiceNumber = '',
    required this.invoiceDate,
    this.paymentDate,
    this.dueDate,
    this.totalCents = 0,
    this.payer,
    this.payerName = '',
    this.state = ExpenseState.aCompleter,
    this.lines = const [ExpenseLine()],
    this.receiptIds = const [],
    this.noReceiptReason = '',
    this.workProjectId,
    this.taskId,
    this.quoteId,
    this.recurringId,
    this.loanClaim = '',
    this.expectedFile = '',
    this.openingLineId = '',
    this.legacyType = '',
    this.legacyId = '',
    this.notes = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;

  /// Entité (société ou personne) qui supporte la dépense.
  final String companyId;
  final String supplier;
  final String? contactId;

  /// Objet (« Ravalement », « Appel T1 »).
  final String label;
  final String invoiceNumber;
  final DateTime invoiceDate;

  /// Null = pas encore payée.
  final DateTime? paymentDate;
  final DateTime? dueDate;

  /// Total TTC.
  final int totalCents;
  final PayerKind? payer;

  /// Personne qui a payé sur son compte.
  final String payerName;
  final ExpenseState state;
  final List<ExpenseLine> lines;
  final List<String> receiptIds;

  /// Motif d'absence de justificatif.
  final String noReceiptReason;
  final String? workProjectId;

  /// Tâche du planning et devis d'origine (facture de chantier).
  final String? taskId;
  final String? quoteId;
  final String? recurringId;

  /// Suivi du remboursement par le prêt (« Remboursé », « Non demandé »…),
  /// repris du journal ; exploité avec les déblocages d'emprunt.
  final String loanClaim;

  /// Nom de la facture dans le journal importé, pour la retrouver.
  final String expectedFile;

  /// Dette des soldes de départ que ce paiement vient solder : ce n'est alors
  /// pas une charge de l'année.
  final String openingLineId;

  /// Élément d'origine repris (`charge`, `facture`, `journal`).
  final String legacyType;
  final String legacyId;
  final String notes;
  final DateTime createdAt;

  bool get isCancelled => state == ExpenseState.annulee;
  bool get isLocked => state == ExpenseState.comptabilisee;
  DateTime get effectiveDate => paymentDate ?? invoiceDate;

  String get title => supplier.isNotEmpty
      ? supplier
      : label.isNotEmpty
      ? label
      : lines.firstOrNull?.category?.label ?? 'Dépense';

  int get linesCents => lines.fold(0, (s, l) => s + l.amountCents);
  bool get hasReceipt => receiptIds.isNotEmpty;

  /// Ce qui manque pour valider la dépense.
  List<String> get missing => [
    if (companyId.isEmpty) 'l’entité',
    if (supplier.trim().isEmpty) 'le fournisseur',
    if (totalCents == 0) 'le montant',
    if (lines.any((l) => l.category == null)) 'la catégorie',
    if (lines.any((l) => !l.hasPlace)) 'le bien',
    if (lines.isEmpty || linesCents != totalCents)
      'une ventilation égale au total',
    if (paymentDate != null && payer == null) 'le moyen de paiement',
    if (payer == PayerKind.personne && payerName.trim().isEmpty)
      'la personne qui a payé',
    if (!hasReceipt && noReceiptReason.trim().isEmpty)
      'le justificatif (ou le motif de son absence)',
    if (lines.any((l) => l.category == ExpenseCategory.deplacements) &&
        notes.trim().isEmpty)
      'la date, le trajet et le motif du déplacement (en notes)',
  ];

  bool get isComplete => missing.isEmpty;

  Expense copyWith({
    ExpenseState? state,
    DateTime? paymentDate,
    bool clearPayment = false,
    List<ExpenseLine>? lines,
    List<String>? receiptIds,
    bool clearProject = false,
    PayerKind? payer,
    String? payerName,
    String? openingLineId,
  }) => Expense(
    id: id,
    companyId: companyId,
    supplier: supplier,
    contactId: contactId,
    label: label,
    invoiceNumber: invoiceNumber,
    invoiceDate: invoiceDate,
    paymentDate: clearPayment ? null : paymentDate ?? this.paymentDate,
    dueDate: dueDate,
    totalCents: totalCents,
    payer: payer ?? this.payer,
    payerName: payerName ?? this.payerName,
    state: state ?? this.state,
    lines: lines ?? this.lines,
    receiptIds: receiptIds ?? this.receiptIds,
    noReceiptReason: noReceiptReason,
    workProjectId: clearProject ? null : workProjectId,
    taskId: clearProject ? null : taskId,
    quoteId: clearProject ? null : quoteId,
    recurringId: recurringId,
    loanClaim: loanClaim,
    expectedFile: expectedFile,
    openingLineId: openingLineId ?? this.openingLineId,
    legacyType: legacyType,
    legacyId: legacyId,
    notes: notes,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'companyId': companyId,
    'supplier': supplier,
    'contactId': contactId,
    'label': label,
    'invoiceNumber': invoiceNumber,
    'invoiceDate': Dates.isoDate(invoiceDate),
    'paymentDate': paymentDate == null ? null : Dates.isoDate(paymentDate!),
    'dueDate': dueDate == null ? null : Dates.isoDate(dueDate!),
    'totalCents': totalCents,
    'payer': payer?.name,
    'payerName': payerName,
    'state': state.name,
    'lines': lines.map((l) => l.toJson()).toList(),
    'receiptIds': receiptIds,
    'noReceiptReason': noReceiptReason,
    'workProjectId': workProjectId,
    'taskId': taskId,
    'quoteId': quoteId,
    'recurringId': recurringId,
    'loanClaim': loanClaim,
    'expectedFile': expectedFile,
    'openingLineId': openingLineId,
    'legacyType': legacyType,
    'legacyId': legacyId,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Expense.fromJson(Map<String, Object?> j) => Expense(
    id: j['id'] as String,
    companyId: j['companyId'] as String? ?? '',
    supplier: j['supplier'] as String? ?? '',
    contactId: j['contactId'] as String?,
    label: j['label'] as String? ?? '',
    invoiceNumber: j['invoiceNumber'] as String? ?? '',
    invoiceDate: Dates.tryParseIso(j['invoiceDate']) ?? DateTime.now(),
    paymentDate: Dates.tryParseIso(j['paymentDate']),
    dueDate: Dates.tryParseIso(j['dueDate']),
    totalCents: (j['totalCents'] as num?)?.toInt() ?? 0,
    payer: PayerKind.values.where((p) => p.name == j['payer']).firstOrNull,
    payerName: j['payerName'] as String? ?? '',
    state: ExpenseState.values.firstWhere(
      (s) => s.name == j['state'],
      orElse: () => ExpenseState.aCompleter,
    ),
    lines: [
      for (final l in (j['lines'] as List?) ?? const [])
        ExpenseLine.fromJson((l as Map).cast<String, Object?>()),
    ],
    receiptIds: (j['receiptIds'] as List?)?.cast<String>().toList() ?? const [],
    noReceiptReason: j['noReceiptReason'] as String? ?? '',
    workProjectId: j['workProjectId'] as String?,
    taskId: j['taskId'] as String?,
    quoteId: j['quoteId'] as String?,
    recurringId: j['recurringId'] as String?,
    loanClaim: j['loanClaim'] as String? ?? '',
    expectedFile: j['expectedFile'] as String? ?? '',
    openingLineId: j['openingLineId'] as String? ?? '',
    legacyType: j['legacyType'] as String? ?? '',
    legacyId: j['legacyId'] as String? ?? '',
    notes: j['notes'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const expenseType = EntityType<Expense>(
  store: 'expenses',
  sync: SyncType('depense', '0m'),
  fromJson: Expense.fromJson,
  label: 'Dépenses',
);
