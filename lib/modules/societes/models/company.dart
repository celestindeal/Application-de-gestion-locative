import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

enum CompanyKind {
  personal('Nom propre'),
  sciIr("SCI à l'IR"),
  sciIs("SCI à l'IS"),
  sarlFamille('SARL de famille'),
  autre('Autre société');

  const CompanyKind(this.label);
  final String label;

  static CompanyKind fromName(Object? name) => CompanyKind.values.firstWhere(
    (t) => t.name == name,
    orElse: () => CompanyKind.autre,
  );
}

/// Structure qui détient des immeubles : une SCI, une SARL de famille, ou
/// le patrimoine en nom propre.
class Company implements Entity {
  Company({
    required this.id,
    required this.name,
    this.kind = CompanyKind.sciIr,
    this.siren = '',
    this.address = '',
    this.postalCode = '',
    this.city = '',
    this.managerName = '',
    this.email = '',
    this.fiscalYearEndMonth = 12,
    this.notes = '',
    this.capitalCents,
    this.rcsCity = '',
    this.managerTitle = 'gérant',
    this.managerAuthority = '',
    this.familyCompany,
    this.phone = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  /// Identifiant fixe du patrimoine en nom propre, créé automatiquement
  /// (le même sur tous les appareils : pas de doublon à la synchronisation).
  static const personalId = '00000000-0000-4000-8000-000000000001';

  @override
  final String id;
  final String name;
  final CompanyKind kind;
  final String siren;
  final String address;
  final String postalCode;
  final String city;

  /// Gérant (signataire des quittances pour une société). En nom propre :
  /// nom et prénom du propriétaire, bailleur des quittances et des baux.
  final String managerName;
  final String email;

  /// Mois de clôture de l'exercice (12 = 31 décembre).
  final int fiscalYearEndMonth;
  final String notes;

  // Mentions du contrat de bail (bailleur personne morale).

  /// Capital social, en centimes.
  final int? capitalCents;

  /// Ville du greffe (RCS).
  final String rcsCity;

  /// Qualité du représentant (« gérant », « cogérant »…).
  final String managerTitle;

  /// Origine des pouvoirs du représentant (« article 15 des statuts »,
  /// « assemblée générale du … »).
  final String managerAuthority;

  /// Société civile constituée exclusivement entre parents et alliés
  /// jusqu'au 4e degré inclus (null = non renseigné).
  final bool? familyCompany;

  /// Téléphone portable (facultatif sur le bail).
  final String phone;
  final DateTime createdAt;

  /// Patrimoine en nom propre : le bailleur est le propriétaire en personne
  /// (nom dans [managerName], domicile dans l'adresse).
  bool get isPersonal => kind == CompanyKind.personal;

  /// Nom du bailleur sur les quittances et les baux : la personne en nom
  /// propre, la raison sociale pour une société.
  String get landlordName => (isPersonal ? managerName : name).trim();

  /// Nom et adresse du bailleur renseignés (requis pour une quittance).
  bool get hasLandlordIdentity =>
      landlordName.isNotEmpty &&
      address.trim().isNotEmpty &&
      city.trim().isNotEmpty;

  /// Société civile immobilière (seule une société civile peut être
  /// « familiale » au sens de la loi du 6 juillet 1989).
  bool get isSci => kind == CompanyKind.sciIr || kind == CompanyKind.sciIs;

  String get fullAddress => [
    address,
    [postalCode, city].where((s) => s.isNotEmpty).join(' '),
  ].where((s) => s.trim().isNotEmpty).join(', ');

  Company copyWith({
    String? name,
    CompanyKind? kind,
    String? siren,
    String? address,
    String? postalCode,
    String? city,
    String? managerName,
    String? email,
    int? fiscalYearEndMonth,
    String? notes,
    int? capitalCents,
    String? rcsCity,
    String? managerTitle,
    String? managerAuthority,
    bool? familyCompany,
    String? phone,
  }) => Company(
    id: id,
    name: name ?? this.name,
    kind: kind ?? this.kind,
    siren: siren ?? this.siren,
    address: address ?? this.address,
    postalCode: postalCode ?? this.postalCode,
    city: city ?? this.city,
    managerName: managerName ?? this.managerName,
    email: email ?? this.email,
    fiscalYearEndMonth: fiscalYearEndMonth ?? this.fiscalYearEndMonth,
    notes: notes ?? this.notes,
    capitalCents: capitalCents ?? this.capitalCents,
    rcsCity: rcsCity ?? this.rcsCity,
    managerTitle: managerTitle ?? this.managerTitle,
    managerAuthority: managerAuthority ?? this.managerAuthority,
    familyCompany: familyCompany ?? this.familyCompany,
    phone: phone ?? this.phone,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'siren': siren,
    'address': address,
    'postalCode': postalCode,
    'city': city,
    'managerName': managerName,
    'email': email,
    'fiscalYearEndMonth': fiscalYearEndMonth,
    'notes': notes,
    'capitalCents': capitalCents,
    'rcsCity': rcsCity,
    'managerTitle': managerTitle,
    'managerAuthority': managerAuthority,
    'familyCompany': familyCompany,
    'phone': phone,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Company.fromJson(Map<String, Object?> json) => Company(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    kind: CompanyKind.fromName(json['kind']),
    siren: json['siren'] as String? ?? '',
    address: json['address'] as String? ?? '',
    postalCode: json['postalCode'] as String? ?? '',
    city: json['city'] as String? ?? '',
    managerName: json['managerName'] as String? ?? '',
    email: json['email'] as String? ?? '',
    fiscalYearEndMonth: (json['fiscalYearEndMonth'] as num?)?.toInt() ?? 12,
    notes: json['notes'] as String? ?? '',
    capitalCents: (json['capitalCents'] as num?)?.toInt(),
    rcsCity: json['rcsCity'] as String? ?? '',
    managerTitle: json['managerTitle'] as String? ?? 'gérant',
    managerAuthority: json['managerAuthority'] as String? ?? '',
    familyCompany: json['familyCompany'] as bool?,
    phone: json['phone'] as String? ?? '',
    createdAt: Dates.tryParseIso(json['createdAt']),
  );
}

const companyType = EntityType<Company>(
  store: 'companies',
  sync: SyncType('societe', '0a'),
  fromJson: Company.fromJson,
  label: 'Sociétés',
);
