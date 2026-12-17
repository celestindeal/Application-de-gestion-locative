import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Étape d'un chantier.
enum WorkProjectStatus {
  preparation('En préparation'),
  consultation('Consultation des artisans'),
  enCours('En cours'),
  termine('Terminé');

  const WorkProjectStatus(this.label);
  final String label;

  static WorkProjectStatus fromName(Object? name) =>
      WorkProjectStatus.values.firstWhere(
        (s) => s.name == name,
        orElse: () => WorkProjectStatus.preparation,
      );
}

/// Un chantier (rénovation d'un immeuble ou d'un lot).
class WorkProject implements Entity {
  WorkProject({
    required this.id,
    required this.buildingId,
    required this.name,
    this.propertyId,
    this.status = WorkProjectStatus.preparation,
    this.budgetCents,
    this.startDate,
    this.endDate,
    this.description = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;
  final String buildingId;

  /// Lot concerné (null = tout l'immeuble / parties communes).
  final String? propertyId;
  final String name;
  final WorkProjectStatus status;

  /// Budget prévu, TTC.
  final int? budgetCents;
  final DateTime? startDate;
  final DateTime? endDate;
  final String description;
  final DateTime createdAt;

  WorkProject copyWith({
    WorkProjectStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) => WorkProject(
    id: id,
    buildingId: buildingId,
    propertyId: propertyId,
    name: name,
    status: status ?? this.status,
    budgetCents: budgetCents,
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    description: description,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'buildingId': buildingId,
    'propertyId': propertyId,
    'name': name,
    'status': status.name,
    'budgetCents': budgetCents,
    'startDate': startDate == null ? null : Dates.isoDate(startDate!),
    'endDate': endDate == null ? null : Dates.isoDate(endDate!),
    'description': description,
    'createdAt': createdAt.toIso8601String(),
  };

  factory WorkProject.fromJson(Map<String, Object?> j) => WorkProject(
    id: j['id'] as String,
    buildingId: j['buildingId'] as String? ?? '',
    propertyId: j['propertyId'] as String?,
    name: j['name'] as String? ?? '',
    status: WorkProjectStatus.fromName(j['status']),
    budgetCents: (j['budgetCents'] as num?)?.toInt(),
    startDate: Dates.tryParseIso(j['startDate']),
    endDate: Dates.tryParseIso(j['endDate']),
    description: j['description'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const workProjectType = EntityType<WorkProject>(
  store: 'work_projects',
  sync: SyncType('chantier', '0i'),
  fromJson: WorkProject.fromJson,
  label: 'Chantiers',
);
