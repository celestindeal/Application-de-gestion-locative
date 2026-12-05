import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

class Tenant implements Entity {
  Tenant({
    required this.id,
    this.civility = '',
    this.firstName = '',
    required this.lastName,
    this.email = '',
    this.phone = '',
    this.notes = '',
    this.birthDate,
    this.birthPlace = '',
    this.student = false,
    this.scholarship = false,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;

  /// "M.", "Mme" ou vide.
  final String civility;
  final String firstName;
  final String lastName;
  final String email;
  final String phone;
  final String notes;

  /// Date et lieu de naissance (identification sur le contrat de bail).
  final DateTime? birthDate;
  final String birthPlace;

  /// Étudiant (bail meublé de 9 mois, règles de caution) et boursier.
  final bool student;
  final bool scholarship;
  final DateTime createdAt;

  /// "Jean DUPONT"
  String get displayName =>
      [firstName, lastName.toUpperCase()].where((s) => s.isNotEmpty).join(' ');

  /// "M. Jean DUPONT"
  String get formalName =>
      [civility, displayName].where((s) => s.isNotEmpty).join(' ');

  Tenant copyWith({
    String? civility,
    String? firstName,
    String? lastName,
    String? email,
    String? phone,
    String? notes,
    DateTime? birthDate,
    String? birthPlace,
    bool? student,
    bool? scholarship,
  }) => Tenant(
    id: id,
    civility: civility ?? this.civility,
    firstName: firstName ?? this.firstName,
    lastName: lastName ?? this.lastName,
    email: email ?? this.email,
    phone: phone ?? this.phone,
    notes: notes ?? this.notes,
    birthDate: birthDate ?? this.birthDate,
    birthPlace: birthPlace ?? this.birthPlace,
    student: student ?? this.student,
    scholarship: scholarship ?? this.scholarship,
    createdAt: createdAt,
  );

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'civility': civility,
    'firstName': firstName,
    'lastName': lastName,
    'email': email,
    'phone': phone,
    'notes': notes,
    'birthDate': birthDate == null ? null : Dates.isoDate(birthDate!),
    'birthPlace': birthPlace,
    'student': student,
    'scholarship': scholarship,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Tenant.fromJson(Map<String, Object?> json) => Tenant(
    id: json['id'] as String,
    civility: json['civility'] as String? ?? '',
    firstName: json['firstName'] as String? ?? '',
    lastName: json['lastName'] as String? ?? '',
    email: json['email'] as String? ?? '',
    phone: json['phone'] as String? ?? '',
    notes: json['notes'] as String? ?? '',
    birthDate: Dates.tryParseIso(json['birthDate']),
    birthPlace: json['birthPlace'] as String? ?? '',
    student: json['student'] as bool? ?? false,
    scholarship: json['scholarship'] as bool? ?? false,
    createdAt: Dates.tryParseIso(json['createdAt']),
  );
}

const tenantType = EntityType<Tenant>(
  store: 'tenants',
  sync: SyncType.tenant,
  fromJson: Tenant.fromJson,
  label: 'Locataires',
);
