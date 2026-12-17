import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import '../../../domain/finance/rentability.dart';

/// Un scénario de rentabilité enregistré, rattaché à une piste et/ou à un
/// immeuble (il devient alors le prévisionnel de l'immeuble).
class Simulation implements Entity {
  Simulation({
    required this.id,
    required this.name,
    this.opportunityId,
    this.buildingId,
    this.inputs = const RentabilityInputs(),
    this.notes = '',
    DateTime? updatedAt,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  @override
  final String id;
  final String name;
  final String? opportunityId;
  final String? buildingId;
  final RentabilityInputs inputs;
  final String notes;
  final DateTime updatedAt;
  final DateTime createdAt;

  RentabilityResult get result => RentabilityResult(inputs);

  Simulation copyWith({
    String? name,
    String? opportunityId,
    String? buildingId,
    RentabilityInputs? inputs,
    String? notes,
  }) => Simulation(
    id: id,
    name: name ?? this.name,
    opportunityId: opportunityId ?? this.opportunityId,
    buildingId: buildingId ?? this.buildingId,
    inputs: inputs ?? this.inputs,
    notes: notes ?? this.notes,
    updatedAt: DateTime.now(),
    createdAt: createdAt,
  );

  /// Copie de toutes les hypothèses sous un nouvel identifiant, rattachée
  /// à la même piste / au même immeuble.
  Simulation duplicate({required String id, String? name}) => Simulation(
    id: id,
    name: name ?? '${this.name} (copie)',
    opportunityId: opportunityId,
    buildingId: buildingId,
    inputs: RentabilityInputs.fromJson(inputs.toJson()),
    notes: notes,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'opportunityId': opportunityId,
    'buildingId': buildingId,
    'inputs': inputs.toJson(),
    'notes': notes,
    'updatedAt': updatedAt.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory Simulation.fromJson(Map<String, Object?> j) => Simulation(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    opportunityId: j['opportunityId'] as String?,
    buildingId: j['buildingId'] as String?,
    inputs: RentabilityInputs.fromJson(
      (j['inputs'] as Map?)?.cast<String, Object?>(),
    ),
    notes: j['notes'] as String? ?? '',
    updatedAt: Dates.tryParseIso(j['updatedAt']),
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const simulationType = EntityType<Simulation>(
  store: 'simulations',
  sync: SyncType('simulation', '0e'),
  fromJson: Simulation.fromJson,
  label: 'Simulations',
);
