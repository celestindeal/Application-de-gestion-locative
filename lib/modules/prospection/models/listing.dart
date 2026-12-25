import '../../../core/format.dart';
import '../../../data/entity.dart';
import '../../../data/entity_type.dart';
import '../../../data/sync/sync_queue.dart';

/// Nature du bien d'une annonce. Le nom est la valeur du format `annonce-v1`.
enum ListingType {
  maison('Maison'),
  immeuble('Immeuble'),
  appartement('Appartement'),
  grange('Grange'),
  local('Local'),
  terrain('Terrain'),
  inconnu('Type inconnu');

  const ListingType(this.label);
  final String label;

  static ListingType fromName(Object? name) => ListingType.values.firstWhere(
    (t) => t.name == name,
    orElse: () => ListingType.inconnu,
  );
}

/// État du bien. [code] : valeur du format `annonce-v1`.
enum ListingCondition {
  neuf('neuf', 'Neuf'),
  bon('bon', 'Bon état'),
  aRafraichir('a_rafraichir', 'À rafraîchir'),
  aRenover('a_renover', 'À rénover'),
  grosTravaux('gros_travaux', 'Gros travaux'),
  inconnu('inconnu', 'État inconnu');

  const ListingCondition(this.code, this.label);
  final String code;
  final String label;

  static ListingCondition fromCode(Object? code) => ListingCondition.values
      .firstWhere((t) => t.code == code, orElse: () => inconnu);
}

/// Décision prise sur une annonce. « À visiter » en fait une piste : la suite
/// se passe dans le projet.
enum ListingStage {
  nouvelle('Nouvelle', 'Nouvelles'),
  aCreuser('À creuser', 'À creuser'),
  aVisiter('À visiter', 'À visiter'),
  ecartee('Écartée', 'Écartées');

  const ListingStage(this.label, this.plural);
  final String label;
  final String plural;

  static ListingStage fromName(Object? name) => ListingStage.values.firstWhere(
    (t) => t.name == name,
    orElse: () => ListingStage.nouvelle,
  );
}

/// Raison d'abandon, demandée en un clic.
enum DismissalReason {
  tropCher('Trop cher'),
  urbanisme('Urbanisme'),
  tropLoin('Trop loin'),
  tropDeTravaux('Trop de travaux'),
  dejaVendu('Déjà vendu'),
  emplacement('Emplacement'),
  autre('Autre');

  const DismissalReason(this.label);
  final String label;

  static DismissalReason? fromName(Object? name) =>
      DismissalReason.values.where((t) => t.name == name).firstOrNull;
}

/// D'où vient une valeur. Une valeur saisie prime sur une valeur détectée.
enum ValueOrigin {
  annonce('annonce'),
  utilisateur('saisi'),
  calcul('calculé'),
  service('service public');

  const ValueOrigin(this.label);
  final String label;

  static ValueOrigin fromName(Object? name) => ValueOrigin.values.firstWhere(
    (t) => t.name == name,
    orElse: () => ValueOrigin.annonce,
  );
}

/// Précision de la position d'une annonce.
enum PlacePrecision {
  exacte('Adresse exacte'),
  approchee('Rue ou quartier'),
  commune('Commune seulement');

  const PlacePrecision(this.label);
  final String label;

  static PlacePrecision fromName(Object? name) => PlacePrecision.values
      .firstWhere((t) => t.name == name, orElse: () => PlacePrecision.commune);
}

/// Où l'annonce a été vue, et le texte collé. Une fiche garde tous ses liens.
class ListingSource {
  const ListingSource({
    this.url = '',
    this.site = '',
    this.reference = '',
    this.text = '',
    required this.firstSeen,
    required this.lastSeen,
  });

  final String url;
  final String site;
  final String reference;

  /// Texte de l'annonce, sans numéro de téléphone ni adresse e-mail.
  final String text;
  final DateTime firstSeen;
  final DateTime lastSeen;

  ListingSource copyWith({
    String? url,
    String? site,
    String? reference,
    String? text,
    DateTime? lastSeen,
  }) => ListingSource(
    url: url ?? this.url,
    site: site ?? this.site,
    reference: reference ?? this.reference,
    text: text ?? this.text,
    firstSeen: firstSeen,
    lastSeen: lastSeen ?? this.lastSeen,
  );

  Map<String, Object?> toJson() => {
    'url': url,
    'site': site,
    'reference': reference,
    'text': text,
    'firstSeen': firstSeen.toIso8601String(),
    'lastSeen': lastSeen.toIso8601String(),
  };

