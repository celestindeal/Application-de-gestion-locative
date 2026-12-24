import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Une tâche du planning d'un chantier (un lot de travaux).
class WorkTask implements Entity {
  WorkTask({
    required this.id,
    required this.projectId,
    required this.name,
    this.trade = '',
    this.contactId,
    this.startDate,
    this.endDate,
    this.progress = 0,
    this.budgetCents,
    this.quantity,
    this.unit = '',
    this.unitPriceCents,
    this.notes = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String projectId;
  final String name;

  /// Corps de métier : « Plomberie », « Électricité »…
  final String trade;

  /// Artisan (annuaire).
  final String? contactId;
  final DateTime? startDate;
  final DateTime? endDate;

  /// Avancement, de 0 à 100.
  final int progress;
  final int? budgetCents;

  /// Chiffrage : quantité, unité (« m² », « u »…) et prix unitaire TTC.
  /// Quand les deux sont connus, [budgetCents] en est le produit.
  final double? quantity;
  final String unit;
  final int? unitPriceCents;
  final String notes;
  final DateTime createdAt;

  bool get done => progress >= 100;

  /// Budget issu d'une quantité et d'un prix unitaire.
  bool get isMeasured => quantity != null && unitPriceCents != null;

  /// Quantité × prix unitaire, au centime.
  static int? measuredCents(double? quantity, int? unitPriceCents) =>
      quantity == null || unitPriceCents == null
      ? null
      : (quantity * unitPriceCents).round();

  /// En retard : fin prévue dépassée et pas terminée.
  bool isLateAt(DateTime at) =>
      !done &&
      endDate != null &&
      endDate!.isBefore(DateTime(at.year, at.month, at.day));

  WorkTask copyWith({int? progress, DateTime? startDate, DateTime? endDate}) =>
      WorkTask(
        id: id,
        projectId: projectId,
        name: name,
        trade: trade,
        contactId: contactId,
        startDate: startDate ?? this.startDate,
        endDate: endDate ?? this.endDate,
        progress: progress ?? this.progress,
        budgetCents: budgetCents,
        quantity: quantity,
        unit: unit,
        unitPriceCents: unitPriceCents,
        notes: notes,
        createdAt: createdAt,
      );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'projectId': projectId,
    'name': name,
    'trade': trade,
    'contactId': contactId,
    'startDate': startDate == null ? null : Dates.isoDate(startDate!),
    'endDate': endDate == null ? null : Dates.isoDate(endDate!),
    'progress': progress,
    'budgetCents': budgetCents,
    'quantity': quantity,
    'unit': unit,
    'unitPriceCents': unitPriceCents,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory WorkTask.fromJson(Map<String, Object?> j) => WorkTask(
    id: j['id'] as String,
    projectId: j['projectId'] as String? ?? '',
    name: j['name'] as String? ?? '',
    trade: j['trade'] as String? ?? '',
    contactId: j['contactId'] as String?,
    startDate: Dates.tryParseIso(j['startDate']),
    endDate: Dates.tryParseIso(j['endDate']),
    progress: ((j['progress'] as num?)?.toInt() ?? 0).clamp(0, 100),
    budgetCents: (j['budgetCents'] as num?)?.toInt(),
    quantity: (j['quantity'] as num?)?.toDouble(),
    unit: j['unit'] as String? ?? '',
    unitPriceCents: (j['unitPriceCents'] as num?)?.toInt(),
    notes: j['notes'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const workTaskType = EntityType<WorkTask>(
  store: 'work_tasks',
  sync: SyncType('tache', '0j'),
  fromJson: WorkTask.fromJson,
  label: 'Tâches de chantier',
);
