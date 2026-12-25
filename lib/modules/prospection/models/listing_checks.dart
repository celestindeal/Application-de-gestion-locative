import '../../../core/format.dart';

/// Zone d'un plan local d'urbanisme.
class PluZone {
  const PluZone({
    required this.code,
    this.label = '',
    this.kind = '',
    this.url = '',
  });

  /// Nom sur le plan (« UA », « Np »).
  final String code;
  final String label;

  /// Grande famille : U, AU, A ou N, avec ses variantes (« AUc », « Nh »).
  final String kind;

  /// Règlement publié.
  final String url;

  Map<String, Object?> toJson() => {
    'code': code,
    'label': label,
    'kind': kind,
    'url': url,
  };

  factory PluZone.fromJson(Map<String, Object?> j) => PluZone(
    code: j['code'] as String? ?? '',
    label: j['label'] as String? ?? '',
    kind: j['kind'] as String? ?? '',
    url: j['url'] as String? ?? '',
  );
}

/// Risque signalé par Géorisques.
class PlaceRisk {
  const PlaceRisk({required this.key, required this.label, this.status = ''});

  /// Clé du service (`inondation`, `risqueMinier`…).
  final String key;
  final String label;
  final String status;

  /// Les deux risques qui arrêtent un projet de logement.
  bool get isMajor {
    final k = key.toLowerCase();
    return k.contains('inondation') || k.contains('minier');
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'label': label,
    'status': status,
  };

  factory PlaceRisk.fromJson(Map<String, Object?> j) => PlaceRisk(
    key: j['key'] as String? ?? '',
    label: j['label'] as String? ?? '',
    status: j['status'] as String? ?? '',
  );
}

/// Contrôles d'urbanisme et de risques d'une annonce, pour un lieu donné.
class ListingChecks {
  const ListingChecks({
    required this.key,
    this.zones,
    this.zonesFailed = false,
    this.risks,
    this.risksUrl = '',
    this.risksFailed = false,
    this.chosenZone = '',
    this.verified = false,
    this.at,
  });

  /// Lieu contrôlé (`checksKey`) : s'il change, tout est à refaire.
  final String key;

  /// Null : pas cherché. Vide : aucun zonage publié à cet endroit.
  final List<PluZone>? zones;
  final bool zonesFailed;

  /// Null : pas cherché. Vide : aucun risque signalé.
  final List<PlaceRisk>? risks;
  final String risksUrl;
  final bool risksFailed;

  /// Zone retenue par l'utilisateur parmi les possibles.
  final String chosenZone;

  /// L'utilisateur a vérifié : les alertes orange ne comptent plus.
  final bool verified;
  final DateTime? at;

  ListingChecks withValues(Map<String, Object?> values) =>
      ListingChecks.fromJson({...toJson(), ...values});

  Map<String, Object?> toJson() => {
    'key': key,
    'zones': zones == null ? null : [for (final z in zones!) z.toJson()],
    'zonesFailed': zonesFailed,
    'risks': risks == null ? null : [for (final r in risks!) r.toJson()],
    'risksUrl': risksUrl,
    'risksFailed': risksFailed,
    'chosenZone': chosenZone,
    'verified': verified,
    'at': at?.toIso8601String(),
  };

  factory ListingChecks.fromJson(Map<String, Object?> j) {
    List<T>? list<T>(String key, T Function(Map<String, Object?>) read) =>
        j[key] == null
        ? null
        : [
            for (final x in j[key]! as List)
              read((x as Map).cast<String, Object?>()),
          ];
    return ListingChecks(
      key: j['key'] as String? ?? '',
      zones: list('zones', PluZone.fromJson),
      zonesFailed: j['zonesFailed'] as bool? ?? false,
      risks: list('risks', PlaceRisk.fromJson),
      risksUrl: j['risksUrl'] as String? ?? '',
      risksFailed: j['risksFailed'] as bool? ?? false,
      chosenZone: j['chosenZone'] as String? ?? '',
      verified: j['verified'] as bool? ?? false,
      at: Dates.tryParseIso(j['at']),
    );
  }
}

/// Ce que dit la règle sur un logement de plus.
enum ExtraUnitRule {
  inconnu('Non précisé'),
  libre('Pas d’interdiction trouvée'),
  refuse('Refusé');

  const ExtraUnitRule(this.label);
  final String label;

  static ExtraUnitRule fromName(Object? name) => ExtraUnitRule.values
      .firstWhere((r) => r.name == name, orElse: () => ExtraUnitRule.inconnu);
}

/// Règle d'urbanisme lue par l'utilisateur, pour une ou plusieurs zones.
class CommuneRule {
  const CommuneRule({
    required this.city,
    this.zones = '',
    this.extraUnit = ExtraUnitRule.inconnu,
    this.note = '',
    this.parking = '',
    this.source = '',
    this.readAt,
    this.confirmed = false,
  });
  final String city;

  /// Zones concernées, séparées par des virgules.
  final String zones;
  final ExtraUnitRule extraUnit;
  final String note;
  final String parking;
  final String source;
  final DateTime? readAt;

  /// Confirmée par écrit par la mairie ; sinon « à confirmer ».
  final bool confirmed;

  String get statusLabel => confirmed ? 'confirmé par écrit' : 'à confirmer';

  Map<String, Object?> toJson() => {
    'city': city,
    'zones': zones,
    'extraUnit': extraUnit.name,
    'note': note,
    'parking': parking,
    'source': source,
    'readAt': readAt == null ? null : Dates.isoDate(readAt!),
    'confirmed': confirmed,
  };

  factory CommuneRule.fromJson(Map<String, Object?> j) => CommuneRule(
    city: j['city'] as String? ?? '',
    zones: j['zones'] as String? ?? '',
    extraUnit: ExtraUnitRule.fromName(j['extraUnit']),
    note: j['note'] as String? ?? '',
    parking: j['parking'] as String? ?? '',
    source: j['source'] as String? ?? '',
    readAt: Dates.tryParseIso(j['readAt']),
    confirmed: j['confirmed'] as bool? ?? false,
  );
}