  factory ListingSource.fromJson(Map<String, Object?> j) {
    final first = Dates.tryParseIso(j['firstSeen']) ?? DateTime.now();
    return ListingSource(
      url: j['url'] as String? ?? '',
      site: j['site'] as String? ?? '',
      reference: j['reference'] as String? ?? '',
      text: j['text'] as String? ?? '',
      firstSeen: first,
      lastSeen: Dates.tryParseIso(j['lastSeen']) ?? first,
    );
  }
}

/// Un prix affiché, à sa date.
class PricePoint {
  const PricePoint({required this.date, required this.priceCents});
  final DateTime date;
  final int priceCents;

  Map<String, Object?> toJson() => {
    'date': Dates.isoDate(date),
    'priceCents': priceCents,
  };

  factory PricePoint.fromJson(Map<String, Object?> j) => PricePoint(
    date: Dates.tryParseIso(j['date']) ?? DateTime.now(),
    priceCents: (j['priceCents'] as num?)?.toInt() ?? 0,
  );
}

/// Espace en plus de la surface habitable (dépendance, combles…). Une surface
/// inconnue reste nulle, jamais 0.
class ListingSpace {
  const ListingSpace({
    required this.type,
    this.surface,
    this.surfaceSource = 'inconnue',
    this.height,
    this.excerpt = '',
  });

  /// `dependance`, `grange`, `garage`… (format `annonce-v1`).
  final String type;
  final double? surface;

  /// `annonce`, `estimee`, `mesuree` ou `inconnue`.
  final String surfaceSource;
  final double? height;

  /// Mots exacts de l'annonce.
  final String excerpt;

  Map<String, Object?> toJson() => {
    'type': type,
    'surface': surface,
    'surfaceSource': surfaceSource,
    'height': height,
    'excerpt': excerpt,
  };

  factory ListingSpace.fromJson(Map<String, Object?> j) => ListingSpace(
    type: j['type'] as String? ?? '',
    surface: (j['surface'] as num?)?.toDouble(),
    surfaceSource: j['surfaceSource'] as String? ?? 'inconnue',
    height: (j['height'] as num?)?.toDouble(),
    excerpt: j['excerpt'] as String? ?? '',
  );
}

/// Indice de division ou alerte, avec les mots de l'annonce.
class ListingClue {
  const ListingClue({required this.type, this.excerpt = ''});
  final String type;
  final String excerpt;

  Map<String, Object?> toJson() => {'type': type, 'excerpt': excerpt};

  factory ListingClue.fromJson(Map<String, Object?> j) => ListingClue(
    type: j['type'] as String? ?? '',
    excerpt: j['excerpt'] as String? ?? '',
  );
}

/// Point trouvé à partir de l'adresse, et trajet calculé jusqu'à lui.
class ListingPlace {
  const ListingPlace({
    required this.query,
    this.lon,
    this.lat,
    this.label = '',
    this.precision = PlacePrecision.commune,
    this.originKey = '',
    this.minutes,
    this.km,
    this.failed = false,
  });

  /// Adresse recherchée : si elle change, tout est à refaire.
  final String query;
  final double? lon;
  final double? lat;

  /// Adresse reconnue par le service.
  final String label;
  final PlacePrecision precision;

  /// Point de départ du trajet calculé (`TravelTable.keyOf`).
  final String originKey;
  final double? minutes;
  final double? km;

  /// Service injoignable : contrôle « à refaire ».
  final bool failed;

  bool get hasPoint => lon != null && lat != null;

  Map<String, Object?> toJson() => {
    'query': query,
    'lon': lon,
    'lat': lat,
    'label': label,
    'precision': precision.name,
    'originKey': originKey,
    'minutes': minutes,
    'km': km,
    'failed': failed,
  };

  factory ListingPlace.fromJson(Map<String, Object?> j) => ListingPlace(
    query: j['query'] as String? ?? '',
    lon: (j['lon'] as num?)?.toDouble(),
    lat: (j['lat'] as num?)?.toDouble(),
    label: j['label'] as String? ?? '',
    precision: PlacePrecision.fromName(j['precision']),
    originKey: j['originKey'] as String? ?? '',
    minutes: (j['minutes'] as num?)?.toDouble(),
    km: (j['km'] as num?)?.toDouble(),
    failed: j['failed'] as bool? ?? false,
  );
}

