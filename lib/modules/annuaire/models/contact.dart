import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Rôle d'un contact professionnel.
enum ContactRole {
  artisan('Artisan'),
  architecte('Architecte / maître d\'œuvre'),
  agent('Agent immobilier'),
  vendeur('Vendeur'),
  notaire('Notaire'),
  banque('Banque'),
  courtier('Courtier'),
  assureur('Assureur'),
  diagnostiqueur('Diagnostiqueur'),
  syndic('Syndic'),
  comptable('Expert-comptable'),
  gestionnaire('Gestionnaire'),
  autre('Autre');

  const ContactRole(this.label);
  final String label;

  static ContactRole fromName(Object? name) => ContactRole.values.firstWhere(
    (r) => r.name == name,
    orElse: () => ContactRole.autre,
  );
}

/// Un contact de l'annuaire : artisan, notaire, banquier…
class Contact implements Entity {
  Contact({
    required this.id,
    required this.name,
    this.company = '',
    this.role = ContactRole.artisan,
    this.trades = '',
    this.phone = '',
    this.email = '',
    this.address = '',
    this.rating = 0,
    this.notes = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  @override
  final String id;

  /// Nom de la personne.
  final String name;

  /// Entreprise, étude, agence.
  final String company;
  final ContactRole role;

  /// Corps de métier (artisans) : « plomberie, chauffage ».
  final String trades;
  final String phone;
  final String email;
  final String address;

  /// Note de 0 à 5.
  final int rating;
  final String notes;
  final DateTime createdAt;

  Contact copyWith({String? name, String? phone, ContactRole? role}) => Contact(
    id: id,
    name: name ?? this.name,
    company: company,
    role: role ?? this.role,
    trades: trades,
    phone: phone ?? this.phone,
    email: email,
    address: address,
    rating: rating,
    notes: notes,
    createdAt: createdAt,
  );

  /// « Nom (Entreprise) » ou l'un des deux.
  String get displayName => [
    if (name.isNotEmpty) name,
    if (company.isNotEmpty) name.isEmpty ? company : '($company)',
  ].join(' ');

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      name,
      company,
      trades,
      phone,
      email,
      role.label,
    ].any((s) => s.toLowerCase().contains(q));
  }

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'company': company,
    'role': role.name,
    'trades': trades,
    'phone': phone,
    'email': email,
    'address': address,
    'rating': rating,
    'notes': notes,
    'createdAt': createdAt.toIso8601String(),
  };

  factory Contact.fromJson(Map<String, Object?> j) => Contact(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    company: j['company'] as String? ?? '',
    role: ContactRole.fromName(j['role']),
    trades: j['trades'] as String? ?? '',
    phone: j['phone'] as String? ?? '',
    email: j['email'] as String? ?? '',
    address: j['address'] as String? ?? '',
    rating: (j['rating'] as num?)?.toInt() ?? 0,
    notes: j['notes'] as String? ?? '',
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const contactType = EntityType<Contact>(
  store: 'contacts',
  sync: SyncType('contact', '0h'),
  fromJson: Contact.fromJson,
  label: 'Contacts',
);
