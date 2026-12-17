import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import 'lease_info.dart';

/// Étape du cycle de vie d'un immeuble, de la recherche à la location.
enum BuildingStatus {
  prospection('Prospection'),
  acquisition('Acquisition'),
  travaux('Travaux'),
  location('En location'),
  vendu('Vendu');

  const BuildingStatus(this.label);
  final String label;

  /// Étapes d'un projet (piste en cours) : l'immeuble n'est pas encore au
  /// patrimoine.
  bool get isProject =>
      this == BuildingStatus.prospection || this == BuildingStatus.acquisition;

  static BuildingStatus fromName(Object? name) => BuildingStatus.values
      .firstWhere((t) => t.name == name, orElse: () => BuildingStatus.location);
}

/// Un immeuble (ou une maison seule) détenu par une société, découpé en lots.
class Building implements Entity {
  Building({
    required this.id,
    required this.name,
    required this.companyId,
    this.status = BuildingStatus.location,
    this.address = '',
    this.postalCode = '',
    this.city = '',
    this.constructionYear,
    this.coOwnership = false,
    this.purchaseDate,
    this.purchasePriceCents,
    this.acquisitionCostsCents,
    this.notes = '',
    this.leaseInfo = const BuildingLeaseInfo(),
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;

  /// Nom court, ex. « 12 rue Victor Hugo ».
  final String name;

  /// Société propriétaire ([Company]). Vide pendant un projet tant que la
  /// société acquéreuse n'est pas choisie ([hasCompany]).
  final String companyId;
  final BuildingStatus status;
  final String address;
  final String postalCode;
  final String city;
  final int? constructionYear;

  /// En copropriété (syndic) ou en monopropriété.
  final bool coOwnership;

  final DateTime? purchaseDate;

  /// Prix net vendeur, en centimes.
  final int? purchasePriceCents;

  /// Frais de notaire, d'agence, de dossier…, en centimes.
  final int? acquisitionCostsCents;
  final String notes;

  /// Informations pour le contrat de bail (zone tendue, copropriétaires…).
  final BuildingLeaseInfo leaseInfo;
  final DateTime createdAt;

  String get fullAddress => [
    address,
    [postalCode, city].where((s) => s.isNotEmpty).join(' '),
  ].where((s) => s.trim().isNotEmpty).join(', ');

  /// Coût d'acquisition total (prix + frais), null si le prix est inconnu.
  int? get totalCostCents => purchasePriceCents == null
      ? null
      : purchasePriceCents! + (acquisitionCostsCents ?? 0);

  /// Projet d'achat (piste en prospection ou en cours d'acquisition) : il a
  /// ses lots, travaux envisagés et simulations, mais n'apparaît pas dans le
  /// patrimoine tant qu'il n'est pas acquis (voir `docs/CYCLE_DE_VIE.md`).
  bool get isProject => status.isProject;

  bool get hasCompany => companyId.isNotEmpty;

  Building copyWith({
    String? name,
    String? companyId,
    BuildingStatus? status,
    String? address,
    String? postalCode,
    String? city,
    int? constructionYear,
    bool? coOwnership,
    DateTime? purchaseDate,
    int? purchasePriceCents,
    int? acquisitionCostsCents,
    String? notes,
    BuildingLeaseInfo? leaseInfo,
  }) => Building(
    id: id,
    name: name ?? this.name,
    companyId: companyId ?? this.companyId,
    status: status ?? this.status,
    address: address ?? this.address,
    postalCode: postalCode ?? this.postalCode,
    city: city ?? this.city,
    constructionYear: constructionYear ?? this.constructionYear,
    coOwnership: coOwnership ?? this.coOwnership,
    purchaseDate: purchaseDate ?? this.purchaseDate,
    purchasePriceCents: purchasePriceCents ?? this.purchasePriceCents,
    acquisitionCostsCents: acquisitionCostsCents ?? this.acquisitionCostsCents,
    notes: notes ?? this.notes,
    leaseInfo: leaseInfo ?? this.leaseInfo,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'companyId': companyId,
    'status': status.name,
    'address': address,
    'postalCode': postalCode,
    'city': city,
    'constructionYear': constructionYear,
    'coOwnership': coOwnership,
    'purchaseDate': purchaseDate == null ? null : Dates.isoDate(purchaseDate!),
    'purchasePriceCents': purchasePriceCents,
    'acquisitionCostsCents': acquisitionCostsCents,
    'notes': notes,
    'leaseInfo': leaseInfo.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory Building.fromJson(Map<String, Object?> json) => Building(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    companyId: json['companyId'] as String? ?? '',
    status: BuildingStatus.fromName(json['status']),
    address: json['address'] as String? ?? '',
    postalCode: json['postalCode'] as String? ?? '',
    city: json['city'] as String? ?? '',
    constructionYear: (json['constructionYear'] as num?)?.toInt(),
    coOwnership: json['coOwnership'] as bool? ?? false,
    purchaseDate: Dates.tryParseIso(json['purchaseDate']),
    purchasePriceCents: (json['purchasePriceCents'] as num?)?.toInt(),
    acquisitionCostsCents: (json['acquisitionCostsCents'] as num?)?.toInt(),
    notes: json['notes'] as String? ?? '',
    leaseInfo: BuildingLeaseInfo.fromJson(json['leaseInfo']),
    createdAt: Dates.tryParseIso(json['createdAt']),
  );
}

const buildingType = EntityType<Building>(
  store: 'buildings',
  sync: SyncType('immeuble', '0b'),
  fromJson: Building.fromJson,
  label: 'Immeubles',
);
