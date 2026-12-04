import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Jalons d'un achat immobilier, dans l'ordre.
enum AcquisitionStepKind {
  offre('Offre acceptée'),
  compromis('Compromis signé'),
  retractation('Fin du délai de rétractation'),
  demandePret('Demandes de prêt déposées'),
  accordPret('Accord de prêt'),
  conditions('Conditions suspensives levées'),
  acte('Acte authentique signé');

  const AcquisitionStepKind(this.label);
  final String label;

  static AcquisitionStepKind? fromName(Object? name) =>
      AcquisitionStepKind.values.where((k) => k.name == name).firstOrNull;
}

/// Un jalon : date prévue, date de réalisation, notes.
class AcquisitionStep {
  const AcquisitionStep({
    required this.kind,
    this.plannedDate,
    this.doneDate,
    this.notes = '',
  });

  final AcquisitionStepKind kind;
  final DateTime? plannedDate;
  final DateTime? doneDate;
  final String notes;

  bool get done => doneDate != null;

  AcquisitionStep copyWith({
    DateTime? plannedDate,
    bool clearPlanned = false,
    DateTime? doneDate,
    bool clearDone = false,
    String? notes,
  }) => AcquisitionStep(
    kind: kind,
    plannedDate: clearPlanned ? null : (plannedDate ?? this.plannedDate),
    doneDate: clearDone ? null : (doneDate ?? this.doneDate),
    notes: notes ?? this.notes,
  );

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'plannedDate': plannedDate == null ? null : Dates.isoDate(plannedDate!),
    'doneDate': doneDate == null ? null : Dates.isoDate(doneDate!),
    'notes': notes,
  };

  static AcquisitionStep? fromJson(Map<String, Object?> j) {
    final kind = AcquisitionStepKind.fromName(j['kind']);
    if (kind == null) return null;
    return AcquisitionStep(
      kind: kind,
      plannedDate: Dates.tryParseIso(j['plannedDate']),
      doneDate: Dates.tryParseIso(j['doneDate']),
      notes: j['notes'] as String? ?? '',
    );
  }
}

/// Suivi de l'achat d'un immeuble : jalons, prix, frais, intervenants.
class Acquisition implements Entity {
  Acquisition({
    required this.id,
    required this.buildingId,
    this.opportunityId,
    List<AcquisitionStep>? steps,
    this.priceCents,
    this.agencyFeesCents,
    this.notaryFeesCents,
    this.depositCents,
    this.loanAmountCents,
    this.notary = '',
    this.agent = '',
    this.bank = '',
    this.notes = '',
    DateTime? createdAt,
  }) : steps = _complete(steps ?? const []),
       createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String buildingId;
  final String? opportunityId;

  /// Un jalon par [AcquisitionStepKind], dans l'ordre.
  final List<AcquisitionStep> steps;

  /// Prix net vendeur.
  final int? priceCents;
  final int? agencyFeesCents;
  final int? notaryFeesCents;

  /// Dépôt de garantie versé au compromis (séquestre).
  final int? depositCents;

  /// Montant du prêt demandé (condition suspensive).
  final int? loanAmountCents;
  final String notary;
  final String agent;
  final String bank;
  final String notes;
  final DateTime createdAt;

  /// Complète la liste avec les jalons manquants, dans l'ordre.
  static List<AcquisitionStep> _complete(List<AcquisitionStep> given) => [
    for (final k in AcquisitionStepKind.values)
      given.where((s) => s.kind == k).firstOrNull ?? AcquisitionStep(kind: k),
  ];

  AcquisitionStep step(AcquisitionStepKind k) => steps[k.index];

  int get doneCount => steps.where((s) => s.done).length;
  bool get completed => step(AcquisitionStepKind.acte).done;

  /// Prochain jalon non réalisé (aucun une fois l'acte signé).
  AcquisitionStep? get nextStep =>
      completed ? null : steps.where((s) => !s.done).firstOrNull;

  int get totalCostCents =>
      (priceCents ?? 0) + (agencyFeesCents ?? 0) + (notaryFeesCents ?? 0);

  /// Date prévue d'un jalon, ou date usuelle déduite du compromis :
  /// rétractation +10 j (loi SRU), dépôt des demandes de prêt +30 j,
  /// conditions suspensives +60 j, acte +90 j.
  DateTime? expectedDate(AcquisitionStepKind k) {
    final s = step(k);
    if (s.plannedDate != null) return s.plannedDate;
    final c = step(AcquisitionStepKind.compromis).doneDate;
    if (c == null) return null;
    final days = switch (k) {
      AcquisitionStepKind.retractation => 10,
      AcquisitionStepKind.demandePret => 30,
      AcquisitionStepKind.accordPret => 50,
      AcquisitionStepKind.conditions => 60,
      AcquisitionStepKind.acte => 90,
      _ => null,
    };
    // Jours calendaires (pas Duration, décalé d'une heure au changement d'heure).
    return days == null ? null : DateTime(c.year, c.month, c.day + days);
  }

  Acquisition withStep(AcquisitionStep s) =>
      copyWith(steps: [for (final x in steps) x.kind == s.kind ? s : x]);

  Acquisition copyWith({
    List<AcquisitionStep>? steps,
    int? priceCents,
    int? agencyFeesCents,
    int? notaryFeesCents,
    int? depositCents,
    int? loanAmountCents,
    String? notary,
    String? agent,
    String? bank,
    String? notes,
  }) => Acquisition(
    id: id,
    buildingId: buildingId,
    opportunityId: opportunityId,
    steps: steps ?? this.steps,
    priceCents: priceCents ?? this.priceCents,
    agencyFeesCents: agencyFeesCents ?? this.agencyFeesCents,
    notaryFeesCents: notaryFeesCents ?? this.notaryFeesCents,
    depositCents: depositCents ?? this.depositCents,
    loanAmountCents: loanAmountCents ?? this.loanAmountCents,
    notary: notary ?? this.notary,
    agent: agent ?? this.agent,
    bank: bank ?? this.bank,
    notes: notes ?? this.notes,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'buildingId': buildingId,
    'opportunityId': opportunityId,
    'steps': steps.map((s) => s.toJson()).toList(),
    'priceCents': priceCents,
    'agencyFeesCents': agencyFeesCents,
    'notaryFeesCents': notaryFeesCents,
    'depositCents': depositCents,
    'loanAmountCents': loanAmountCents,
    'notary': notary,
    'agent': agent,
    'bank': bank,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Acquisition.fromJson(Map<String, Object?> j) => Acquisition(
    id: j['id'] as String,
    buildingId: j['buildingId'] as String? ?? '',
    opportunityId: j['opportunityId'] as String?,
    steps: [
      for (final s in (j['steps'] as List?) ?? const [])
        ?AcquisitionStep.fromJson((s as Map).cast<String, Object?>()),
    ],
    priceCents: (j['priceCents'] as num?)?.toInt(),
    agencyFeesCents: (j['agencyFeesCents'] as num?)?.toInt(),
    notaryFeesCents: (j['notaryFeesCents'] as num?)?.toInt(),
    depositCents: (j['depositCents'] as num?)?.toInt(),
    loanAmountCents: (j['loanAmountCents'] as num?)?.toInt(),
    notary: j['notary'] as String? ?? '',
    agent: j['agent'] as String? ?? '',
    bank: j['bank'] as String? ?? '',
    notes: j['notes'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const acquisitionType = EntityType<Acquisition>(
  store: 'acquisitions',
  sync: SyncType('acquisition', '0g'),
  fromJson: Acquisition.fromJson,
  label: 'Acquisitions',
);