/// Une annonce repérée, avant d'en faire une piste.
///
/// Distincte d'[Opportunity] : une piste a tout de suite son immeuble et ses
/// lots, une annonce n'est qu'une fiche à trier. Une valeur inconnue est nulle
/// (ou vide pour un texte), jamais 0.
class Listing implements Entity {
  Listing({
    required this.id,
    this.type = ListingType.inconnu,
    this.city = '',
    this.postalCode = '',
    this.inseeCode = '',
    this.address = '',
    this.prices = const [],
    this.feesPaidBy = '',
    this.feesCents,
    this.livingArea,
    this.landArea,
    this.rooms,
    this.levels,
    this.year,
    this.dpe = '',
    this.ges = '',
    this.heating = '',
    this.propertyTaxCents,
    this.coOwnership,
    this.existingUnits,
    this.currentRentCents,
    this.condition = ListingCondition.inconnu,
    this.spaces = const [],
    this.divisionClues = const [],
    this.alerts = const [],
    this.toCheck = const [],
    this.sources = const [],
    this.notes = '',
    this.stage = ListingStage.nouvelle,
    this.dismissalReason,
    this.opportunityId,
    this.place,
    this.origins = const {},
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? createdAt ?? DateTime.now();

  @override
  final String id;
  final ListingType type;
  final String city;
  final String postalCode;
  final String inseeCode;
  final String address;

  /// Prix affichés successifs, du plus ancien au plus récent.
  final List<PricePoint> prices;

  /// Honoraires d'agence à la charge de `vendeur`, `acquereur`, ou inconnu.
  final String feesPaidBy;
  final int? feesCents;
  final double? livingArea;
  final double? landArea;
  final int? rooms;
  final int? levels;
  final int? year;
  final String dpe;
  final String ges;
  final String heating;

  /// Taxe foncière annuelle.
  final int? propertyTaxCents;
  final bool? coOwnership;
  final int? existingUnits;

  /// Loyers mensuels actuels.
  final int? currentRentCents;
  final ListingCondition condition;
  final List<ListingSpace> spaces;
  final List<ListingClue> divisionClues;
  final List<ListingClue> alerts;
  final List<String> toCheck;
  final List<ListingSource> sources;
  final String notes;
  final ListingStage stage;
  final DismissalReason? dismissalReason;

  /// Piste créée quand l'annonce est passée « À visiter ».
  final String? opportunityId;
  final ListingPlace? place;

  /// Origine des valeurs connues, par clé JSON.
  final Map<String, ValueOrigin> origins;
  final DateTime createdAt;
  final DateTime updatedAt;

  int? get priceCents => prices.lastOrNull?.priceCents;

  /// Prix affiché au m² habitable, null si inconnu.
  int? get pricePerSqmCents => priceCents == null || (livingArea ?? 0) <= 0
      ? null
      : (priceCents! / livingArea!).round();

  String get location =>
      [postalCode, city].where((s) => s.isNotEmpty).join(' ');

  /// « Maison · Fontbelle ».
  String get title => [
    if (type != ListingType.inconnu || city.isEmpty) type.label,
    if (city.isNotEmpty) city,
  ].join(' · ');

  String get url =>
      sources.map((s) => s.url).where((u) => u.isNotEmpty).firstOrNull ?? '';

  bool get hasText => sources.any((s) => s.text.trim().isNotEmpty);

  /// Ce qui manque pour trier l'annonce.
  List<String> get missing => [
    if (priceCents == null) 'prix',
    if (livingArea == null && type != ListingType.terrain) 'surface',
    if (city.isEmpty) 'commune',
    if (!hasText) 'texte de l’annonce',
  ];

  /// Adresse à situer, vide si on ne connaît que la commune.
  String get placeQuery => address.trim().isEmpty
      ? ''
      : [address.trim(), location].where((s) => s.isNotEmpty).join(' ');

  /// Point et trajet, s'ils correspondent encore à l'adresse.
  ListingPlace? get currentPlace =>
      place != null && place!.query == placeQuery ? place : null;

  /// Copie avec des valeurs remplacées, par clé JSON ([values] peut contenir
  /// des nulls : la valeur redevient inconnue). `priceCents` ajoute un prix
  /// daté ; le même jour, il remplace le précédent.
  Listing withValues(
    Map<String, Object?> values, {
    ValueOrigin? origin,
    DateTime? now,
  }) {
    final date = now ?? DateTime.now();
    final json = toJson();
    final from = Map<String, Object?>.of(
      json['origins'] as Map<String, Object?>,
    );
    for (final e in values.entries) {
      if (e.key == 'priceCents') {
        json['prices'] = _pricesWith(e.value as int?, date);
      } else {
        json[e.key] = e.value;
      }
      if (origin != null) {
        if (_isUnknown(e.value)) {
          from.remove(e.key);
        } else {
          from[e.key] = origin.name;
        }
      }
    }
    json['origins'] = from;
    json['updatedAt'] = date.toIso8601String();
    return Listing.fromJson(json);
  }

  static bool _isUnknown(Object? v) =>
      v == null || v == '' || v == 'inconnu' || (v is List && v.isEmpty);

  List<Object?> _pricesWith(int? cents, DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    if (cents == null) return const [];
    if (cents == priceCents) return [for (final p in prices) p.toJson()];
    return [
      for (final p in prices)
        if (p.date != day) p.toJson(),
      PricePoint(date: day, priceCents: cents).toJson(),
    ];
  }

  /// Valeur d'une clé, null si inconnue (sert aux comparaisons d'import).
  Object? valueOf(String key) {
    final v = key == 'priceCents' ? priceCents : toJson()[key];
    return _isUnknown(v) ? null : v;
  }

  @override
  Map<String, Object?> toJson() => {
    'id': id,
    'type': type.name,
    'city': city,
    'postalCode': postalCode,
    'inseeCode': inseeCode,
    'address': address,
    'prices': [for (final p in prices) p.toJson()],
    'feesPaidBy': feesPaidBy,
    'feesCents': feesCents,
    'livingArea': livingArea,
    'landArea': landArea,
    'rooms': rooms,
    'levels': levels,
    'year': year,
    'dpe': dpe,
    'ges': ges,
    'heating': heating,
    'propertyTaxCents': propertyTaxCents,
    'coOwnership': coOwnership,
    'existingUnits': existingUnits,
    'currentRentCents': currentRentCents,
    'condition': condition.code,
    'spaces': [for (final s in spaces) s.toJson()],
    'divisionClues': [for (final c in divisionClues) c.toJson()],
    'alerts': [for (final c in alerts) c.toJson()],
    'toCheck': toCheck,
    'sources': [for (final s in sources) s.toJson()],
    'notes': notes,
    'stage': stage.name,
    'dismissalReason': dismissalReason?.name,
    'opportunityId': opportunityId,
    'place': place?.toJson(),
    'origins': <String, Object?>{
      for (final e in origins.entries) e.key: e.value.name,
    },
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory Listing.fromJson(Map<String, Object?> j) {
    List<T> list<T>(String key, T Function(Map<String, Object?>) read) => [
      for (final x in (j[key] as List?) ?? const [])
        read((x as Map).cast<String, Object?>()),
    ];
    int? integer(String key) => (j[key] as num?)?.toInt();
    double? decimal(String key) => (j[key] as num?)?.toDouble();
    String text(String key) => j[key] as String? ?? '';
    return Listing(
      id: j['id'] as String,
      type: ListingType.fromName(j['type']),
      city: text('city'),
      postalCode: text('postalCode'),
      inseeCode: text('inseeCode'),
      address: text('address'),
      prices: list('prices', PricePoint.fromJson)
        ..sort((a, b) => a.date.compareTo(b.date)),
      feesPaidBy: text('feesPaidBy'),
      feesCents: integer('feesCents'),
      livingArea: decimal('livingArea'),
      landArea: decimal('landArea'),
      rooms: integer('rooms'),
      levels: integer('levels'),
      year: integer('year'),
      dpe: text('dpe'),
      ges: text('ges'),
      heating: text('heating'),
      propertyTaxCents: integer('propertyTaxCents'),
      coOwnership: j['coOwnership'] as bool?,
      existingUnits: integer('existingUnits'),
      currentRentCents: integer('currentRentCents'),
      condition: ListingCondition.fromCode(j['condition']),
      spaces: list('spaces', ListingSpace.fromJson),
      divisionClues: list('divisionClues', ListingClue.fromJson),
      alerts: list('alerts', ListingClue.fromJson),
      toCheck: ((j['toCheck'] as List?) ?? const []).cast<String>().toList(),
      sources: list('sources', ListingSource.fromJson),
      notes: text('notes'),
      stage: ListingStage.fromName(j['stage']),
      dismissalReason: DismissalReason.fromName(j['dismissalReason']),
      opportunityId: j['opportunityId'] as String?,
      place: j['place'] is Map
          ? ListingPlace.fromJson((j['place'] as Map).cast<String, Object?>())
          : null,
      origins: {
        for (final e in ((j['origins'] as Map?) ?? const {}).entries)
          e.key as String: ValueOrigin.fromName(e.value),
      },
      createdAt: Dates.tryParseIso(j['createdAt']),
      updatedAt: Dates.tryParseIso(j['updatedAt']),
    );
  }
}

const listingType = EntityType<Listing>(
  store: 'listings',
  sync: SyncType('annonce', '1c'),
  fromJson: Listing.fromJson,
  label: 'Annonces',
);
