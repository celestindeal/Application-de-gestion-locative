import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';
import 'purchase_offer.dart';

/// Étape d'une piste dans l'entonnoir de prospection.
enum OpportunityStatus {
  repere('Repéré'),
  visite('Visité'),
  analyse('Analysé'),
  offre('Offre'),
  compromis('Compromis'),
  acquis('Acquis'),
  abandonne('Abandonné');

  const OpportunityStatus(this.label);
  final String label;

  static OpportunityStatus fromName(Object? name) =>
      OpportunityStatus.values.firstWhere(
        (t) => t.name == name,
        orElse: () => OpportunityStatus.repere,
      );

  /// Étapes affichées en colonnes (hors abandon).
  static const pipeline = [repere, visite, analyse, offre, compromis, acquis];
}

/// Une visite d'une piste.
class Visit {
  const Visit({required this.date, this.notes = ''});
  final DateTime date;
  final String notes;

  Map<String, Object?> toJson() => {
    'date': Dates.isoDate(date),
    'notes': notes,
  };

  factory Visit.fromJson(Map<String, Object?> j) => Visit(
    date: Dates.tryParseIso(j['date']) ?? DateTime.now(),
    notes: j['notes'] as String? ?? '',
  );
}

/// Une piste : un bien repéré, suivi de l'annonce jusqu'à l'achat.
class Opportunity implements Entity {
  Opportunity({
    required this.id,
    required this.title,
    this.searchId,
    this.status = OpportunityStatus.repere,
    this.url = '',
    this.address = '',
    this.postalCode = '',
    this.city = '',
    this.askingPriceCents,
    this.offerPriceCents,
    this.surface,
    this.lotCount,
    this.currentRentCents,
    this.dpe = '',
    this.contactName = '',
    this.contactPhone = '',
    this.contactId,
    this.rating = 0,
    this.visits = const [],
    this.notes = '',
    this.buildingId,
    this.offer,
    this.mainSimulationId,
    this.onHoldSince,
    this.onHoldReason = '',
    DateTime? statusChangedAt,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       statusChangedAt = statusChangedAt ?? createdAt ?? DateTime.now();

  @override
  final String id;
  final String title;

  /// Recherche à laquelle la piste répond.
  final String? searchId;
  final OpportunityStatus status;

  /// Lien de l'annonce.
  final String url;
  final String address;
  final String postalCode;
  final String city;

  /// Prix affiché (frais d'agence inclus).
  final int? askingPriceCents;

  /// Dernière offre faite.
  final int? offerPriceCents;
  final double? surface;
  final int? lotCount;

  /// Loyers mensuels actuels (hors charges) si déjà loué.
  final int? currentRentCents;

  /// Classe énergie (A à G).
  final String dpe;

  /// Agent ou vendeur.
  final String contactName;
  final String contactPhone;

  /// Fiche de l'annuaire correspondante (créée ou choisie depuis la piste).
  final String? contactId;

  /// Note de 0 à 5.
  final int rating;
  final List<Visit> visits;
  final String notes;

  /// Immeuble créé à l'achat.
  final String? buildingId;

  /// Termes de la dernière offre d'achat rédigée.
  final PurchaseOffer? offer;

  /// Scénario retenu : celui des comparaisons, du tableau et des dossiers
  /// (null : le dernier modifié).
  final String? mainSimulationId;

  /// Mise en attente (vendeur pas encore décidé…) : jour, ou null. L'étape
  /// atteinte est gardée, la piste la retrouve à la reprise.
  final DateTime? onHoldSince;

  /// Ce qu'on attend.
  final String onHoldReason;
  final DateTime statusChangedAt;
  final DateTime createdAt;

  /// En attente : hors du tableau, à retrouver dans l'onglet *En attente*.
  bool get isOnHold =>
      onHoldSince != null &&
      status != OpportunityStatus.acquis &&
      status != OpportunityStatus.abandonne;

  /// Mise de côté (en attente ou abandonnée) : masquée des listes générales
  /// avec tout ce qui en dépend.
  bool get isShelved => isOnHold || status == OpportunityStatus.abandonne;

  String get location =>
      [postalCode, city].where((s) => s.isNotEmpty).join(' ');

  /// Prix au m² (affiché), null si inconnu.
  int? get pricePerSqmCents => askingPriceCents == null || (surface ?? 0) == 0
      ? null
      : (askingPriceCents! / surface!).round();

  Opportunity copyWith({
    String? title,
    String? searchId,
    bool clearSearch = false,
    OpportunityStatus? status,
    String? url,
    String? address,
    String? postalCode,
    String? city,
    int? askingPriceCents,
    int? offerPriceCents,
    double? surface,
    int? lotCount,
    int? currentRentCents,
    String? dpe,
    String? contactName,
    String? contactPhone,
    String? contactId,
    int? rating,
    List<Visit>? visits,
    String? notes,
    String? buildingId,
    PurchaseOffer? offer,
    String? mainSimulationId,
    DateTime? onHoldSince,
    String? onHoldReason,
    bool clearHold = false,
  }) => Opportunity(
    id: id,
    title: title ?? this.title,
    searchId: clearSearch ? null : (searchId ?? this.searchId),
    status: status ?? this.status,
    url: url ?? this.url,
    address: address ?? this.address,
    postalCode: postalCode ?? this.postalCode,
    city: city ?? this.city,
    askingPriceCents: askingPriceCents ?? this.askingPriceCents,
    offerPriceCents: offerPriceCents ?? this.offerPriceCents,
    surface: surface ?? this.surface,
    lotCount: lotCount ?? this.lotCount,
    currentRentCents: currentRentCents ?? this.currentRentCents,
    dpe: dpe ?? this.dpe,
    contactName: contactName ?? this.contactName,
    contactPhone: contactPhone ?? this.contactPhone,
    contactId: contactId ?? this.contactId,
    rating: rating ?? this.rating,
    visits: visits ?? this.visits,
    notes: notes ?? this.notes,
    buildingId: buildingId ?? this.buildingId,
    offer: offer ?? this.offer,
    mainSimulationId: mainSimulationId ?? this.mainSimulationId,
    // Abandonner ou acquérir met fin à l'attente.
    onHoldSince: clearHold || _endsHold(status)
        ? null
        : (onHoldSince ?? this.onHoldSince),
    onHoldReason: clearHold || _endsHold(status)
        ? ''
        : (onHoldReason ?? this.onHoldReason),
    statusChangedAt: status != null && status != this.status
        ? DateTime.now()
        : statusChangedAt,
    createdAt: createdAt,
  );

  static bool _endsHold(OpportunityStatus? s) =>
      s == OpportunityStatus.abandonne || s == OpportunityStatus.acquis;

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'searchId': searchId,
    'status': status.name,
    'url': url,
    'address': address,
    'postalCode': postalCode,
    'city': city,
    'askingPriceCents': askingPriceCents,
    'offerPriceCents': offerPriceCents,
    'surface': surface,
    'lotCount': lotCount,
    'currentRentCents': currentRentCents,
    'dpe': dpe,
    'contactName': contactName,
    'contactPhone': contactPhone,
    'contactId': contactId,
    'rating': rating,
    'visits': visits.map((v) => v.toJson()).toList(),
    'notes': notes,
    'buildingId': buildingId,
    'offer': offer?.toJson(),
    'mainSimulationId': mainSimulationId,
    'onHoldSince': onHoldSince == null ? null : Dates.isoDate(onHoldSince!),
    'onHoldReason': onHoldReason,
    'statusChangedAt': statusChangedAt.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
  };

  factory Opportunity.fromJson(Map<String, Object?> j) => Opportunity(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    searchId: j['searchId'] as String?,
    status: OpportunityStatus.fromName(j['status']),
    url: j['url'] as String? ?? '',
    address: j['address'] as String? ?? '',
    postalCode: j['postalCode'] as String? ?? '',
    city: j['city'] as String? ?? '',
    askingPriceCents: (j['askingPriceCents'] as num?)?.toInt(),
    offerPriceCents: (j['offerPriceCents'] as num?)?.toInt(),
    surface: (j['surface'] as num?)?.toDouble(),
    lotCount: (j['lotCount'] as num?)?.toInt(),
    currentRentCents: (j['currentRentCents'] as num?)?.toInt(),
    dpe: j['dpe'] as String? ?? '',
    contactName: j['contactName'] as String? ?? '',
    contactPhone: j['contactPhone'] as String? ?? '',
    contactId: j['contactId'] as String?,
    rating: (j['rating'] as num?)?.toInt() ?? 0,
    visits: ((j['visits'] as List?) ?? const [])
        .map((v) => Visit.fromJson((v as Map).cast<String, Object?>()))
        .toList(),
    notes: j['notes'] as String? ?? '',
    buildingId: j['buildingId'] as String?,
    offer: j['offer'] is Map
        ? PurchaseOffer.fromJson((j['offer'] as Map).cast<String, Object?>())
        : null,
    mainSimulationId: j['mainSimulationId'] as String?,
    onHoldSince: Dates.tryParseIso(j['onHoldSince']),
    onHoldReason: j['onHoldReason'] as String? ?? '',
    statusChangedAt: Dates.tryParseIso(j['statusChangedAt']),
    createdAt: Dates.tryParseIso(j['createdAt']),
  );
}

const opportunityType = EntityType<Opportunity>(
  store: 'opportunities',
  sync: SyncType('piste', '0d'),
  fromJson: Opportunity.fromJson,
  label: 'Pistes',
);
