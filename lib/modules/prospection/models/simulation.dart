import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import '../../../domain/finance/rentability.dart';

/// Loyer visé d'un logement, dans le détail d'une simulation.
class RentLine {
  const RentLine({required this.label, this.surface, this.rentCents = 0});
  final String label;

  /// Surface en m², pour le loyer au m².
  final double? surface;

  /// Loyer mensuel hors charges.
  final int rentCents;

  Map<String, Object?> toJson() => {
    'label': label,
    'surface': surface,
    'rentCents': rentCents,
  };

  factory RentLine.fromJson(Map<String, Object?> j) => RentLine(
    label: j['label'] as String? ?? '',
    surface: (j['surface'] as num?)?.toDouble(),
    rentCents: (j['rentCents'] as num?)?.toInt() ?? 0,
  );
}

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
    this.rentLines = const [],
    this.workProjectIds = const [],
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

  /// Détail des loyers par logement (facultatif) : aide à la saisie, le
  /// calcul n'utilise que le total des hypothèses.
  final List<RentLine> rentLines;

  /// Chantiers dont le chiffrage a donné le montant des travaux ; vide si le
  /// montant a été saisi à la main.
  final List<String> workProjectIds;
  final DateTime updatedAt;
  final DateTime createdAt;

  RentabilityResult get result => RentabilityResult(inputs);

  Simulation copyWith({
    String? name,
    String? opportunityId,
    String? buildingId,
    RentabilityInputs? inputs,
    String? notes,
    List<RentLine>? rentLines,
    List<String>? workProjectIds,
  }) => Simulation(
    id: id,
    name: name ?? this.name,
    opportunityId: opportunityId ?? this.opportunityId,
    buildingId: buildingId ?? this.buildingId,
    inputs: inputs ?? this.inputs,
    notes: notes ?? this.notes,
    rentLines: rentLines ?? this.rentLines,
    workProjectIds: workProjectIds ?? this.workProjectIds,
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
    rentLines: rentLines,
    workProjectIds: workProjectIds,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'opportunityId': opportunityId,
    'buildingId': buildingId,
    'inputs': inputs.toJson(),
    'notes': notes,
    'rentLines': rentLines.map((l) => l.toJson()).toList(),
    'workProjectIds': workProjectIds,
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
    rentLines: ((j['rentLines'] as List?) ?? const [])
        .map((l) => RentLine.fromJson((l as Map).cast<String, Object?>()))
        .toList(),
    workProjectIds: ((j['workProjectIds'] as List?) ?? const [])
        .cast<String>()
        .toList(),
    updatedAt: Dates.tryParseIso(j['updatedAt']),
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

/// Scénarios d'un projet, le scénario retenu ([mainId]) en premier. Sans
/// choix, l'ordre reçu est gardé (le plus récemment modifié d'abord).
List<Simulation> mainFirst(List<Simulation> list, String? mainId) => [
  ...list.where((s) => s.id == mainId),
  ...list.where((s) => s.id != mainId),
];

const simulationType = EntityType<Simulation>(
  store: 'simulations',
  sync: SyncType('simulation', '0e'),
  fromJson: Simulation.fromJson,
  label: 'Simulations',
);
